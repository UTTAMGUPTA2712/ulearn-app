import 'dart:math';

import 'package:drift/drift.dart';

import '../app_context.dart';
import '../backup/auto_backup.dart';
import '../db/database.dart';
import '../learning/learning_service.dart';
import '../llm/gemini_client.dart';
import '../notifications/notification_actions.dart';
import '../notifications/notifier.dart';
import 'scheduler.dart';
import 'watchers.dart';

/// Executes one job by kind. Returns a short text stored in job_runs.output.
class JobRunner {
  JobRunner(this.db, this.ctx);

  final AppDatabase db;

  /// Null when no API key is configured; only non-LLM jobs can run then.
  final AppContext? ctx;

  Future<String> run(Job job) async {
    switch (job.kind) {
      case 'reminder':
      case 'nudge':
      case Scheduler.snoozeKind:
        await Notifier.show(
          job.id,
          job.title,
          job.payload,
          payload: 'job:${job.id}',
          actions: [
            Notifier.action(Notifier.jobDone, 'Done'),
            Notifier.action(Notifier.jobSnooze, 'Snooze $snoozeMinutes min'),
          ],
        );
        return 'notified';
      case 'llm_task':
        return _llmTask(job);
      case 'card_drop':
        return _cardDrop(job);
      case 'page_watch':
        return Watchers(db, _need()).pageWatch(job);
      case 'briefing':
        return Watchers(db, _need()).briefing(job);
      case 'backup':
        return DriveBackup(_need()).run();
      default:
        throw StateError('Unknown job kind: ${job.kind}');
    }
  }

  AppContext _need() =>
      ctx ?? (throw StateError('Add your Gemini API key to run AI jobs'));

  // ----------------------------------------------------------- llm_task

  Future<String> _llmTask(Job job) async {
    final c = _need();
    final profile = await c.memory.profileText(query: job.payload);
    final result = await c.gemini.generate(
      model: c.settings.fastModel,
      purpose: 'job:${job.id}',
      system: 'You are the user\'s personal assistant running a scheduled task '
          'in the background. The answer is shown as a phone notification: '
          'keep it under 400 characters, plain text, no preamble.\n'
          'Current time: ${DateTime.now()}\n'
          'What you know about the user:\n$profile',
      contents: [GeminiClient.userText(job.payload)],
      tools: [GeminiClient.googleSearchTool],
    );
    final text = result.text.isEmpty ? '(no result)' : result.text;
    await Notifier.show(job.id, job.title, text);
    await db.into(db.messages).insert(
        MessagesCompanion.insert(role: 'model', content: '⏰ ${job.title}\n\n$text'));
    return text;
  }

  // ---------------------------------------------------------- card_drop

  Future<String> _cardDrop(Job job) async {
    final due = await LearningService(db).due(limit: 20);
    if (due.isNotEmpty) {
      // Avoid repeating a card the user ignored in the last few drops.
      final recent = await (db.select(db.jobRuns)
            ..where((t) => t.jobId.equals(job.id))
            ..orderBy([(t) => OrderingTerm.desc(t.id)])
            ..limit(3))
          .get();
      final recentIds = {for (final r in recent) int.tryParse((r.output ?? '').replaceFirst('card ', ''))};
      final card = due.firstWhere((c) => !recentIds.contains(c.id), orElse: () => due.first);
      await Notifier.show(
        900000 + card.id,
        '🧠 ${card.topic}',
        '${card.plainFront}\n\nTap to see the ${card.hasCode ? 'code' : 'answer'}.',
        payload: 'card:${card.id}',
        // A code question can't be answered without seeing the code.
        actions: [
          if (!card.hasCode) ...[
            Notifier.action(Notifier.cardAgain, 'Forgot'),
            Notifier.action(Notifier.cardGood, 'Got it'),
          ],
        ],
      );
      return 'card ${card.id}';
    }

    // No cards due: generate a fresh quick fact on the job's topic.
    final c = ctx;
    if (c == null) return 'no cards due';
    final topics = job.payload.isEmpty ? await LearningService(db).topicNames() : [job.payload];
    if (topics.isEmpty) return 'nothing to ask yet';
    final topic = topics[Random().nextInt(topics.length)];
    final recent = await (db.select(db.jobRuns)
          ..where((t) => t.jobId.equals(job.id) & t.status.equals('ok'))
          ..orderBy([(t) => OrderingTerm.desc(t.id)])
          ..limit(10))
        .get();
    final avoid = recent.map((r) => '- ${r.output}').join('\n');
    final result = await c.gemini.generate(
      model: c.settings.fastModel,
      purpose: 'fact:${job.id}',
      system: 'Write one surprising, accurate quick fact the user probably does not '
          'know, under 300 characters, plain text. Say why it matters or what it explains. '
          'Do not repeat earlier facts.',
      contents: [GeminiClient.userText('Topic: $topic\nEarlier facts:\n$avoid')],
    );
    await Notifier.show(job.id, '💡 $topic', result.text);
    return result.text;
  }
}
