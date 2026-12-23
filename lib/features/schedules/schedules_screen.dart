import 'package:drift/drift.dart' show BooleanExpressionOperators, OrderingTerm;
import 'package:flutter/material.dart';

import '../../core/app_context.dart';
import '../../core/db/database.dart';
import '../../core/scheduler/scheduler.dart';
import 'new_schedule_screen.dart';

class SchedulesScreen extends StatelessWidget {
  const SchedulesScreen({super.key, required this.ctx});

  final AppContext ctx;

  static const _icons = {
    'reminder': Icons.alarm,
    'nudge': Icons.directions_walk,
    'llm_task': Icons.auto_awesome,
    'news_watch': Icons.show_chart,
    'card_drop': Icons.style,
    'page_watch': Icons.find_in_page_outlined,
    'market_summary': Icons.candlestick_chart_outlined,
    'price_alert': Icons.price_change_outlined,
    'briefing': Icons.wb_sunny_outlined,
    'backup': Icons.cloud_upload_outlined,
  };

  static const _names = {
    'reminder': 'Reminder',
    'nudge': 'Reminder',
    'llm_task': 'AI update',
    'news_watch': 'Stock news',
    'card_drop': 'Flashcards and facts',
    'page_watch': 'Web page watch',
    'market_summary': 'Market summary',
    'price_alert': 'Price alert',
    'briefing': 'Briefing',
    'backup': 'Backup',
  };

  @override
  Widget build(BuildContext context) {
    final db = ctx.db;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Schedules'),
        actions: [
          IconButton(
            tooltip: 'Run due jobs now',
            icon: const Icon(Icons.play_circle_outline),
            onPressed: () async {
              final n = await ctx.scheduler.runDue(ctx);
              await ctx.scheduler.armNext();
              if (context.mounted) {
                ScaffoldMessenger.of(context)
                    .showSnackBar(SnackBar(content: Text('Ran $n due job(s)')));
              }
            },
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => NewScheduleScreen(ctx: ctx),
        )),
        icon: const Icon(Icons.add),
        label: const Text('New schedule'),
      ),
      body: StreamBuilder<List<Job>>(
        stream: (db.select(db.jobs)
              ..where((t) => t.kind.equals(Scheduler.snoozeKind).not())
              ..orderBy([(t) => OrderingTerm.asc(t.nextRunAt)]))
            .watch(),
        builder: (context, snap) {
          final jobs = snap.data ?? const <Job>[];
          if (jobs.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'No schedules yet.\n\nTap “New schedule” to pick one, or ask in Chat, for example:\n'
                  '“Remind me to walk every 2 hours between 10:00 and 18:00 on weekdays”\n'
                  '“Watch news on my stocks every 30 min from 9:15 to 15:30”\n'
                  '“Send me a quick fact about astronomy every day at 8pm”',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.only(bottom: 96),
            itemCount: jobs.length,
            itemBuilder: (context, i) {
              final job = jobs[i];
              return ListTile(
                contentPadding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
                leading: Icon(_icons[job.kind] ?? Icons.event),
                title: Text(job.title),
                subtitle: Text('${_names[job.kind] ?? job.kind}, ${Scheduler.describe(job)}\n'
                    '${job.enabled && job.nextRunAt != null ? 'Next: ${_friendly(context, job.nextRunAt!)}' : 'Off'}'),
                isThreeLine: true,
                onTap: () => _showRuns(context, job),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Switch(
                      value: job.enabled,
                      onChanged: (v) => ctx.scheduler.setEnabled(job, v),
                    ),
                    PopupMenuButton<String>(
                      onSelected: (action) async {
                        if (action == 'run') await ctx.scheduler.runJob(job, ctx);
                        if (action == 'delete') await ctx.scheduler.deleteJob(job.id);
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'run', child: Text('Run now')),
                        PopupMenuItem(value: 'delete', child: Text('Delete')),
                      ],
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _showRuns(BuildContext context, Job job) async {
    final db = ctx.db;
    final runs = await (db.select(db.jobRuns)
          ..where((t) => t.jobId.equals(job.id))
          ..orderBy([(t) => OrderingTerm.desc(t.id)])
          ..limit(10))
        .get();
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          Text(job.title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(job.payload, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 12),
          if (runs.isEmpty) const Text('No runs yet.'),
          for (final r in runs)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(r.status == 'ok'
                  ? Icons.check_circle_outline
                  : r.status == 'error'
                      ? Icons.error_outline
                      : Icons.hourglass_empty),
              title: Text(_fmt(r.startedAt)),
              subtitle: Text(r.output ?? '', maxLines: 4, overflow: TextOverflow.ellipsis),
            ),
        ],
      ),
    );
  }

  /// "today 18:30", "tomorrow 08:00" or "Fri, Dec 25 08:00".
  static String _friendly(BuildContext context, DateTime t) {
    final days = DateUtils.dateOnly(t).difference(DateUtils.dateOnly(DateTime.now())).inHours / 24;
    final day = switch (days.round()) {
      0 => 'today',
      1 => 'tomorrow',
      _ => MaterialLocalizations.of(context).formatMediumDate(t),
    };
    return '$day ${_pad(t.hour)}:${_pad(t.minute)}';
  }

  static String _fmt(DateTime t) =>
      '${t.year}-${_pad(t.month)}-${_pad(t.day)} ${_pad(t.hour)}:${_pad(t.minute)}';
  static String _pad(int n) => n.toString().padLeft(2, '0');
}
