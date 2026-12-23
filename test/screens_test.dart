import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ulearn_app/core/app_context.dart';
import 'package:ulearn_app/core/db/database.dart';
import 'package:ulearn_app/features/interview/interview_screens.dart';
import 'package:ulearn_app/features/interview/interview_session_screen.dart';
import 'package:ulearn_app/features/learn/course_screen.dart';
import 'package:ulearn_app/features/interview/drill_screen.dart';
import 'package:ulearn_app/features/learn/learn_screen.dart';
import 'package:ulearn_app/features/learn/review_screen.dart';
import 'package:ulearn_app/core/interview/drill_service.dart';
import 'package:ulearn_app/features/lock/app_lock.dart';
import 'package:ulearn_app/features/schedules/schedules_screen.dart';
import 'package:ulearn_app/features/settings/settings_screen.dart';
import 'package:ulearn_app/features/chat/chat_screen.dart';

const _report = '{"score":7,"summary":"Solid.","strengths":["Clear"],"weak_areas":["Numbers"],'
    '"answers":[{"question":"Tell me","score":6,"feedback":"ok","better_answer":"better"}],"fillers":{"um":3}}';

void main() {
  late AppDatabase db;
  late AppContext ctx;

  setUp(() async {
    // Phone-only plugins: speech in and out.
    for (final name in ['flutter_tts', 'plugin.csdcorp.com/speech_to_text']) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(name), (_) async => 1);
    }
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

  testWidgets('learn shows interviews and courses', (t) async {
    await lesson(t);
    await show(t, LearnScreen(ctx: ctx), () async {
      expect(find.text('Mock interviews'), findsOneWidget);
      expect(find.text('Code drills'), findsOneWidget);
      expect(find.byTooltip('Import deck'), findsOneWidget);
      await t.scrollUntilVisible(find.text('Lesson 1 of 1: Ownership'), 100);
      expect(find.text('Lesson 1 of 1: Ownership'), findsOneWidget);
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

  testWidgets('schedules', (t) async {
    await t.runAsync(
        () => db.into(db.jobs).insert(JobsCompanion.insert(kind: 'briefing', title: 'Morning', payload: '')));
    await show(t, SchedulesScreen(ctx: ctx), () async => expect(find.text('Morning'), findsOneWidget));
  });

  testWidgets('chat', (t) async {
    await show(t, ChatScreen(ctx: ctx), () async => expect(find.byIcon(Icons.mic_none), findsOneWidget));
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
