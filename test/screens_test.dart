import 'dart:async';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ulearn_app/core/app_context.dart';
import 'package:ulearn_app/core/db/database.dart';
import 'package:ulearn_app/core/llm/gemini_client.dart';
import 'package:ulearn_app/core/secure/secrets.dart';
import 'package:ulearn_app/features/interview/interview_screens.dart';
import 'package:ulearn_app/features/interview/interview_session_screen.dart';
import 'package:ulearn_app/features/learn/course_screen.dart';
import 'package:ulearn_app/features/interview/drill_screen.dart';
import 'package:ulearn_app/features/learn/review_screen.dart';
import 'package:ulearn_app/core/interview/drill_service.dart';
import 'package:ulearn_app/features/lock/app_lock.dart';
import 'package:ulearn_app/features/memory/memory_screen.dart';
import 'package:ulearn_app/features/schedules/new_schedule_screen.dart';
import 'package:ulearn_app/features/schedules/schedules_screen.dart';
import 'package:ulearn_app/features/settings/settings_screen.dart';
import 'package:ulearn_app/features/chat/chat_screen.dart';
import 'package:ulearn_app/features/home/home_shell.dart';
import 'package:ulearn_app/features/me/me_screen.dart';
import 'package:ulearn_app/features/today/start_form.dart';
import 'package:ulearn_app/features/today/today_screen.dart';

const _report = '{"score":7,"summary":"Solid.","strengths":["Clear"],"weak_areas":["Numbers"],'
    '"answers":[{"question":"Tell me","score":6,"feedback":"ok","better_answer":"better"}],"fillers":{"um":3}}';

class _Models extends GeminiClient {
  _Models() : super('test');

  @override
  Future<List<String>> listModels() async => ['model-a', 'model-b', 'model-b-tts'];
}

/// Writes one question about whatever is asked for, or fails.
class _Writer extends GeminiClient {
  _Writer({this.fails = false}) : super('test');

  final bool fails;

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
    if (fails) throw GeminiException('offline');
    return GeminiResult(
        content: const {}, text: '{"cards":[{"front":"Q","back":"A"}]}', calls: const [], sources: const []);
  }
}

