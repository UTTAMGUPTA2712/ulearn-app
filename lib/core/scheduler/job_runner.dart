import 'dart:convert';

import 'package:dio/dio.dart';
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
      case 'news_watch':
        return _newsWatch(job);
      case 'card_drop':
        return _cardDrop(job);
      case 'page_watch':
        return Watchers(db, _need()).pageWatch(job);
      case 'price_alert':
        return Watchers(db, _need()).priceAlert(job);
      case 'market_summary':
        return Watchers(db, _need()).marketSummary(job);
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

  // --------------------------------------------------------- news_watch

  Future<String> _newsWatch(Job job) async {
    final c = _need();
    final config = jsonDecode(job.payload) as Map<String, dynamic>;
    final queries = ((config['queries'] as List?) ?? const []).map((e) => '$e').toList();
    final threshold = (config['threshold'] as num?)?.toInt() ?? 7;
    if (queries.isEmpty) return 'no queries configured';

    final dio = Dio(BaseOptions(
      responseType: ResponseType.plain,
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
    ));

    final fresh = <({String title, String link, String query})>[];
    for (final q in queries) {
      final res = await dio.get<String>(
        'https://news.google.com/rss/search',
        queryParameters: {'q': '$q when:1d'},
      );
      for (final item in parseRss(res.data ?? '')) {
        final seen = await (db.select(db.seenItems)..where((t) => t.hash.equals(item.link)))
            .getSingleOrNull();
        if (seen != null) continue;
        await db.into(db.seenItems).insert(
            SeenItemsCompanion.insert(hash: item.link, source: 'news'),
            mode: InsertMode.insertOrIgnore);
        fresh.add((title: item.title, link: item.link, query: q));
      }
    }
    // No new headlines → no LLM call. This keeps background polling cheap.
    if (fresh.isEmpty) return 'no new headlines';

    final batch = fresh.take(30).toList();
    final profile = await c.memory.profileText(query: queries.join(', '));
    final listing = [
      for (var i = 0; i < batch.length; i++) '$i. [${batch[i].query}] ${batch[i].title}',
    ].join('\n');

    final result = await c.gemini.generate(
      model: c.settings.fastModel,
      purpose: 'news:${job.id}',
      temperature: 0,
      system: 'You screen news for a retail investor. For each headline, score how '
          'likely it is to move the related stock or the user\'s holdings: '
          '0 = irrelevant, 10 = major price-moving event. Be strict; most news is 0-4.\n'
          'What you know about the user:\n$profile',
      contents: [GeminiClient.userText(listing)],
      responseSchema: _newsSchema,
    );

    final items = ((jsonDecode(result.text) as Map)['items'] as List? ?? const []).cast<Map>();
    var alerts = 0;
    for (final it in items) {
      final index = (it['index'] as num?)?.toInt();
      final impact = (it['impact'] as num?)?.toInt() ?? 0;
      if (index == null || index < 0 || index >= batch.length || impact < threshold) continue;
      final arrow = switch (it['direction']) { 'up' => '▲', 'down' => '▼', _ => '•' };
      await Notifier.show(
        job.id * 1000 + index,
        '$arrow $impact/10 · ${batch[index].query}',
        '${batch[index].title}\n\n${it['reason'] ?? ''}\n${batch[index].link}',
      );
      alerts++;
    }
    return '${fresh.length} new headlines, $alerts alerts';
  }

  static const _newsSchema = {
    'type': 'OBJECT',
    'properties': {
      'items': {
        'type': 'ARRAY',
        'items': {
          'type': 'OBJECT',
          'properties': {
            'index': {'type': 'INTEGER'},
            'impact': {'type': 'INTEGER'},
            'direction': {'type': 'STRING', 'enum': ['up', 'down', 'unclear']},
            'reason': {'type': 'STRING'},
          },
          'required': ['index', 'impact', 'direction', 'reason'],
        },
      },
    },
    'required': ['items'],
  };

  /// Minimal RSS parser for Google News feeds.
  static List<({String title, String link})> parseRss(String xml) {
    String tag(String s, String name) {
      final m = RegExp('<$name>([\\s\\S]*?)</$name>').firstMatch(s);
      return (m?.group(1) ?? '').replaceAll(RegExp(r'<!\[CDATA\[|\]\]>'), '').trim();
    }

    String unescape(String s) => s
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&amp;', '&');

    return [
      for (final m in RegExp(r'<item>([\s\S]*?)</item>').allMatches(xml))
        (title: unescape(tag(m.group(1)!, 'title')), link: tag(m.group(1)!, 'link')),
    ].where((e) => e.link.isNotEmpty && e.title.isNotEmpty).toList();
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
      contents: [GeminiClient.userText('Topic: ${job.payload}\nEarlier facts:\n$avoid')],
    );
    await Notifier.show(job.id, '💡 ${job.title}', result.text);
    return result.text;
  }
}
