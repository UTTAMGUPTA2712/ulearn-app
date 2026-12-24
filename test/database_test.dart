import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:ulearn_app/core/backup/backup_service.dart';
import 'package:ulearn_app/core/db/database.dart';
import 'package:ulearn_app/core/db/db_cipher.dart';
import 'package:ulearn_app/core/scheduler/scheduler.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('ulearn_test'));
  tearDown(() => dir.deleteSync(recursive: true));

  group('encryption', () {
    test('an old plaintext database is encrypted and keeps its data', () {
      final path = '${dir.path}/db.sqlite';
      sqlite3.open(path)
        ..execute('PRAGMA journal_mode = WAL')
        ..execute('CREATE TABLE t (x TEXT)')
        ..execute("INSERT INTO t VALUES ('my secret fact')")
        ..userVersion = 2
        ..close();
      expect(DbCipher.isPlaintext(File(path)), isTrue);

      final key = DbCipher.newKey();
      DbCipher.encryptInPlace(path, key);

      expect(DbCipher.isPlaintext(File(path)), isFalse);
      expect(latin1.decode(File(path).readAsBytesSync()), isNot(contains('my secret fact')));
      expect(File('$path-wal').existsSync(), isFalse);

      final db = sqlite3.open(path);
      DbCipher.unlock(key)(db);
      expect(db.select('SELECT x FROM t').single['x'], 'my secret fact');
      expect(db.userVersion, 2);
      db.close();
    });

    test('a wrong key is rejected', () async {
      final file = File('${dir.path}/db.sqlite');
      final db = AppDatabase(NativeDatabase(file, setup: DbCipher.unlock('right')));
      await db.setWatchState('a', 'b');
      await db.close();
      expect(DbCipher.isPlaintext(file), isFalse);

      final other = sqlite3.open(file.path);
      expect(() => DbCipher.unlock('wrong')(other), throwsA(isA<SqliteException>()));
      other.close();
    });
  });

  test('version 2 databases gain the new tables', () async {
    final file = File('${dir.path}/v2.sqlite');
    final fresh = AppDatabase(NativeDatabase(file));
    await fresh.into(fresh.messages).insert(MessagesCompanion.insert(role: 'user', content: 'hello'));
    await fresh.close();
    final raw = sqlite3.open(file.path);
    for (final t in ['lessons', 'watch_states', 'interviews', 'interview_turns']) {
      raw.execute('DROP TABLE $t');
    }
    raw
      ..execute('ALTER TABLE study_cards DROP COLUMN code')
      ..execute('ALTER TABLE study_cards DROP COLUMN deck_key')
      ..execute('ALTER TABLE llm_usage DROP COLUMN cached_tokens')
      ..userVersion = 2
      ..close();

    final db = AppDatabase(NativeDatabase(file));
    expect((await db.select(db.messages).getSingle()).content, 'hello');
    for (final table in db.allTables) {
      await db.customSelect('SELECT * FROM "${table.actualTableName}"').get();
    }
    await db.setWatchState('k', '1');
    await db.setWatchState('k', '2');
    expect(await db.watchState('k'), '2');
    await db.close();
  });

  test('version 3 databases keep their cards and review history', () async {
    final file = File('${dir.path}/v3.sqlite');
    final old = AppDatabase(NativeDatabase(file));
    final id = await old.into(old.studyCards).insert(
        StudyCardsCompanion.insert(topic: 't', front: 'f', back: 'b', stability: const Value(3.25), reps: const Value(2)));
    await old.into(old.cardReviews).insert(
        CardReviewsCompanion.insert(cardId: id, rating: 3, elapsedDays: 1.5, intervalMinutes: 10));
    await old.close();
    sqlite3.open(file.path)
      ..execute('ALTER TABLE study_cards DROP COLUMN code')
      ..execute('ALTER TABLE study_cards DROP COLUMN deck_key')
      ..execute('ALTER TABLE llm_usage DROP COLUMN cached_tokens')
      ..userVersion = 3
      ..close();

    final db = AppDatabase(NativeDatabase(file));
    final card = await db.select(db.studyCards).getSingle();
    expect((card.front, card.stability, card.reps, card.code, card.deckKey), ('f', 3.25, 2, null, null));
    expect((await db.select(db.cardReviews).getSingle()).cardId, id);
    await db.close();
  });

  test('version 4 databases keep their usage log', () async {
    final file = File('${dir.path}/v4.sqlite');
    final old = AppDatabase(NativeDatabase(file));
    await old.into(old.llmUsage).insert(
        LlmUsageCompanion.insert(model: 'm', purpose: 'chat', promptTokens: 7, outputTokens: 2));
    await old.close();
    sqlite3.open(file.path)
      ..execute('ALTER TABLE llm_usage DROP COLUMN cached_tokens')
      ..userVersion = 4
      ..close();
    final db = AppDatabase(NativeDatabase(file));
    final row = await db.select(db.llmUsage).getSingle();
    expect((row.promptTokens, row.cachedTokens), (7, 0));
    await db.close();
  });

  Future<void> addStockJob(AppDatabase db) async {
    final id = await db.into(db.jobs).insert(JobsCompanion.insert(kind: 'price_alert', title: 'old', payload: '{}'));
    await db.into(db.jobRuns).insert(JobRunsCompanion.insert(jobId: id, status: 'ok'));
    await db.setWatchState('price:$id:0', 'above');
    await db.into(db.jobs).insert(JobsCompanion.insert(kind: 'reminder', title: 'keep', payload: ''));
  }

  Future<void> expectNoStockJobs(AppDatabase db) async {
    expect((await db.select(db.jobs).getSingle()).title, 'keep');
    expect(await db.select(db.jobRuns).get(), isEmpty);
    expect(await db.select(db.watchStates).get(), isEmpty);
  }

  test('version 5 databases lose their stock schedules', () async {
    final file = File('${dir.path}/v5.sqlite');
    final old = AppDatabase(NativeDatabase(file));
    await addStockJob(old);
    await old.close();
    sqlite3.open(file.path)
      ..execute('CREATE TABLE seen_items (hash TEXT PRIMARY KEY)')
      ..userVersion = 5
      ..close();
    final db = AppDatabase(NativeDatabase(file));
    await expectNoStockJobs(db);
    expect(await db.customSelect("SELECT 1 FROM sqlite_master WHERE name = 'seen_items'").get(), isEmpty);
    await db.close();
  });

  group('backup', () {
    late AppDatabase from, to;
    setUp(() {
      from = AppDatabase(NativeDatabase.memory());
      to = AppDatabase(NativeDatabase.memory());
    });
    tearDown(() async {
      await from.close();
      await to.close();
    });

    test('round trip restores every value and replaces what was there', () async {
      final embedding = Uint8List.fromList([0, 1, 128, 255]);
      final when = DateTime(2026, 12, 1, 9, 30);
      await from.into(from.memories).insert(MemoriesCompanion.insert(
          category: 'goal', content: 'नमस्ते "quotes"', embedding: Value(embedding), createdAt: Value(when)));
      await from.into(from.studyCards).insert(
          StudyCardsCompanion.insert(topic: 't', front: 'f', back: 'b', stability: const Value(3.25)));
      await to.into(to.messages).insert(MessagesCompanion.insert(role: 'user', content: 'gone'));

      final file = await BackupService(from).create('correct horse');
      expect(latin1.decode(file), isNot(contains('goal')));
      await BackupService(to).restore(file, 'correct horse');

      final m = await to.select(to.memories).getSingle();
      expect(m.content, 'नमस्ते "quotes"');
      expect(m.embedding, embedding);
      expect(m.createdAt, when);
      expect(m.supersededBy, isNull);
      expect((await to.select(to.studyCards).getSingle()).stability, 3.25);
      expect(await to.select(to.messages).get(), isEmpty);
    });

    test('a wrong passphrase or damaged file changes nothing', () async {
      await to.into(to.messages).insert(MessagesCompanion.insert(role: 'user', content: 'keep'));
      final file = await BackupService(from).create('correct horse');
      final damaged = Uint8List.fromList(file)..[file.length - 1] ^= 1;
      final backup = BackupService(to);
      await expectLater(backup.restore(file, 'wrong horse'), throwsA(isA<BackupException>()));
      await expectLater(backup.restore(damaged, 'correct horse'), throwsA(isA<BackupException>()));
      await expectLater(backup.restore(Uint8List(10), 'correct horse'), throwsA(isA<BackupException>()));
      expect((await to.select(to.messages).getSingle()).content, 'keep');
    });

    test('a version 3 backup restores into version 4', () async {
      await from.into(from.studyCards).insert(
          StudyCardsCompanion.insert(topic: 't', front: 'f', back: 'b', stability: const Value(3.25)));
      final data = jsonDecode(await BackupService(from).exportJson()) as Map<String, dynamic>;
      data['schema'] = 3;
      for (final row in (data['tables'] as Map)['study_cards'] as List) {
        (row as Map)
          ..remove('code')
          ..remove('deck_key');
      }
      await BackupService(to).importJson(jsonEncode(data));
      final card = await to.select(to.studyCards).getSingle();
      expect((card.front, card.stability, card.code), ('f', 3.25, null));
    });

    test('stock schedules in an old backup are left out', () async {
      await addStockJob(from);
      await BackupService(to).importJson(await BackupService(from).exportJson());
      await expectNoStockJobs(to);
    });

    test('a backup that fails half way is rolled back', () async {
      await to.into(to.messages).insert(MessagesCompanion.insert(role: 'user', content: 'keep'));
      final broken = jsonEncode({
        'schema': 3,
        'tables': {
          'messages': [
            {'id': 1, 'role': null, 'content': 'x', 'created_at': 0}
          ],
        },
      });
      await expectLater(BackupService(to).importJson(broken), throwsA(anything));
      expect((await to.select(to.messages).getSingle()).content, 'keep');
    });
  });

  test('missed jobs are skipped, not fired, after a restore', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final past = DateTime.now().subtract(const Duration(days: 3));
    final daily = await db.into(db.jobs).insert(JobsCompanion.insert(
        kind: 'reminder', title: 'daily', payload: '', atMinuteOfDay: const Value(540), nextRunAt: Value(past)));
    final once = await db.into(db.jobs).insert(
        JobsCompanion.insert(kind: 'reminder', title: 'once', payload: '', nextRunAt: Value(past)));
    await Scheduler(db).skipMissed();
    final jobs = {for (final j in await db.select(db.jobs).get()) j.id: j};
    expect(jobs[daily]!.enabled, isTrue);
    expect(jobs[daily]!.nextRunAt!.isAfter(DateTime.now()), isTrue);
    expect(jobs[once]!.enabled, isFalse);
    await db.close();
  });
}
