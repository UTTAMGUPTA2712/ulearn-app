import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ulearn_app/core/agent/agent.dart';
import 'package:ulearn_app/core/agent/chat_history.dart';
import 'package:ulearn_app/core/app_context.dart';
import 'package:ulearn_app/core/db/database.dart';
import 'package:ulearn_app/core/interview/drill_service.dart';
import 'package:ulearn_app/core/interview/interview_service.dart';
import 'package:ulearn_app/core/learning/deck.dart';
import 'package:ulearn_app/core/learning/fsrs.dart';
import 'package:ulearn_app/core/learning/learning_service.dart';
import 'package:ulearn_app/core/learning/lesson_content.dart';
import 'package:ulearn_app/core/llm/gemini_client.dart';
import 'package:ulearn_app/core/secure/secrets.dart';
import 'package:ulearn_app/core/voice/speech.dart';

/// Replies with canned JSON per purpose and records the prompts.
class _Gemini extends GeminiClient {
  _Gemini(this.replies) : super('test');

  final Map<String, Object> replies;
  final systems = <String, String>{};
  final requests = <String, List<String>>{};

  @override
  Future<GeminiResult> generate({
    required String model,
    required List<Map<String, dynamic>> contents,
    String? system,
    List<Map<String, dynamic>>? tools,
    Map<String, dynamic>? responseSchema,
    double? temperature,
    String purpose = 'chat',
  }) async {
    systems[purpose] = system ?? '';
    (requests[purpose] ??= []).add(jsonEncode(contents));
    if (replies[purpose] == null) throw GeminiException('no reply for $purpose');
    return GeminiResult(content: const {}, text: jsonEncode(replies[purpose]), calls: const [], sources: const []);
  }

  @override
  Future<List<double>> embed(String text, {String model = '', int dimensions = 768}) async =>
      List.filled(dimensions, 0.1);
}

