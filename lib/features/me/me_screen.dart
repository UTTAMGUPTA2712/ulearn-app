import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../core/app_context.dart';
import '../../core/db/database.dart';
import '../../core/learning/deck.dart';
import '../../core/learning/knocks.dart';
import '../common/theme.dart';
import '../common/tide.dart';
import '../memory/memory_screen.dart';
import '../schedules/schedules_screen.dart';
import '../settings/settings_screen.dart';
import '../today/knock_times.dart';

/// Progress, and everything that is set once and rarely changed.
class MeScreen extends StatefulWidget {
  const MeScreen({super.key, required this.ctx, required this.onReset});

  final AppContext ctx;
  final VoidCallback onReset;

  @override
  State<MeScreen> createState() => _MeScreenState();
}

class _MeScreenState extends State<MeScreen> {
  static const _curveDays = 14;
  static final _sea = Palette.worlds.first;

  late final _cards = widget.ctx.learning.watchProgress();
  late final _knocks = Knocks(widget.ctx.db, widget.ctx.scheduler);
  late final _knockJobs = _knocks.watch();

  Future<void> _importDeck() async {
    final messenger = ScaffoldMessenger.of(context);
    String message;
    try {
      final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['json']);
      if (file == null) return;
      final r = await widget.ctx.learning.importDeck(utf8.decode(await file.readAsBytes()));
      message = '${file.name}: ${r.added} questions added, ${r.updated} updated';
    } on DeckException catch (e) {
      message = 'Nothing imported. $e';
    } on FormatException {
      message = 'Nothing imported. This is not a text file.';
    } catch (e) {
      message = 'Nothing imported. $e';
    }
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _row(IconData icon, String title, String subtitle, VoidCallback onTap) => ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
        leading: Icon(icon),
        title: Text(title),
        subtitle: Text(subtitle),
        onTap: onTap,
      );

  void _open(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Me')),
        body: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            StreamBuilder<({List<StudyCard> cards, int newLeft})>(
              stream: _cards,
              builder: (_, snap) => _progress(snap.data?.cards ?? const []),
            ),
            StreamBuilder<List<Job>>(
              stream: _knockJobs,
              builder: (context, snap) {
                final jobs = snap.data ?? const <Job>[];
                final next = Knocks.next(jobs);
                return _row(Icons.notifications_active_outlined, 'Knock times',
                    next == null ? 'Off' : 'Next: ${friendlyTime(context, next)}',
                    () => showKnockSheet(context, _knocks, jobs));
              },
            ),
            _row(Icons.schedule, 'Reminders and schedules', 'Drink water, daily briefing and more',
                () => _open(SchedulesScreen(ctx: widget.ctx))),
            _row(Icons.psychology_outlined, 'What I know about you', 'See it, add to it or delete it',
                () => _open(MemoryScreen(ctx: widget.ctx))),
            _row(Icons.upload_file, 'Import questions', 'From a LearnKnock deck file', _importDeck),
            _row(Icons.settings_outlined, 'Settings', 'AI, Google account, backup and lock',
                () => _open(SettingsScreen(ctx: widget.ctx, onReset: widget.onReset))),
          ],
        ),
      );

  /// The user's own forgetting curve.
  Widget _progress(List<StudyCard> cards) {
    final now = DateTime.now();
    final curve = [
      for (var d = 0; d <= _curveDays; d++) ?widget.ctx.learning.remembered(cards, now, days: d),
    ];
    if (curve.isEmpty) {
      return const Padding(
        padding: EdgeInsets.fromLTRB(20, 8, 20, 16),
        child: Text('Answer a few questions and you\'ll see here how much you remember.'),
      );
    }
    String percent(double v) => '${(v * 100).round()}%';
    final text = worldTheme(_sea).textTheme;
    final big = text.titleLarge?.copyWith(color: Colors.white);
    return Container(
      color: _sea,
      margin: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 20),
          SizedBox(height: 104, child: MemoryCurve(values: curve)),
          Container(
            color: MemoryCurve.water,
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('What you remember if you stop now', style: text.bodyMedium?.copyWith(color: Colors.white)),
                const SizedBox(height: 2),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 16,
                  children: [
                    Text('${percent(curve.first)} today', style: big),
                    Text('${percent(curve.last)} in 2 weeks', style: big),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
