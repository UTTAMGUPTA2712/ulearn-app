import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import 'db_cipher.dart';

part 'database.g.dart';

/// Chat history shown in the Chat tab and replayed to Gemini.
@DataClassName('Message')
class Messages extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// 'user' or 'model' (Gemini role names).
  TextColumn get role => text()();
  TextColumn get content => text()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

/// One atomic fact about the user's life.
@DataClassName('Memory')
class Memories extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// profile | preference | goal | routine | person | work | health | finance | learning | other
  TextColumn get category => text()();
  TextColumn get content => text()();
  RealColumn get confidence => real().withDefault(const Constant(0.8))();

  /// null = active, 0 = forgotten, > 0 = id of the fact that replaced this one.
  IntColumn get supersededBy => integer().nullable()();

  /// Float32 embedding vector packed as bytes.
  BlobColumn get embedding => blob().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
}

/// A scheduled job. Either fires once (only [nextRunAt] set), daily at
/// [atMinuteOfDay], or every [intervalMinutes] inside an optional time window.
@DataClassName('Job')
class Jobs extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// reminder | nudge | llm_task | card_drop | page_watch | briefing | backup
  TextColumn get kind => text()();
  TextColumn get title => text()();

  /// reminder/nudge: notification text. llm_task: the prompt.
  /// card_drop: topic. page_watch: JSON {"url", "instruction"}.
  /// briefing: focus text. backup: unused.
  TextColumn get payload => text()();
  IntColumn get atMinuteOfDay => integer().nullable()();

  /// Bit 0 = Monday ... bit 6 = Sunday. 127 = every day.
  IntColumn get daysMask => integer().withDefault(const Constant(127))();
  IntColumn get intervalMinutes => integer().nullable()();
  IntColumn get windowStartMinute => integer().nullable()();
  IntColumn get windowEndMinute => integer().nullable()();
  DateTimeColumn get nextRunAt => dateTime().nullable()();
  DateTimeColumn get lastRunAt => dateTime().nullable()();
  BoolColumn get enabled => boolean().withDefault(const Constant(true))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

@DataClassName('JobRun')
class JobRuns extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get jobId => integer()();

  /// running | ok | error
  TextColumn get status => text()();
  TextColumn get output => text().nullable()();
  DateTimeColumn get startedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get finishedAt => dateTime().nullable()();
}

/// Token usage per Gemini call, for the cost meter.
@DataClassName('UsageRecord')
class LlmUsage extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get model => text()();
  TextColumn get purpose => text()();
  IntColumn get promptTokens => integer()();

  /// The part of [promptTokens] that Gemini read from its cache, at a discount.
  IntColumn get cachedTokens => integer().withDefault(const Constant(0))();
  IntColumn get outputTokens => integer()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

/// Flashcards. FSRS fields are ready for the spaced-repetition scheduler.
@DataClassName('StudyCard')
class StudyCards extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get topic => text()();
  TextColumn get front => text()();
  TextColumn get back => text()();

  /// A snippet shown under the question; `____` marks a gap to fill in.
  /// Null for a normal card.
  TextColumn get code => text().nullable()();

  /// `deck/id` for cards imported from a deck file, otherwise null.
  TextColumn get deckKey => text().nullable()();
  DateTimeColumn get due => dateTime().withDefault(currentDateAndTime)();
  RealColumn get stability => real().withDefault(const Constant(0))();
  RealColumn get difficulty => real().withDefault(const Constant(0))();
  IntColumn get reps => integer().withDefault(const Constant(0))();
  IntColumn get lapses => integer().withDefault(const Constant(0))();

  /// FSRS state: 0 new, 1 learning, 2 review, 3 relearning.
  IntColumn get state => integer().withDefault(const Constant(0))();
  DateTimeColumn get lastReviewAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