String _deck(List<Map<String, Object?>> cards, {String topic = 'JS'}) =>
    jsonEncode({'deck': 'js', 'topic': topic, 'cards': cards});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;
  late LearningService learning;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    learning = LearningService(db);
  });
  tearDown(() => db.close());

  AppContext context(_Gemini g) => AppContext.withClient(db, g, ModelSettings(chatModel: 'a', fastModel: 'b'));

  group('decks', () {
    test('a new deck is added, code keeps its indentation', () async {
      final r = await learning.importDeck(_deck([
        {'id': 'a', 'front': 'Q', 'code': '\n  x();\n    y();\n', 'back': 'A'},
        {'id': 'b', 'front': 'Q2', 'back': 'A2'},
      ]));
      expect(r, (added: 2, updated: 0));
      final cards = await learning.allInTopic('JS');
      expect(cards.first.code, '  x();\n    y();');
      expect(cards.first.deckKey, 'js/a');
      expect(cards.first.isUnchecked, isFalse);
      expect(cards.last.code, isNull);
    });

    test('importing again updates the text and keeps review progress', () async {
      await learning.importDeck(_deck([{'id': 'a', 'front': 'Old', 'back': 'A', 'code': 'x'}]));
      final id = (await learning.allInTopic('JS')).single.id;
      await learning.review(id, Rating.easy);
      final before = (await learning.card(id))!;

      final r = await learning.importDeck(_deck([
        {'id': 'a', 'front': 'New', 'back': 'B'},
        {'id': 'b', 'front': 'Q', 'back': 'A'},
      ], topic: 'JS basics'));
      expect(r, (added: 1, updated: 1));
      final after = (await learning.card(id))!;
      expect((after.front, after.back, after.topic, after.code), ('New', 'B', 'JS basics', null));
      expect((after.due, after.stability, after.reps, after.state),
          (before.due, before.stability, before.reps, before.state));
      expect(await db.select(db.cardReviews).get(), hasLength(1));
    });

    test('an invalid file changes nothing', () async {
      await learning.importDeck(_deck([{'id': 'a', 'front': 'Old', 'back': 'A'}]));
      final good = {'id': 'a', 'front': 'New', 'back': 'B'};
      for (final (bad, message) in [
        ('not json', 'not a valid JSON'),
        ('[]', 'not a deck'),
        (_deck([]), 'no cards'),
        (_deck([good, {'id': 'b', 'front': 'Q'}]), 'Card 2: "back"'),
        (_deck([good, {'id': 'b', 'front': ' ', 'back': 'A'}]), 'Card 2: "front"'),
        (_deck([good, good]), 'used twice'),
        (_deck([good, {'id': 'b/c', 'front': 'Q', 'back': 'A'}]), 'Card 2: "id"'),
        (_deck([good, {'id': 'b', 'front': 'Q', 'back': 'A', 'code': 5}]), '"code" is not text'),
      ]) {
        await expectLater(learning.importDeck(bad),
            throwsA(isA<DeckException>().having((e) => '$e', 'message', contains(message))));
      }
      expect((await db.select(db.studyCards).getSingle()).front, 'Old');
    });

    test('the decks in this repo import', () async {
      final files = Directory('decks').listSync().whereType<File>().where((f) => f.path.endsWith('.json'));
      var n = 0;
      for (final f in files) {
        n += (await learning.importDeck(f.readAsStringSync())).added;
      }
      expect(n, 40);
    });
  });

  group('daily limit', () {
    test('10 new cards a day; reviews are not limited', () async {
      await learning.addCards('A', [for (var i = 0; i < 15; i++) NewCard('a$i', 'b')]);
      await learning.addCards('B', [for (var i = 0; i < 15; i++) NewCard('b$i', 'b')]);
      for (var i = 0; i < 12; i++) {
        await db.into(db.studyCards).insert(StudyCardsCompanion.insert(
            topic: 'A', front: 'seen$i', back: 'b', state: const Value(CardState.review)));
      }
      Future<List<int>> counts() async {
        final cards = await db.select(db.studyCards).get();
        final left = await learning.newLeftToday();
        final now = DateTime.now();
        return [
          (await learning.due()).length,
          LearningService.countDue(cards, now, newLeft: left),
          for (final t in LearningService.summarise(cards, now, newLeft: left)) t.due,
        ];
      }

      expect(await counts(), [22, 22, 22, 10]);
      expect(await learning.newWaiting(), 20);
      expect((await learning.due()).first.front, 'seen0');

      // Grading twice still counts as one new card.
      final first = (await learning.due(topic: 'B')).first;
      await learning.review(first.id, Rating.easy);
      await learning.review(first.id, Rating.easy);
      expect(await learning.newLeftToday(), 9);
      expect(await counts(), [21, 21, 21, 9]);

      for (final c in await learning.due(topic: 'B')) {
        await learning.review(c.id, Rating.easy);
      }
      expect(await learning.newLeftToday(), 0);
      expect(await counts(), [12, 12, 12, 0]);
      expect((await learning.watchProgress().first).newLeft, 0);
    });

    test('cards started on an earlier day do not count', () async {
      await learning.addCards('A', [const NewCard('a', 'b')]);
      final id = (await learning.due()).single.id;
      await db.into(db.cardReviews).insert(CardReviewsCompanion.insert(
          cardId: id, rating: 3, elapsedDays: 0, intervalMinutes: 10,
          reviewedAt: Value(DateTime.now().subtract(const Duration(days: 2)))));
      await learning.review(id, Rating.good);
      expect(await learning.newLeftToday(), 10);
    });
  });

  group('interview reports', () {
    Future<(_Gemini, InterviewReport, StudyCard)> run(String mode) async {
      final g = _Gemini({
        'interview_report': {
          'score': 4, 'summary': 's', 'strengths': <String>[], 'weak_areas': <String>[],
          'answers': [
            {'question': 'Q', 'score': 3, 'feedback': 'f', 'better_answer': 'right', 'code': 'x()'},
          ],
        },
      });
      final ctx = context(g);
      final i = await ctx.interviews.create(InterviewsCompanion.insert(role: 'Dev', level: 'senior', mode: mode));
      await ctx.interviews.addTurn(i.id, 'user', 'wrong');
      final report = await ctx.interviews.finish(i);
      return (g, report, await db.select(db.studyCards).getSingle());
    }

    test('technical cards use a correct reference answer', () async {
      final (g, report, card) = await run('technical');
      expect(g.systems['interview_report'], allOf(contains('reference answer'), isNot(contains('only facts they gave'))));
      expect(report.reference, isTrue);
      expect((card.back, card.code, card.isUnchecked), ('right\n\nf', 'x()', true));
    });

    test('behavioral answers still use only the candidate\'s facts', () async {
      final (g, report, _) = await run('behavioral');
      expect(g.systems['interview_report'], contains('only facts they gave'));
      expect(report.reference, isFalse);
    });
  });

  test('explanation check', () async {
    final ctx = context(_Gemini({
      'explain': {'missed': ['m'], 'wrong': <String>[], 'stronger': 's', 'contradiction': 'c'},
    }));
    await ctx.learning.addCards('A', [const NewCard('q', 'b')]);
    final card = (await ctx.learning.due()).single;
    final r = await ctx.learning.checkExplanation(card, 'because', prediction: '3');
    expect([r.missed, r.wrong, r.stronger, r.contradiction], [['m'], isEmpty, 's', 'c']);
    // Nothing to contradict without a prediction.
    expect((await ctx.learning.checkExplanation(card, 'because')).contradiction, '');
  });

  group('drills', () {
    const drill = Drill('Closures', 'code()', ['a', 'b', 'c', 'd']);
    Map<String, Object> row(int score) => {'score': score, 'feedback': 'f', 'correct_answer': 'right'};

    test('weak answers become cards with the correct answer', () async {
      final ctx = context(_Gemini({'drill_report': {'results': [row(9), row(4), row(8), row(9)]}}));
      final r = await ctx.drills.grade(drill, ['x', 'y', 'z', ' ']);
      expect([for (final a in r.answers) a.score], [9, 4, 8, 0]); // an empty answer scores 0
      expect(r.score, 5);
      expect(r.cardsAdded, 2);
      final cards = await ctx.learning.allInTopic('Drill: Closures');
      expect([for (final c in cards) (c.front, c.back, c.code)], [('b', 'right', 'code()'), ('d', 'right', 'code()')]);
    });

    test('an incomplete score is refused and saves nothing', () async {
      final ctx = context(_Gemini({'drill_report': {'results': [row(1)]}}));
      await expectLater(ctx.drills.grade(drill, ['', '', '', '']), throwsA(isA<GeminiException>()));
      expect(await db.select(db.studyCards).get(), isEmpty);
    });
  });

  test('the assistant knows itself, its state and the user', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final ctx = context(_Gemini({}));
    await ctx.memory.remember('profile', 'User is called Sam');
    expect(Agent.instructions, stringContainsInOrder(['ABOUT YOU', 'next knock', 'code practice', "can't do"]));
    var prompt = await ctx.agent.context('who am I?');
    expect(prompt, stringContainsInOrder(['WHO THE USER IS', 'User is called Sam']));
    expect(prompt, contains('Models: a for chat, b for background'));
    expect(prompt, contains('Google account: not connected'));

    // Reads the current values, not those from when the app opened.
    FlutterSecureStorage.setMockInitialValues({'google_connected': 'true'});
    ctx.settings.chatModel = 'new-model';
    prompt = await ctx.agent.context('what can you do?');
    expect(prompt, contains('new-model for chat'));
    expect(prompt, contains('Google account: connected'));
  });

  group('chat requests', () {
    setUp(() => FlutterSecureStorage.setMockInitialValues({}));

    Future<void> chat(int from, int to) async {
      for (var i = from; i <= to; i++) {
        await db.into(db.messages).insert(
            MessagesCompanion.insert(role: i.isOdd ? 'user' : 'model', content: 'message $i.'));
      }
    }

    test('each request starts like the one before, so it can be cached', () async {
      final g = _Gemini({'chat': 'ok'});
      final ctx = context(g);
      await chat(1, 30);
      Future<bool> no(_, _) async => false;
      await ctx.agent.send('first question', confirm: no);
      final system = g.systems['chat'];
      await ctx.agent.send('second question', confirm: no);
      final [a, b] = g.requests['chat']!;
      expect(g.systems['chat'], system);
      expect(b, startsWith(a.substring(0, a.indexOf('[APP CONTEXT]') - 12)));
      expect(a, contains('first question'));
      expect('[APP CONTEXT]'.allMatches(b), hasLength(1)); // old context is not kept
      expect(b.indexOf('second question'), lessThan(b.indexOf('[APP CONTEXT]')));
    });

    test('old messages are folded into a rolling summary', () async {
      final g = _Gemini({'chat_summary': 'they talked'});
      final history = ChatHistory(context(g));
      await chat(1, ChatHistory.compactAbove);
      await history.compact();
      expect(g.requests, isEmpty);

      await chat(41, 42);
      await history.compact();
      var sent = jsonEncode(await history.contents());
      expect(sent, allOf(contains('they talked'), contains('message 27.'), isNot(contains('message 26.'))));
      expect(await db.select(db.messages).get(), hasLength(42)); // the chat itself is untouched

      await chat(43, 70);
      await history.compact();
      expect(g.requests['chat_summary']!.last, allOf(contains('they talked'), contains('message 27.')));
      sent = jsonEncode(await history.contents());
      expect(sent, allOf(contains('message 55.'), isNot(contains('message 54.'))));
    });

    test('a failed summary loses nothing', () async {
      final history = ChatHistory(context(_Gemini({})));
      await chat(1, 50);
      await history.compact();
      expect(jsonEncode(await history.contents()), contains('message 1.'));
    });
  });

  test('lessons: old plain text still opens, bad questions are dropped', () {
    expect(LessonContent.parse('Old lesson').steps.single.text, 'Old lesson');
    final c = LessonContent.parse('{"steps":[{"text":"a","question":"q","options":["x","y"],"answer_index":5},'
        '{"text":"b","question":"q2","options":["x","y"],"answer_index":0,"reveal":"r"},{"text":" "}]}');
    expect([for (final s in c.steps) s.guess == null], [true, false]);
    expect(c.plainText, 'a\n\nb\n\nq2\nx. r');
  });

  test('code blocks are not read aloud', () {
    expect(Speech.forSpeech('What prints?\n```js\nfoo();\n```'), isNot(contains('foo')));
  });
}