void main() {
  late AppDatabase db;
  late AppContext ctx;
  var notificationsAllowed = true;

  setUp(() async {
    // Phone-only plugins: speech in and out.
    for (final name in ['flutter_tts', 'plugin.csdcorp.com/speech_to_text']) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(name), (_) async => 1);
    }
    notificationsAllowed = true;
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      ..setMockMethodCallHandler(const MethodChannel('dexterous.com/flutter/local_notifications'),
          (c) async => c.method == 'areNotificationsEnabled' ? notificationsAllowed : null)
      ..setMockMethodCallHandler(const MethodChannel('ulearn/share'), (_) async => null);
    FlutterSecureStorage.setMockInitialValues({'gemini_api_key': 'test'});
    db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
    ctx = (await AppContext.create(db))!;
  });

  /// Phone-sized, and checked at a large font too, where overflows show up.
  Future<void> show(WidgetTester t, Widget screen, Future<void> Function() check) async {
    t.view.physicalSize = const Size(1080, 2280);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    for (final scale in [1.0, 1.5]) {
      await t.pumpWidget(MaterialApp(
        key: ValueKey(scale),
        home: MediaQuery(
          data: MediaQueryData(size: const Size(360, 760), textScaler: TextScaler.linear(scale)),
          child: screen,
        ),
      ));
      for (var i = 0; i < 3; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await t.pump(const Duration(milliseconds: 50));
      }
      await check();
    }
    await t.pumpWidget(const SizedBox());
    await t.runAsync(db.close);
  }

  Future<Lesson> lesson(WidgetTester t) async => (await t.runAsync(() async {
    await db.into(db.lessons).insert(LessonsCompanion.insert(
        topic: 'Rust', position: 1, title: 'Ownership', summary: 'Know who frees memory',
        content: const Value('A value has one owner.')));
    return db.select(db.lessons).getSingle();
  }))!;

  Future<int> addCard(WidgetTester t, String topic) async => (await t.runAsync(() {
        final now = DateTime.now();
        return db.into(db.studyCards).insert(StudyCardsCompanion.insert(
            topic: topic, front: 'Q', back: 'A', state: const Value(2),
            stability: const Value(5), lastReviewAt: Value(now.subtract(const Duration(days: 5))), due: Value(now)));
      }))!;

  /// Lets work that goes back and forth with the database finish.
  Future<void> settle(WidgetTester t, bool Function() done) async {
    for (var i = 0; i < 50 && !done(); i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 50));
    }
    // The app may still be saving. Reading the database now would wait for it for ever.
    for (var i = 0; i < 10; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  /// Database work while a screen is also using the database.
  Future<T> work<T>(WidgetTester t, Future<T> Function() action) async {
    final results = <T>[];
    unawaited(action().then(results.add));
    await settle(t, () => results.isNotEmpty);
    return results.single;
  }

  testWidgets('today shows what is ready, the next knock, topics and practice', (t) async {
    await lesson(t);
    await addCard(t, 'A topic with quite a long name');
    await t.runAsync(() => db.into(db.jobs).insert(JobsCompanion.insert(
        kind: 'card_drop', title: 'Questions', payload: '', intervalMinutes: const Value(120),
        nextRunAt: Value(DateTime.now().add(const Duration(days: 1))))));
    await show(t, TodayScreen(ctx: ctx), () async {
      expect(find.text('1 question, about 1 minute'), findsOneWidget);
      expect(find.text('Start'), findsOneWidget);
      expect(find.textContaining('tomorrow'), findsOneWidget);
      // Stability is the number of days until 90% is remembered.
      for (final text in ['90% remembered', 'Learn something new', 'Lesson 1 of 1: Ownership', 'Practice interview',
          'Code practice']) {
        await t.scrollUntilVisible(find.textContaining(text), 100, scrollable: find.byType(Scrollable).first);
      }
    });
  });

  testWidgets('today says when Android blocks notifications', (t) async {
    notificationsAllowed = false;
    await addCard(t, 'Rust');
    await show(t, TodayScreen(ctx: ctx), () async => expect(find.text('I can\'t knock yet'), findsOneWidget));
  });

  testWidgets('knock times can be changed and turned off', (t) async {
    await addCard(t, 'Rust');
    await show(t, TodayScreen(ctx: ctx), () async {
      await Scrollable.ensureVisible(t.element(find.text('Turn on')), alignment: 0.5);
      await t.pumpAndSettle();
      await t.tap(find.text('Turn on'));
      await t.pumpAndSettle();
      await t.tap(find.text('Every hour'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Save'));
      await t.tap(find.text('Save'));
      await settle(t, () => find.text('Next knock').evaluate().isNotEmpty && find.text('Save').evaluate().isEmpty);
      final job = (await work(t, () => db.select(db.jobs).getSingle()));
      expect((job.kind, job.intervalMinutes, job.enabled), ('card_drop', 60, true));

      await t.tap(find.text('Change'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Turn off'));
      await t.tap(find.text('Turn off'));
      await settle(t, () => find.text('Knocks are off').evaluate().isNotEmpty && find.text('Save').evaluate().isEmpty);
      expect(find.text('Knocks are off'), findsOneWidget);
    });
  });

  testWidgets('a new user picks a topic and gets questions and knocks', (t) async {
    final c = AppContext.withClient(db, _Writer(), ModelSettings(chatModel: 'm', fastModel: 'm'));
    await show(t, TodayScreen(ctx: c), () async {
      await work(t, () async {
        await db.delete(db.studyCards).go();
        await db.delete(db.jobs).go();
      });
      await settle(t, () => find.text('When should I knock?').evaluate().isNotEmpty);
      await t.ensureVisible(find.text('World history'));
      await t.tap(find.text('World history'));
      await t.pump();
      await t.ensureVisible(find.text('Start learning'));
      await t.pumpAndSettle();
      await t.tap(find.text('Start learning'));
      await settle(t, () => find.text('Next knock').evaluate().isNotEmpty);
      expect(find.text('Ready for today?'), findsOneWidget);
      expect((await work(t, () => db.select(db.studyCards).getSingle())).topic, 'World history');
      final job = (await work(t, () => db.select(db.jobs).getSingle()));
      expect((job.kind, job.intervalMinutes, job.windowStartMinute), ('card_drop', 120, 600));
    });
  });

  testWidgets('if questions can\'t be written, the form stays and nothing is saved', (t) async {
    final c = AppContext.withClient(db, _Writer(fails: true), ModelSettings(chatModel: 'm', fastModel: 'm'));
    await show(t, StartScreen(ctx: c, askTimes: true), () async {
      await t.tap(find.text('World history'));
      await t.ensureVisible(find.text('Start learning'));
      await t.pumpAndSettle();
      await t.tap(find.text('Start learning'));
      await settle(t, () => find.textContaining('ready-made questions below').evaluate().isNotEmpty);
      expect(find.textContaining('ready-made questions below'), findsOneWidget);
      expect(await work(t, () => db.select(db.jobs).get()), isEmpty);
    });
  });

  testWidgets('without an API key, ready-made questions are the way in', (t) async {
    final c = AppContext.withClient(db, GeminiClient(''), ModelSettings(chatModel: 'm', fastModel: 'm'));
    await show(t, StartScreen(ctx: c, askTimes: false), () async {
      expect(find.text('Choose a deck'), findsOneWidget);
      expect(find.text('Start learning'), findsNothing);
    });
  });

  testWidgets('me shows how much is remembered and leads to the rest', (t) async {
    await addCard(t, 'Rust');
    await show(t, MeScreen(ctx: ctx, onReset: () {}), () async {
      expect(find.text('90% today'), findsOneWidget);
      for (final text in ['Knock times', 'Reminders and schedules', 'What I know about you', 'Import questions', 'Settings']) {
        await t.scrollUntilVisible(find.text(text), 100, scrollable: find.byType(Scrollable).first);
      }
    });
  });

  testWidgets('the app opens on Today, with three tabs', (t) async {
    await show(t, HomeShell(ctx: ctx, onReset: () {}), () async {
      expect(find.byType(NavigationDestination), findsNWidgets(3));
      expect(find.text('What do you want to learn?'), findsOneWidget);
      await t.tap(find.text('Me'));
      await t.pumpAndSettle();
      expect(find.text('Knock times'), findsOneWidget);
    });
  });

  testWidgets('course and saved lesson', (t) async {
    await lesson(t);
    await show(t, CourseScreen(ctx: ctx, topic: 'Rust'), () async {
      expect(find.text('0 of 1 lessons done'), findsOneWidget);
    });
  });

  testWidgets('a saved lesson opens without Gemini', (t) async {
    final l = await lesson(t);
    await show(t, LessonScreen(ctx: ctx, lesson: l), () async {
      expect(find.text('A value has one owner.'), findsOneWidget);
    });
  });

  const code = 'function f() { return this.name; }\nconst b = f.bind({ name: "Ravi" }); // a long line that scrolls\n';

  testWidgets('a code card hides its answer until revealed, also from a notification', (t) async {
    final id = (await t.runAsync(() => db.into(db.studyCards).insert(StudyCardsCompanion.insert(
        topic: 'JS', front: 'What prints?', back: 'Ravi\n\nWhy: bind is permanent.', code: const Value(code)))))!;
    await show(t, ReviewScreen(learning: ctx.learning, focusCardId: id), () async {
      expect(find.text(code), findsOneWidget);
      expect(find.text('Written by AI, not checked'), findsOneWidget);
      expect(find.text('Ravi'), findsNothing);
      await t.enterText(find.byType(TextField), 'Meera');
      await t.tap(find.text('Explain it first'));
      await t.pump();
      await t.enterText(find.byType(TextField).last, 'call wins');
      await t.tap(find.text('Show answer'));
      await t.pump();
      expect(find.text('Meera'), findsOneWidget);
      expect(find.text('Ravi'), findsOneWidget);
      expect(find.text('Why: bind is permanent.'), findsOneWidget);
      expect(find.text('Check my explanation'), findsOneWidget);
      expect(find.text('Good'), findsOneWidget);
    });
  });

  testWidgets('an ordinary card from a notification shows its answer', (t) async {
    final id = (await t.runAsync(() =>
        db.into(db.studyCards).insert(StudyCardsCompanion.insert(topic: 'x', front: 'Q', back: 'the answer'))))!;
    await show(t, ReviewScreen(learning: ctx.learning, focusCardId: id), () async {
      expect(find.text('the answer'), findsOneWidget);
      expect(find.text('Written by AI, not checked'), findsNothing);
    });
  });

  testWidgets('a card can be edited while reviewing', (t) async {
    await t.runAsync(() => db.into(db.studyCards).insert(
        StudyCardsCompanion.insert(topic: 'x', front: 'Old question', back: 'a')));
    var n = 0;
    await show(t, ReviewScreen(learning: ctx.learning), () async {
      await t.tap(find.byTooltip('Edit card'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, 'New question ${++n}');
      await t.tap(find.text('Save'));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await t.pumpAndSettle();
      expect(find.text('New question $n'), findsOneWidget);
    });
  });

  testWidgets('drill shows one question at a time', (t) async {
    const drill = Drill('Closures', code, ['First?', 'Second?', 'Third?', 'Fourth?']);
    await show(t, DrillScreen(ctx: ctx, drill: drill), () async {
      expect(find.text('First?'), findsOneWidget);
      expect(find.text('Second?'), findsNothing);
      await t.enterText(find.byType(TextField), 'one');
      await t.ensureVisible(find.text('Next question'));
      await t.tap(find.text('Next question'));
      await t.pump();
      expect(find.text('Second?'), findsOneWidget);
      await t.ensureVisible(find.text('Previous question'));
      await t.tap(find.text('Previous question'));
      await t.pump();
      expect(find.text('one'), findsOneWidget);
    });
  });

  testWidgets('drill setup', (t) async {
    await show(t, DrillScreen(ctx: ctx), () async {
      await t.scrollUntilVisible(find.text('Start'), 100, scrollable: find.byType(Scrollable).first);
      expect(find.text('Start'), findsOneWidget);
    });
  });

  testWidgets('a lesson in steps waits for a guess', (t) async {
    final l = await lesson(t);
    await t.runAsync(() => db.update(db.lessons).write(const LessonsCompanion(content: Value(
        '{"steps":[{"text":"A puzzle.","question":"Who frees it?","options":["You","The owner"],'
        '"answer_index":1,"reveal":"The owner does."},{"text":"The idea."}]}'))));
    await show(t, LessonScreen(ctx: ctx, lesson: l), () async {
      expect(find.text('A puzzle.'), findsOneWidget);
      expect(find.text('The owner does.'), findsNothing);
      expect(find.text('Continue'), findsNothing);
      await t.tap(find.text('You'));
      await t.pump();
      expect(find.text('Good guess, but no.'), findsOneWidget);
      expect(find.text('The owner does.'), findsOneWidget);
      expect(find.text('Done, make flashcards'), findsNothing);
      await t.tap(find.text('Continue'));
      await t.pump();
      expect(find.text('The idea.'), findsOneWidget);
      await t.scrollUntilVisible(find.text('Done, make flashcards'), 100, scrollable: find.byType(Scrollable).first);
    });
  });

  testWidgets('interview list and report', (t) async {
    await t.runAsync(() => db.into(db.interviews).insert(InterviewsCompanion.insert(
        role: 'Engineer', level: 'senior', mode: 'technical', report: const Value(_report))));
    await show(t, InterviewsScreen(ctx: ctx), () async {
      expect(find.text('7'), findsOneWidget);
      await t.tap(find.text('senior Engineer'));
      await t.pumpAndSettle();
      expect(find.text('7 / 10'), findsOneWidget);
      expect(find.textContaining('"um" × 3'), findsOneWidget);
    });
  });

  testWidgets('interview setup', (t) async {
    await show(t, InterviewSetupScreen(ctx: ctx), () async {
      expect(find.text('Role'), findsOneWidget);
    });
  });

  testWidgets('interview session', (t) async {
    final i = (await t.runAsync(() async {
      final created = await ctx.interviews
          .create(InterviewsCompanion.insert(role: 'Engineer', level: 'senior', mode: 'technical'));
      await ctx.interviews.addTurn(created.id, 'model', 'Tell me about yourself');
      return created;
    }))!;
    await show(t, InterviewSessionScreen(ctx: ctx, interview: i), () async {
      expect(find.text('Tell me about yourself'), findsOneWidget);
      expect(find.text('Live voice interview'), findsOneWidget);
    });
  });

  testWidgets('settings', (t) async {
    await show(t, SettingsScreen(ctx: ctx, onReset: () {}), () async {
      await t.scrollUntilVisible(find.text('App lock'), 200);
      expect(find.text('App lock'), findsOneWidget);
    });
  });

  testWidgets('the model can be changed without the API key', (t) async {
    final settings = ModelSettings(chatModel: 'model-a', fastModel: 'model-a');
    final c = AppContext.withClient(db, _Models(), settings);
    await show(t, SettingsScreen(ctx: c, onReset: () => fail('must not restart')), () async {
      final next = settings.chatModel == 'model-a' ? 'model-b' : 'model-a';
      await t.tap(find.text('Chat model'));
      await t.pumpAndSettle();
      expect(find.text('model-b-tts'), findsNothing);
      await t.tap(find.descendant(of: find.byType(BottomSheet), matching: find.text(next)));
      await t.pumpAndSettle();
      expect((settings.chatModel, settings.fastModel), (next, 'model-a'));
      expect((await Secrets.models()).chatModel, next);
      expect(await Secrets.apiKey(), 'test');
    });
  });

  testWidgets('opening Change API key keeps the old key', (t) async {
    await show(t, SettingsScreen(ctx: ctx, onReset: () {}), () async {
      await t.scrollUntilVisible(find.text('Change API key'), 200);
      await t.ensureVisible(find.text('Change API key'));
      await t.pumpAndSettle();
      await t.tap(find.text('Change API key'));
      await t.pumpAndSettle();
      expect(find.text('Gemini API key (optional)'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(await Secrets.apiKey(), 'test');
    });
  });

  testWidgets('schedules', (t) async {
    await t.runAsync(
        () => db.into(db.jobs).insert(JobsCompanion.insert(kind: 'briefing', title: 'Morning', payload: '')));
    await show(t, SchedulesScreen(ctx: ctx), () async => expect(find.text('Morning'), findsOneWidget));
  });

  testWidgets('chat', (t) async {
    await show(t, ChatScreen(ctx: ctx), () async => expect(find.byIcon(Icons.mic_none), findsOneWidget));
  });

  testWidgets('chat shows answers to tap and hides their line', (t) async {
    await t.runAsync(() => db.into(db.messages).insert(
        MessagesCompanion.insert(role: 'model', content: 'When do you wake up?\nOPTIONS: At 6:00 | At 7:00 | Skip')));
    await show(t, ChatScreen(ctx: ctx), () async {
      expect(find.text('When do you wake up?'), findsOneWidget);
      expect(find.widgetWithText(ActionChip, 'At 7:00'), findsOneWidget);
      expect(find.textContaining('OPTIONS'), findsNothing);
      await t.enterText(find.byType(TextField), 'teach kube');
      await t.pump();
      expect(find.widgetWithText(ActionChip, 'Teach me Kubernetes'), findsOneWidget);
      expect(find.widgetWithText(ActionChip, 'At 7:00'), findsNothing);
      await t.enterText(find.byType(TextField), '');
    });
  });

  testWidgets('new topic: type a little, then pick', (t) async {
    await show(t, StartScreen(ctx: ctx, askTimes: true), () async {
      await t.enterText(find.byType(TextField), 'kub');
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(ListTile, 'Kubernetes'));
      await t.pumpAndSettle();
      expect(t.widget<TextField>(find.byType(TextField)).controller!.text, 'Kubernetes');
      expect(find.widgetWithText(ListTile, 'Kubernetes'), findsNothing);
    });
  });

  testWidgets('typed text that is not on the list is kept', (t) async {
    await show(t, InterviewSetupScreen(ctx: ctx), () async {
      await t.enterText(find.byType(TextField).first, 'Java');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(t.widget<TextField>(find.byType(TextField).first).controller!.text, 'Java');
    });
  });

  testWidgets('a memory fact can be picked', (t) async {
    await show(t, MemoryScreen(ctx: ctx), () async {
      await t.tap(find.byTooltip('Add a fact'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Show list'));
      await t.pumpAndSettle();
      await t.tap(find.text('User wants to get a new job'));
      await t.pumpAndSettle();
      expect(t.widget<TextField>(find.byType(TextField)).controller!.text, 'User wants to get a new job');
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
    });
  });

  testWidgets('a schedule is created without typing', (t) async {
    await show(t, SchedulesScreen(ctx: ctx), () async {
      await t.runAsync(() => db.delete(db.jobs).go());
      await t.tap(find.text('New schedule'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Show list'));
      await t.pumpAndSettle();
      await t.tap(find.text('Drink water'));
      await t.pumpAndSettle();
      for (final label in ['Repeat', '3 hours', 'Weekdays', 'Create']) {
        await t.ensureVisible(find.text(label));
        await t.pumpAndSettle();
        await t.tap(find.text(label));
        await t.pump();
      }
      // Saving goes back and forth between the database and phone plugins.
      for (var i = 0; i < 20 && find.byType(NewScheduleScreen).evaluate().isNotEmpty; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await t.pumpAndSettle();
      }
      final job = (await t.runAsync(() => db.select(db.jobs).getSingle()))!;
      expect((job.kind, job.title, job.intervalMinutes, job.daysMask), ('reminder', 'Drink water', 180, 31));
      expect(job.nextRunAt, isNot(null));
      expect(find.byType(NewScheduleScreen), findsNothing);
    });
  });

  testWidgets('every kind of schedule fits the screen', (t) async {
    await show(t, NewScheduleScreen(ctx: ctx), () async {
      for (final kind in ['Questions', 'Daily briefing', 'AI update', 'Watch a web page']) {
        await t.ensureVisible(find.text(kind));
        await t.pumpAndSettle();
        await t.tap(find.text(kind));
        await t.pumpAndSettle();
      }
    });
  });

  testWidgets('app lock', (t) async {
    // Off: straight through. On, with no biometrics here: stays locked.
    await t.pumpWidget(MaterialApp(home: AppLock(key: UniqueKey(), child: const Text('private'))));
    await t.pump(const Duration(milliseconds: 50));
    expect(find.text('Unlock'), findsNothing);

    FlutterSecureStorage.setMockInitialValues({'app_lock': 'true'});
    await t.pumpWidget(MaterialApp(home: AppLock(key: UniqueKey(), child: const Text('private'))));
    await t.pump(const Duration(milliseconds: 50));
    expect(find.text('Unlock'), findsOneWidget);
    await t.runAsync(db.close);
  });
}
