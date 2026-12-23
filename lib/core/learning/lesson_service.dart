import 'dart:convert';

import 'package:drift/drift.dart';

import '../app_context.dart';
import '../db/database.dart';
import '../llm/gemini_client.dart';
import 'lesson_content.dart';
import 'teaching_style.dart';

/// A syllabus per topic. The outline is made once; each lesson's text is
/// written the first time it is opened, then kept.
class LessonService {
  LessonService(this.ctx);

  final AppContext ctx;

  AppDatabase get _db => ctx.db;

  Stream<List<Lesson>> watch(String topic) => (_db.select(_db.lessons)
        ..where((t) => t.topic.equals(topic))
        ..orderBy([(t) => OrderingTerm.asc(t.position)]))
      .watch();

  Stream<List<Lesson>> watchAll() =>
      (_db.select(_db.lessons)..orderBy([(t) => OrderingTerm.asc(t.position)])).watch();

  Future<List<Lesson>> list(String topic) => (_db.select(_db.lessons)
        ..where((t) => t.topic.equals(topic))
        ..orderBy([(t) => OrderingTerm.asc(t.position)]))
      .get();

  /// Replaces any earlier syllabus for [topic].
  Future<int> createSyllabus(String topic, {int count = 8, String level = 'beginner'}) async {
    final name = topic.trim();
    final profile = await ctx.memory.profileText(query: name);
    final result = await ctx.gemini.generate(
      model: ctx.settings.chatModel,
      purpose: 'syllabus',
      system: 'You design short courses read on a phone. Each lesson takes 5-10 minutes, teaches one '
          'thing and builds on the ones before it. Give lessons titles that make one curious, such as a question '
          'or a problem to solve, but still say what they are about. Tailor to the learner.\nAbout the learner:\n$profile',
      contents: [GeminiClient.userText('Topic: $name\nLevel: $level\nNumber of lessons: $count')],
      responseSchema: _syllabusSchema,
    );
    final lessons = [
      for (final l in ((jsonDecode(result.text) as Map)['lessons'] as List? ?? const []).cast<Map>())
        if ('${l['title'] ?? ''}'.trim().isNotEmpty) l,
    ];
    if (lessons.isEmpty) throw GeminiException('No lessons came back, try again');
    await _db.transaction(() async {
      await (_db.delete(_db.lessons)..where((t) => t.topic.equals(name))).go();
      for (final (i, l) in lessons.indexed) {
        await _db.into(_db.lessons).insert(LessonsCompanion.insert(
              topic: name,
              position: i + 1,
              title: '${l['title']}'.trim(),
              summary: '${l['summary'] ?? ''}'.trim(),
            ));
      }
    });
    return lessons.length;
  }

  Future<String> content(Lesson lesson) async {
    final saved = await (_db.select(_db.lessons)..where((t) => t.id.equals(lesson.id))).getSingleOrNull();
    if (saved?.content case final text?) return text;
    final outline = (await list(lesson.topic)).map((l) => '${l.position}. ${l.title}: ${l.summary}').join('\n');
    final profile = await ctx.memory.profileText(query: lesson.topic);
    final result = await ctx.gemini.generate(
      model: ctx.settings.chatModel,
      purpose: 'lesson',
      system: 'You are an expert teacher. Write one lesson for a phone as 4-6 steps of 40-100 words each. '
          '$teachingStyle '
          'Step 1 is the hook. Most steps end with a "question" the learner guesses at before going on: 2-4 '
          'short "options", one correct, the others what people really tend to think, and a "reveal" that '
          'explains why in 1-3 sentences. The text must not give the answer away. Cover one common mistake. '
          'The last step has no question: say the idea in one line and give one thing to try today. '
          'Plain text, no Markdown, except that code goes in ``` blocks.\n'
          'About the learner:\n$profile',
      contents: [
        GeminiClient.userText('Course: ${lesson.topic}\nOutline:\n$outline\n\n'
            'Write lesson ${lesson.position}: ${lesson.title}'),
      ],
      responseSchema: LessonContent.schema,
    );
    if (result.text.isEmpty || LessonContent.parse(result.text).steps.isEmpty) throw GeminiException('The lesson came back empty, try again');
    await (_db.update(_db.lessons)..where((t) => t.id.equals(lesson.id)))
        .write(LessonsCompanion(content: Value(result.text)));
    return result.text;
  }

  /// Marks a lesson done and, optionally, makes review cards from it.
  Future<int> complete(Lesson lesson, {bool makeCards = true}) async {
    final cards = makeCards
        ? await ctx.learning.cardsFromText(lesson.topic, LessonContent.parse(await content(lesson)).plainText, count: 5)
        : 0;
    await (_db.update(_db.lessons)..where((t) => t.id.equals(lesson.id)))
        .write(LessonsCompanion(completedAt: Value(DateTime.now())));
    return cards;
  }

  Future<void> deleteTopic(String topic) =>
      (_db.delete(_db.lessons)..where((t) => t.topic.equals(topic))).go();

  static const _syllabusSchema = {
    'type': 'OBJECT',
    'properties': {
      'lessons': {
        'type': 'ARRAY',
        'items': {
          'type': 'OBJECT',
          'properties': {
            'title': {'type': 'STRING'},
            'summary': {'type': 'STRING', 'description': 'One sentence: what the learner can do after it'},
          },
          'required': ['title', 'summary'],
        },
      },
    },
    'required': ['lessons'],
  };
}
