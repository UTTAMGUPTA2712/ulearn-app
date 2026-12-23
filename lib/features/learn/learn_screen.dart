import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../core/app_context.dart';
import '../../core/db/database.dart';
import '../../core/learning/deck.dart';
import '../../core/learning/learning_service.dart';
import '../../core/suggestions.dart';
import '../common/pick_field.dart';
import '../common/theme.dart';
import '../common/tide.dart';
import '../interview/drill_screen.dart';
import '../interview/interview_screens.dart';
import 'course_screen.dart';
import 'quiz_screen.dart';
import 'review_screen.dart';

class LearnScreen extends StatefulWidget {
  const LearnScreen({super.key, required this.ctx});

  final AppContext ctx;

  @override
  State<LearnScreen> createState() => _LearnScreenState();
}

class _LearnScreenState extends State<LearnScreen> {
  late final _cards = widget.ctx.learning.watchProgress();
  late final Stream<List<Lesson>> _lessons = widget.ctx.lessons.watchAll();
  late Future<int> _streak = _learning.streakDays();

  LearningService get _learning => widget.ctx.learning;

  void _refreshStreak() => setState(() => _streak = _learning.streakDays());

  Future<void> _openReview({String? topic}) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => ReviewScreen(learning: _learning, topic: topic),
    ));
    _refreshStreak();
  }

  void _openQuiz(String topic) => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => QuizScreen(learning: _learning, topic: topic),
      ));

  void _openCourse(String topic) => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => CourseScreen(ctx: widget.ctx, topic: topic),
      ));

  Future<void> _generate({String? topic}) async {
    final own = await _learning.topicNames();
    if (!mounted) return;
    final request = await showDialog<_NewTopic>(
      context: context,
      builder: (_) => _NewTopicDialog(initialTopic: topic, ownTopics: own),
    );
    if (request == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(SnackBar(
      content: Text('Writing ${request.count} cards on “${request.topic}”…'),
      duration: const Duration(seconds: 30),
    ));
    try {
      final n = await _learning.generateCards(request.topic,
          count: request.count, level: request.level);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Added $n cards to ${request.topic}')));
    } catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _importDeck() async {
    final messenger = ScaffoldMessenger.of(context);
    String message;
    try {
      final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['json']);
      if (file == null) return;
      final r = await _learning.importDeck(utf8.decode(await file.readAsBytes()));
      message = '${file.name}: ${r.added} cards added, ${r.updated} updated';
    } on DeckException catch (e) {
      message = 'Nothing imported. $e';
    } on FormatException {
      message = 'Nothing imported. This is not a text file.';
    } catch (e) {
      message = 'Nothing imported. $e';
    }
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _deleteTopic(String topic) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Delete “$topic”?'),
        content: const Text('Its course, cards and review history will be removed.'),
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
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: _sea,
        foregroundColor: Colors.white,
        titleTextStyle: worldTheme(_sea).appBarTheme.titleTextStyle,
        systemOverlayStyle: worldTheme(_sea).appBarTheme.systemOverlayStyle,
        title: const Text('Learn'),
        actions: [
          IconButton(
            tooltip: 'Import deck',
            icon: const Icon(Icons.upload_file),
            onPressed: _importDeck,
          ),
          FutureBuilder<int>(
            future: _streak,
            builder: (_, snap) => Padding(
              padding: const EdgeInsets.only(left: 8, right: 20),
              child: Tooltip(
                message: '${snap.data ?? 0} day streak',
                child: Row(
                  children: [
                    const Icon(Icons.local_fire_department, size: 22, color: Palette.marigold),
                    const SizedBox(width: 4),
                    Text('${snap.data ?? 0}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: () => _generate(),
        icon: const Icon(Icons.auto_awesome),
        label: const Text('New topic'),
      ),
      body: StreamBuilder<({List<StudyCard> cards, int newLeft})>(
        stream: _cards,
        builder: (context, snap) {
          final cards = snap.data?.cards ?? const <StudyCard>[];
          final newLeft = snap.data?.newLeft ?? 0;
          final now = DateTime.now();
          final topics = LearningService.summarise(cards, now, newLeft: newLeft);
          final dueTotal = LearningService.countDue(cards, now, newLeft: newLeft);
          return ListView(
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              if (snap.hasData)
                Theme(
                  data: worldTheme(_sea),
                  child: Builder(builder: (context) => _hero(Theme.of(context).textTheme, cards, dueTotal, now)),
                ),
              const SizedBox(height: 16),
              if (snap.hasData && topics.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                  child: Text(
                    'Tap “New topic” to get AI-written flashcards, or say “teach me …” in Chat and I\'ll explain '
                    'and make cards as we go.\n\nWant daily cards? Pick “Flashcards and facts” in Schedules.',
                  ),
                ),
              for (final t in topics)
                _topicTile(theme, t, _learning.remembered(cards.where((c) => c.topic == t.topic), now)),
              _courses(),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                leading: const Icon(Icons.record_voice_over_outlined),
                title: const Text('Mock interviews'),
                subtitle: const Text('Practise by voice and get a scored report'),
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => InterviewsScreen(ctx: widget.ctx),
                )),
              ),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                leading: const Icon(Icons.code),
                title: const Text('Code drills'),
                subtitle: const Text('One snippet, a few questions, about 10 minutes'),
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => DrillScreen(ctx: widget.ctx),
                )),
              ),
            ],
          );
        },
      ),
    );
  }

  static const _curveDays = 14;

  /// What is due, above the user's own forgetting curve.
  Widget _hero(TextTheme text, List<StudyCard> cards, int due, DateTime now) {
    final curve = [
      for (var d = 0; d <= _curveDays; d++) ?_learning.remembered(cards, now, days: d),
    ];
    String percent(double v) => '${(v * 100).round()}%';
    return ColoredBox(
      color: _sea,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  switch (due) {
                    0 => cards.isEmpty ? 'What do you want to learn?' : 'All caught up',
                    1 => '1 card due',
                    _ => '$due cards due',
                  },
                  style: text.displayMedium?.copyWith(color: Colors.white),
                ),
                if (due > 0) ...[
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () => _openReview(),
                    style: FilledButton.styleFrom(
                      backgroundColor: Palette.marigold,
                      foregroundColor: Palette.ink,
                      minimumSize: const Size(160, 52),
                    ),
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Review'),
                  ),
                ],
              ],
            ),
          ),
          if (curve.isNotEmpty) ...[
            SizedBox(height: 104, child: MemoryCurve(values: curve)),
            Container(
              width: double.infinity,
              color: MemoryCurve.water,
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('What you remember if you stop reviewing', style: text.bodyMedium?.copyWith(color: Colors.white)),
                  const SizedBox(height: 2),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 16,
                    children: [
                      Text('${percent(curve.first)} today', style: text.titleLarge?.copyWith(color: Colors.white)),
                      Text('${percent(curve.last)} in 2 weeks', style: text.titleLarge?.copyWith(color: Colors.white)),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Filled up to how much of the topic is still remembered.
  Widget _topicTile(ThemeData theme, TopicSummary t, double? remembered) {
    final world = Palette.world(t.topic);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Material(
        color: Color.lerp(world, Colors.black, 0.28),
        borderRadius: BorderRadius.circular(18),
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
                              t.due == 0 ? '${t.total} cards' : '${t.due} of ${t.total} cards due',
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
                            _generate(topic: t.topic);
                          case 'delete':
                            _deleteTopic(t.topic);
                        }
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'review', child: Text('Review')),
                        PopupMenuItem(value: 'course', child: Text('Course')),
                        PopupMenuItem(value: 'quiz', child: Text('Quiz me')),
                        PopupMenuItem(value: 'more', child: Text('Add more cards')),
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
                  title: Text('Course: $topic'),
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

class _NewTopic {
  const _NewTopic(this.topic, this.level, this.count);

  final String topic;
  final String level;
  final int count;
}

class _NewTopicDialog extends StatefulWidget {
  const _NewTopicDialog({this.initialTopic, required this.ownTopics});

  final String? initialTopic;
  final List<String> ownTopics;

  @override
  State<_NewTopicDialog> createState() => _NewTopicDialogState();
}

class _NewTopicDialogState extends State<_NewTopicDialog> {
  late final _topic = TextEditingController(text: widget.initialTopic);
  String _level = 'beginner';
  int _count = 10;

  @override
  void dispose() {
    _topic.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.initialTopic == null ? 'New topic' : 'More cards'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 8),
          PickField(controller: _topic, options: [...learningTopics, ...widget.ownTopics], label: 'Topic'),
          if (widget.initialTopic == null) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final t in popularTopics)
                  ActionChip(label: Text(t), onPressed: () => _topic.text = t),
              ],
            ),
          ],
          const SizedBox(height: 16),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'beginner', label: Text('Beginner')),
              ButtonSegment(value: 'intermediate', label: Text('Mid')),
              ButtonSegment(value: 'advanced', label: Text('Advanced')),
            ],
            selected: {_level},
            onSelectionChanged: (s) => setState(() => _level = s.first),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              const Text('Cards'),
              Expanded(
                child: Slider(
                  value: _count.toDouble(),
                  min: 5,
                  max: 30,
                  divisions: 5,
                  label: '$_count',
                  onChanged: (v) => setState(() => _count = v.round()),
                ),
              ),
              Text('$_count'),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            final topic = _topic.text.trim();
            if (topic.isEmpty) return;
            Navigator.pop(context, _NewTopic(topic, _level, _count));
          },
          child: const Text('Generate'),
        ),
      ],
    );
  }
}
