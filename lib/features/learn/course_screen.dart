import 'package:flutter/material.dart';

import '../../core/learning/lesson_content.dart';
import 'lesson_steps.dart';

import '../../core/app_context.dart';
import '../../core/db/database.dart';
import '../../core/voice/speech.dart';
import '../common/theme.dart';
import '../common/tide.dart';

/// The syllabus of one topic.
class CourseScreen extends StatefulWidget {
  const CourseScreen({super.key, required this.ctx, required this.topic});

  final AppContext ctx;
  final String topic;

  @override
  State<CourseScreen> createState() => _CourseScreenState();
}

class _CourseScreenState extends State<CourseScreen> {
  late final Stream<List<Lesson>> _lessons = widget.ctx.lessons.watch(widget.topic);
  String _level = 'beginner';
  bool _busy = false;

  Future<void> _create() async {
    setState(() => _busy = true);
    try {
      await widget.ctx.lessons.createSyllabus(widget.topic, level: _level);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _recreate() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Write a new course?'),
        content: const Text('The current lessons and your progress in them are replaced. Flashcards are kept.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Replace')),
        ],
      ),
    );
    if (ok == true && mounted) await _create();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Lesson>>(
      stream: _lessons,
      builder: (context, snap) {
        final lessons = snap.data ?? const <Lesson>[];
        final done = lessons.where((l) => l.completedAt != null).length;
        final next = lessons.where((l) => l.completedAt == null).firstOrNull;
        return ImmersiveScaffold(
            world: Palette.world(widget.topic),
            level: lessons.isEmpty ? 0 : done / lessons.length,
            title: widget.topic,
            actions: [
              if (lessons.isNotEmpty)
                IconButton(tooltip: 'New course', icon: const Icon(Icons.refresh), onPressed: _busy ? null : _recreate),
            ],
          builder: (context) => _busy
              ? const Center(child: CircularProgressIndicator())
              : lessons.isEmpty
              ? _empty(snap.hasData)
              : ListView(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('$done of ${lessons.length} lessons done', style: Theme.of(context).textTheme.headlineSmall),
                        ],
                      ),
                    ),
                    for (final l in lessons)
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
                        leading: CircleAvatar(
                          child: l.completedAt != null ? const Icon(Icons.check) : Text('${l.position}'),
                        ),
                        title: Text(l.title),
                        subtitle: Text(l.summary),
                        selected: l.id == next?.id,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => LessonScreen(ctx: widget.ctx, lesson: l),
                          ),
                        ),
                      ),
                  ],
                ),
        );
      },
    );
  }

  Widget _empty(bool loaded) {
    if (!loaded) return const SizedBox.shrink();
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('No course yet. Pick a level and I\'ll plan the lessons.', textAlign: TextAlign.center),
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
            FilledButton(onPressed: _create, child: const Text('Create course')),
          ],
        ),
      ),
    );
  }
}

class LessonScreen extends StatefulWidget {
  const LessonScreen({super.key, required this.ctx, required this.lesson});

  final AppContext ctx;
  final Lesson lesson;

  @override
  State<LessonScreen> createState() => _LessonScreenState();
}

class _LessonScreenState extends State<LessonScreen> {
  late Future<String> _content = widget.ctx.lessons.content(widget.lesson);
  bool _saving = false;
  int _step = 1;
  bool _speaking = false;

  @override
  void dispose() {
    if (_speaking) Speech.instance.stopSpeaking();
    super.dispose();
  }

  Future<void> _toggleSpeech(String text) async {
    if (_speaking) {
      setState(() => _speaking = false);
      await Speech.instance.stopSpeaking();
      return;
    }
    setState(() => _speaking = true);
    await Speech.instance.speak(text);
    if (mounted) setState(() => _speaking = false);
  }

  Future<void> _finish({required bool makeCards}) async {
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final n = await widget.ctx.lessons.complete(widget.lesson, makeCards: makeCards);
      if (n > 0) messenger.showSnackBar(SnackBar(content: Text('Added $n flashcards')));
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String>(
      future: _content,
      builder: (context, snap) {
        final text = snap.connectionState == ConnectionState.done ? snap.data : null;
        final content = text == null ? null : LessonContent.parse(text);
        final done = widget.lesson.completedAt != null;
        return ImmersiveScaffold(
            world: Palette.world(widget.lesson.topic),
            level: content == null ? 0 : done ? 1 : (_step - 1) / content.steps.length,
            title: 'Lesson ${widget.lesson.position}',
            actions: [
              if (text != null)
                IconButton(
                  tooltip: _speaking ? 'Stop' : 'Read aloud',
                  icon: Icon(_speaking ? Icons.stop : Icons.volume_up_outlined),
                  onPressed: () => _toggleSpeech(content!.plainText),
                ),
            ],
          builder: (context) => snap.connectionState != ConnectionState.done
              ? const Center(child: CircularProgressIndicator())
              : text == null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${snap.error}', textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: () => setState(() => _content = widget.ctx.lessons.content(widget.lesson)),
                          child: const Text('Try again'),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                  children: [
                    Text(widget.lesson.title, style: Theme.of(context).textTheme.headlineMedium),
                    const SizedBox(height: 16),
                    LessonSteps(
                      content: content!,
                      showAll: done,
                      onProgress: (step) => setState(() => _step = step),
                      footer: [
                        if (_saving)
                          const Center(child: CircularProgressIndicator())
                        else if (widget.lesson.completedAt == null) ...[
                          FilledButton(
                            onPressed: () => _finish(makeCards: true),
                            child: const Text('Done, make flashcards'),
                          ),
                          TextButton(
                            onPressed: () => _finish(makeCards: false),
                            child: const Text('Just mark as done'),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
        );
      },
    );
  }
}
