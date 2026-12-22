import 'package:flutter/material.dart';

import '../../core/app_context.dart';
import '../../core/db/database.dart';
import '../../core/learning/learning_service.dart';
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
  late final Stream<List<StudyCard>> _cards = widget.ctx.learning.watchAll();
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
    final request = await showDialog<_NewTopic>(
      context: context,
      builder: (_) => _NewTopicDialog(initialTopic: topic),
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Learn'),
        actions: [
          FutureBuilder<int>(
            future: _streak,
            builder: (_, snap) => Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Chip(
                avatar: const Icon(Icons.local_fire_department, size: 18),
                label: Text('${snap.data ?? 0} day streak'),
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _generate(),
        icon: const Icon(Icons.auto_awesome),
        label: const Text('New topic'),
      ),
      body: StreamBuilder<List<StudyCard>>(
        stream: _cards,
        builder: (context, snap) {
          final topics = LearningService.summarise(snap.data ?? const [], DateTime.now());
          final dueTotal = topics.fold<int>(0, (sum, t) => sum + t.due);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('$dueTotal', style: theme.textTheme.displaySmall),
                            Text(dueTotal == 1 ? 'card due now' : 'cards due now'),
                          ],
                        ),
                      ),
                      FilledButton.icon(
                        onPressed: dueTotal == 0 ? null : () => _openReview(),
                        icon: const Icon(Icons.play_arrow),
                        label: const Text('Review'),
                      ),
                    ],
                  ),
                ),
              ),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.record_voice_over_outlined),
                  title: const Text('Mock interviews'),
                  subtitle: const Text('Practise by voice and get a scored report'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => InterviewsScreen(ctx: widget.ctx),
                  )),
                ),
              ),
              _courses(),
              const SizedBox(height: 16),
              if (topics.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'No topics yet.\n\nTap “New topic” to get AI-written flashcards, '
                    'or say “teach me …” in Chat and I\'ll explain and make cards as we go.\n\n'
                    'Want daily cards? Ask in Chat: “send me a flashcard every 2 hours from 9 to 21”.',
                    textAlign: TextAlign.center,
                  ),
                ),
              for (final t in topics)
                Card(
                  child: ListTile(
                    title: Text(t.topic),
                    subtitle: Text('${t.total} cards · ${t.due} due'),
                    onTap: () => _openReview(topic: t.topic),
                    trailing: PopupMenuButton<String>(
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
                  ),
                ),
            ],
          );
        },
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
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.menu_book_outlined),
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
  const _NewTopicDialog({this.initialTopic});

  final String? initialTopic;

  @override
  State<_NewTopicDialog> createState() => _NewTopicDialogState();
}

class _NewTopicDialogState extends State<_NewTopicDialog> {
  late final _topic = TextEditingController(text: widget.initialTopic);
  String _level = 'beginner';
  int _count = 10;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.initialTopic == null ? 'New topic' : 'More cards'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _topic,
            autofocus: widget.initialTopic == null,
            decoration: const InputDecoration(labelText: 'Topic', hintText: 'e.g. System design basics'),
          ),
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
