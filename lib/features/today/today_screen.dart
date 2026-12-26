import 'package:flutter/material.dart';

import '../../core/app_context.dart';
import '../../core/db/database.dart';
import '../../core/learning/knocks.dart';
import '../../core/learning/learning_service.dart';
import '../../core/notifications/notifier.dart';
import '../common/brand.dart';
import '../common/theme.dart';
import '../interview/drill_screen.dart';
import '../interview/interview_screens.dart';
import '../learn/course_screen.dart';
import '../learn/quiz_screen.dart';
import '../learn/review_screen.dart';
import '../schedules/schedules_screen.dart';
import 'knock_times.dart';
import 'start_form.dart';

/// The first screen: what is ready now, when the next question comes, and what
/// the user is learning. With nothing to learn yet, it asks what to start with.
class TodayScreen extends StatefulWidget {
  const TodayScreen({super.key, required this.ctx});

  final AppContext ctx;

  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> {
  late final _cards = widget.ctx.learning.watchProgress();
  late final Stream<List<Lesson>> _lessons = widget.ctx.lessons.watchAll();
  late final _knocks = Knocks(widget.ctx.db, widget.ctx.scheduler);
  late final _knockJobs = _knocks.watch();
  late Future<int> _streak = _learning.streakDays();
  late final AppLifecycleListener _lifecycle;

  /// Knocks can't arrive while Android blocks this app's notifications.
  bool _blocked = false;

  LearningService get _learning => widget.ctx.learning;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refresh);
    _checkBlocked();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _refresh() {
    setState(() => _streak = _learning.streakDays());
    _checkBlocked();
  }

  Future<void> _checkBlocked() async {
    final blocked = !await Notifier.allowed();
    if (mounted) setState(() => _blocked = blocked);
  }

  Future<void> _allow() async {
    final messenger = ScaffoldMessenger.of(context);
    await Notifier.requestPermissions();
    await _checkBlocked();
    // Android stops asking after two refusals.
    if (_blocked) {
      messenger.showSnackBar(const SnackBar(
          content: Text('Open Android Settings → Apps → ${Brand.name} → Notifications, and turn them on')));
    }
  }

  Future<void> _open(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
    if (mounted) _refresh();
  }

  Future<void> _openReview({String? topic}) => _open(ReviewScreen(learning: _learning, topic: topic));

  void _openQuiz(String topic) => _open(QuizScreen(learning: _learning, topic: topic));

  void _openCourse(String topic) => _open(CourseScreen(ctx: widget.ctx, topic: topic));

  Future<void> _learnNew({String? topic}) async {
    final hasTimes = (await _knockJobs.first).isNotEmpty;
    if (mounted) await _open(StartScreen(ctx: widget.ctx, askTimes: !hasTimes, topic: topic));
  }

  Future<void> _deleteTopic(String topic) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Delete “$topic”?'),
        content: const Text('Its questions, lessons and progress will be removed.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    await _learning.deleteTopic(topic);
    await widget.ctx.lessons.deleteTopic(topic);
  }