/// Review log: one row per grade, used for streaks and future FSRS tuning.
@DataClassName('CardReview')
class CardReviews extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get cardId => integer()();

  /// 1 again, 2 hard, 3 good, 4 easy.
  IntColumn get rating => integer()();
  RealColumn get elapsedDays => real()();
  IntColumn get intervalMinutes => integer()();
  DateTimeColumn get reviewedAt => dateTime().withDefault(currentDateAndTime)();
}

/// One step of a topic's syllabus. [content] is written by Gemini on first open.
@DataClassName('Lesson')
class Lessons extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get topic => text()();
  IntColumn get position => integer()();
  TextColumn get title => text()();
  TextColumn get summary => text()();
  TextColumn get content => text().nullable()();
  DateTimeColumn get completedAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

/// What a watcher saw last time (page text).
@DataClassName('WatchState')
class WatchStates extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {key};
}

@DataClassName('Interview')
class Interviews extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get role => text()();
  TextColumn get level => text()();

  /// behavioral | technical | system_design | hr
  TextColumn get mode => text()();
  TextColumn get company => text().withDefault(const Constant(''))();
  TextColumn get jobDescription => text().withDefault(const Constant(''))();
  TextColumn get resume => text().withDefault(const Constant(''))();
  IntColumn get minutes => integer().withDefault(const Constant(20))();
  BoolColumn get pressure => boolean().withDefault(const Constant(false))();

  /// JSON report, null until the interview is finished and scored.
  TextColumn get report => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

@DataClassName('InterviewTurn')
class InterviewTurns extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get interviewId => integer()();

  /// 'user' or 'model'.
  TextColumn get role => text()();
  TextColumn get content => text()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

@DriftDatabase(
  tables: [
    Messages, Memories, Jobs, JobRuns, LlmUsage, StudyCards, CardReviews, //
    Lessons, WatchStates, Interviews, InterviewTurns,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _open());

  /// One instance per isolate. The UI isolate and the background (alarm /
  /// WorkManager) isolates share the same file safely via drift's isolate support.
  static final AppDatabase instance = AppDatabase();

  @override
  int get schemaVersion => 6;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) => m.createAll(),
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            await m.addColumn(studyCards, studyCards.lastReviewAt);
            await m.createTable(cardReviews);
          }
          if (from < 3) {
            await m.createTable(lessons);
            await m.createTable(watchStates);
            await m.createTable(interviews);
            await m.createTable(interviewTurns);
          }
          if (from < 4) {
            await m.addColumn(studyCards, studyCards.code);
            await m.addColumn(studyCards, studyCards.deckKey);
          }
          if (from < 5) {
            await m.addColumn(llmUsage, llmUsage.cachedTokens);
          }
          if (from < 6) {
            await m.deleteTable('seen_items');
            await deleteRetiredJobs();
          }
        },
      );

  /// Removes the stock-market schedules that earlier versions could create.
  /// Also needed after restoring an old backup.
  Future<void> deleteRetiredJobs() async {
    const old = "SELECT id FROM jobs WHERE kind IN ('news_watch', 'market_summary', 'price_alert')";
    await customStatement('DELETE FROM job_runs WHERE job_id IN ($old)');
    await customStatement('DELETE FROM jobs WHERE id IN ($old)');
    await customStatement("DELETE FROM watch_states WHERE key LIKE 'price:%'");
  }

  Future<String?> watchState(String key) async =>
      (await (select(watchStates)..where((t) => t.key.equals(key))).getSingleOrNull())?.value;

  Future<void> setWatchState(String key, String value) =>
      into(watchStates).insertOnConflictUpdate(WatchStatesCompanion.insert(
        key: key,
        value: value,
        updatedAt: Value(DateTime.now()),
      ));

  /// The file is encrypted, so the key must be read before it can be opened.
  static QueryExecutor _open() => LazyDatabase(() async {
        final file = await DbCipher.prepare();
        return driftDatabase(
          name: 'ulearn',
          native: DriftNativeOptions(
            shareAcrossIsolates: true,
            databasePath: () async => file.path,
            setup: DbCipher.unlock(file.key),
          ),
        );
      });
}
