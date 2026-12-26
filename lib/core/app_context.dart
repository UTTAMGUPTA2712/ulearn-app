import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart';

import 'agent/agent.dart';
import 'db/database.dart';
import 'google/google_services.dart';
import 'interview/drill_service.dart';
import 'interview/interview_service.dart';
import 'learning/learning_service.dart';
import 'learning/lesson_service.dart';
import 'llm/gemini_client.dart';
import 'memory/memory_service.dart';
import 'scheduler/scheduler.dart';
import 'secure/secrets.dart';

/// Everything a screen or background job needs, wired once per isolate.
class AppContext {
  AppContext._(this.db, this.gemini, this.settings);

  /// With a stand-in for Gemini.
  @visibleForTesting
  AppContext.withClient(this.db, this.gemini, this.settings);

  final AppDatabase db;
  final GeminiClient gemini;
  final ModelSettings settings;

  late final MemoryService memory = MemoryService(db, gemini, settings);
  late final Scheduler scheduler = Scheduler(db);
  late final LearningService learning = LearningService(db, this);
  late final LessonService lessons = LessonService(this);
  late final InterviewService interviews = InterviewService(this);
  late final DrillService drills = DrillService(this);
  late final GoogleServices google = GoogleServices();
  late final Agent agent = Agent(this);

  /// Returns null until the user has saved an API key.
  static Future<AppContext?> create(AppDatabase db) async {
    var key = await Secrets.apiKey();
    if (key == null || key.isEmpty) {
      // Without a key the app still works for ready-made cards and reminders;
      // anything that needs AI says so.
      if (!await Secrets.flag(Secrets.offlineMode)) return null;
      key = '';
    }
    final settings = await Secrets.models();
    final gemini = GeminiClient(key, onUsage: (model, purpose, prompt, output, {cached = 0}) async {
      await db.into(db.llmUsage).insert(LlmUsageCompanion.insert(
            model: model,
            purpose: purpose,
            promptTokens: prompt,
            outputTokens: output,
            cachedTokens: Value(cached),
          ));
    });
    return AppContext._(db, gemini, settings);
  }
}