  static final _sea = Palette.worlds.first;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          backgroundColor: _sea,
          foregroundColor: Colors.white,
          titleTextStyle: worldTheme(_sea).appBarTheme.titleTextStyle,
          systemOverlayStyle: worldTheme(_sea).appBarTheme.systemOverlayStyle,
          title: const BrandTitle(),
          actions: [
            FutureBuilder<int>(
              future: _streak,
              builder: (_, snap) => Padding(
                padding: const EdgeInsets.only(left: 8, right: 20),
                child: Tooltip(
                  message: '${snap.data ?? 0} day streak',
                  child: Row(
                    children: [
                      const Icon(Icons.local_fire_department, size: 22, color: Palette.accent),
                      const SizedBox(width: 4),
                      Text('${snap.data ?? 0}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        body: StreamBuilder<List<Job>>(
          stream: _knockJobs,
          builder: (context, knocks) => StreamBuilder<({List<StudyCard> cards, int newLeft})>(
            stream: _cards,
            builder: (context, snap) {
              final data = snap.data, jobs = knocks.data;
              if (data == null || jobs == null) return const SizedBox();
              return data.cards.isEmpty ? _first(context, jobs) : _today(context, data.cards, data.newLeft, jobs);
            },
          ),
        ),
      );

  /// Nothing to learn yet.
  Widget _first(BuildContext context, List<Job> jobs) => ListView(
        // The two lists have their own scroll positions.
        key: const ValueKey('first'),
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
        children: [
          if (_blocked) _blockedTile(Theme.of(context)),
          StartForm(ctx: widget.ctx, askTimes: jobs.isEmpty),
          const SizedBox(height: 24),
          _courses(),
          ..._practice(),
        ],
      );

  Widget _today(BuildContext context, List<StudyCard> cards, int newLeft, List<Job> jobs) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    final topics = LearningService.summarise(cards, now, newLeft: newLeft);
    final ready = LearningService.countDue(cards, now, newLeft: newLeft);
    return ListView(
      key: const ValueKey('today'),
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        _hero(ready),
        _primaryActions(),
        if (_blocked) _blockedTile(theme),
        _nextKnock(context, jobs),
        const Divider(),
        _heading(theme, 'You are learning'),
        for (final t in topics)
          _topicTile(theme, t, _learning.remembered(cards.where((c) => c.topic == t.topic), now)),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: OutlinedButton.icon(
            onPressed: _learnNew,
            icon: const Icon(Icons.add),
            label: const Text('Learn something new'),
          ),
        ),
        _courses(),
        ..._practice(),
      ],
    );
  }

  Widget _blockedTile(ThemeData theme) => ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
        leading: Icon(Icons.notifications_off_outlined, color: theme.colorScheme.error),
        title: const Text('I can\'t knock yet'),
        subtitle: const Text('Notifications are off. Tap to turn them on.'),
        onTap: _allow,
      );

  /// Making cards and schedules are what the app is for, so they are never buried.
  Widget _primaryActions() => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _learnNew,
                icon: const Icon(Icons.auto_awesome),
                label: const Text('Make cards'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: () => _open(SchedulesScreen(ctx: widget.ctx)),
                icon: const Icon(Icons.alarm),
                label: const Text('Schedules'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
              ),
            ),
          ],
        ),
      );

  Widget _heading(ThemeData theme, String text) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
        child: Text(text, style: theme.textTheme.titleLarge),
      );

  /// What is ready to answer now.
  Widget _hero(int ready) => Theme(
        data: worldTheme(_sea),
        child: Builder(builder: (context) {
          final text = Theme.of(context).textTheme;
          final minutes = (ready / 2).ceil();
          return Container(
            color: _sea,
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(ready == 0 ? 'All done for now' : 'Ready for today?',
                    style: text.displaySmall?.copyWith(color: Colors.white)),
                const SizedBox(height: 8),
                Text(
                  ready == 0
                      ? 'Well done. New questions will come when it\'s time.'
                      : '${ready == 1 ? '1 question' : '$ready questions'}, '
                          'about ${minutes == 1 ? '1 minute' : '$minutes minutes'}',
                  style: text.bodyLarge?.copyWith(color: Colors.white),
                ),
                if (ready > 0) ...[
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: _openReview,
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                    child: const Text('Start'),
                  ),
                ],
              ],
            ),
          );
        }),
      );

  Widget _nextKnock(BuildContext context, List<Job> jobs) {
    final next = Knocks.next(jobs);
    return ListTile(
      contentPadding: const EdgeInsets.fromLTRB(20, 4, 12, 4),
      leading: Icon(next == null ? Icons.notifications_paused_outlined : Icons.notifications_active_outlined),
      title: Text(next == null ? 'Knocks are off' : 'Next knock'),
      subtitle: Text(next == null ? 'Turn them on to get questions' : friendlyTime(context, next)),
      trailing: TextButton(
        onPressed: () => showKnockSheet(context, _knocks, jobs),
        child: Text(next == null ? 'Turn on' : 'Change'),
      ),
    );
  }

  List<Widget> _practice() => [
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
          leading: const Icon(Icons.record_voice_over_outlined),
          title: const Text('Practice interview'),
          subtitle: const Text('Talk or type, then get a score'),
          onTap: () => _open(InterviewsScreen(ctx: widget.ctx)),
        ),
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
          leading: const Icon(Icons.code),
          title: const Text('Code practice'),
          subtitle: const Text('For JavaScript and TypeScript'),
          onTap: () => _open(DrillScreen(ctx: widget.ctx)),
        ),
      ];

  /// Filled up to how much of the topic is still remembered.
  Widget _topicTile(ThemeData theme, TopicSummary t, double? remembered) {
    final world = Palette.world(t.topic);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Material(
        color: Color.lerp(world, Colors.black, 0.28),
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _openReview(topic: t.topic),
          child: Stack(
            children: [
              Positioned.fill(
                child: FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: remembered ?? 0,
                  child: ColoredBox(color: world),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 4, 14),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(t.topic, style: theme.textTheme.titleLarge?.copyWith(color: Colors.white)),
                          const SizedBox(height: 2),
                          Text(
                            [
                              t.due == 0 ? '${t.total} questions' : '${t.due} of ${t.total} ready',
                              if (remembered != null) '${(remembered * 100).round()}% remembered',
                            ].join(', '),
                            style: theme.textTheme.bodyMedium?.copyWith(color: Colors.white),
                          ),
                        ],
                      ),
                    ),
                    PopupMenuButton<String>(
                      iconColor: Colors.white,
                      onSelected: (action) {
                        switch (action) {
                          case 'review':
                            _openReview(topic: t.topic);
                          case 'course':
                            _openCourse(t.topic);
                          case 'quiz':
                            _openQuiz(t.topic);
                          case 'more':
                            _learnNew(topic: t.topic);
                          case 'delete':
                            _deleteTopic(t.topic);
                        }
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'review', child: Text('Practise now')),
                        PopupMenuItem(value: 'course', child: Text('Lessons')),
                        PopupMenuItem(value: 'quiz', child: Text('Quiz me')),
                        PopupMenuItem(value: 'more', child: Text('Add more questions')),
                        PopupMenuItem(value: 'delete', child: Text('Delete topic')),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Courses in progress, with the next lesson.
  Widget _courses() => StreamBuilder<List<Lesson>>(
        stream: _lessons,
        builder: (context, snap) {
          final byTopic = <String, List<Lesson>>{};
          for (final l in snap.data ?? const <Lesson>[]) {
            byTopic.putIfAbsent(l.topic, () => []).add(l);
          }
          return Column(
            children: [
              for (final MapEntry(key: topic, value: lessons) in byTopic.entries)
                ListTile(
                  contentPadding: const EdgeInsets.fromLTRB(20, 4, 8, 4),
                  leading: SizedBox.square(
                    dimension: 28,
                    child: CircularProgressIndicator(
                      value: lessons.where((l) => l.completedAt != null).length / lessons.length,
                      strokeWidth: 5,
                      backgroundColor: Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                  title: Text('Lessons: $topic'),
                  subtitle: Text(switch (lessons.where((l) => l.completedAt == null).firstOrNull) {
                    final next? => 'Lesson ${next.position} of ${lessons.length}: ${next.title}',
                    null => 'Finished',
                  }),
                  onTap: () => _openCourse(topic),
                  trailing: IconButton(
                    tooltip: 'Delete topic',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _deleteTopic(topic),
                  ),
                ),
            ],
          );
        },
      );
}
