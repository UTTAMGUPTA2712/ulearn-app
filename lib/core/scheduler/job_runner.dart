import 'dart:math';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show debugPrint;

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
    final c = ctx;
    if (c == null) {
      await Notifier.show(job.id, job.title, '${job.payload}\n\n(Add your Gemini API key to get AI answers.)',
          payload: 'job:${job.id}');
      throw StateError('Add your Gemini API key to run AI jobs');
    }
    final GeminiResult result;
    try {
      final profile = await c.memory.profileText(query: job.payload);
      result = await _generateTask(c, job, profile);
    } catch (e) {
      // The user still gets a knock, so a flaky connection never means silence.
      await Notifier.show(job.id, job.title, '${job.payload}\n\n(I couldn\'t reach the AI: $e)',
          payload: 'job:${job.id}');
      rethrow;
    }
    final text = result.text.isEmpty ? '(no result)' : result.text;
    await Notifier.show(job.id, job.title, text);
    await db.into(db.messages).insert(
        MessagesCompanion.insert(role: 'model', content: '${job.title}\n\n$text'));
    return text;
  }

  Future<GeminiResult> _generateTask(AppContext c, Job job, String profile) async {
    return c.gemini.generate(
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
  }

  // ---------------------------------------------------------- card_drop

  Future<String> _cardDrop(Job job) async {
    final learning = LearningService(db);
    final due = await learning.due(limit: 20);
    if (due.isNotEmpty) {
      // Avoid repeating a card the user ignored in the last few drops.
      final recent = await (db.select(db.jobRuns)
            ..where((t) => t.jobId.equals(job.id))
            ..orderBy([(t) => OrderingTerm.desc(t.id)])
            ..limit(3))
          .get();
      final recentIds = {for (final r in recent) int.tryParse((r.output ?? '').replaceFirst('card ', ''))};
      final card = due.firstWhere((c) => !recentIds.contains(c.id), orElse: () => due.first);
      return _showCard(card);
    }

    // No cards due: generate a fresh quick fact on the job's topic, or if the AI
    // is out of reach, bring the next card forward. A knock never goes missing.
    final topics = job.payload.isEmpty ? await learning.topicNames() : [job.payload];
    if (topics.isEmpty) {
      await Notifier.show(job.id, 'No questions yet',
          'Open LearnKnock and make some cards. I\'ll knock with them from then on.',
          payload: 'chat');
      return 'no cards yet';
    }
    final c = ctx;
    if (c != null) {
      try {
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
        if (result.text.isNotEmpty) {
          await Notifier.show(job.id, 'Did you know: $topic', result.text, payload: 'job:${job.id}');
          return result.text;
        }
      } catch (e) {
        debugPrint('quick fact failed: $e');
      }
    }
    final early = await (db.select(db.studyCards)
          ..where((t) => topics.length == 1 ? t.topic.equals(topics.first) : t.topic.isIn(topics))
          ..orderBy([(t) => OrderingTerm.asc(t.due)])
          ..limit(1))
        .getSingleOrNull();
    if (early != null) return _showCard(early);
    return 'nothing to ask yet';
  }

  Future<String> _showCard(StudyCard card) async {
    await Notifier.show(
      900000 + card.id,
      card.topic,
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
}
