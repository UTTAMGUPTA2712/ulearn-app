import 'package:flutter/material.dart';

import '../../core/learning/learning_service.dart';

/// AI-written multiple-choice quiz. Missed questions become flashcards and the
/// score is saved to memory so the coach knows your progress.
class QuizScreen extends StatefulWidget {
  const QuizScreen({super.key, required this.learning, required this.topic});

  final LearningService learning;
  final String topic;

  @override
  State<QuizScreen> createState() => _QuizScreenState();
}

class _QuizScreenState extends State<QuizScreen> {
  late Future<List<QuizQuestion>> _quiz;
  int _index = 0;
  int? _picked;
  int _score = 0;
  final _missed = <QuizQuestion>[];
  bool _saved = false;

  @override
  void initState() {
    super.initState();
    _quiz = widget.learning.generateQuiz(widget.topic);
  }

  void _restart() => setState(() {
        _quiz = widget.learning.generateQuiz(widget.topic);
        _index = 0;
        _picked = null;
        _score = 0;
        _missed.clear();
        _saved = false;
      });

  void _pick(QuizQuestion q, int i) {
    if (_picked != null) return;
    setState(() {
      _picked = i;
      if (i == q.answerIndex) {
        _score++;
      } else {
        _missed.add(q);
      }
    });
  }

  Future<void> _finish(int total, {required bool addCards}) async {
    await widget.learning.recordQuiz(widget.topic, _score, total, _missed, addMissedAsCards: addCards);
    if (mounted) setState(() => _saved = true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Quiz · ${widget.topic}')),
      body: FutureBuilder<List<QuizQuestion>>(
        future: _quiz,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('${snap.error}', textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: _restart, child: const Text('Try again')),
                ]),
              ),
            );
          }
          final questions = snap.data ?? const [];
          if (questions.isEmpty) {
            return Center(child: FilledButton(onPressed: _restart, child: const Text('Generate quiz')));
          }
          if (_index >= questions.length) return _summary(context, questions.length);
          return _question(context, questions[_index], questions.length);
        },
      ),
    );
  }

  Widget _question(BuildContext context, QuizQuestion q, int total) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Question ${_index + 1} of $total', style: theme.textTheme.labelLarge),
        const SizedBox(height: 12),
        Text(q.question, style: theme.textTheme.titleLarge),
        const SizedBox(height: 20),
        for (var i = 0; i < q.options.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: OutlinedButton(
              onPressed: () => _pick(q, i),
              style: OutlinedButton.styleFrom(
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.all(16),
                backgroundColor: _picked == null
                    ? null
                    : i == q.answerIndex
                        ? scheme.primaryContainer
                        : i == _picked
                            ? scheme.errorContainer
                            : null,
              ),
              child: Text(q.options[i]),
            ),
          ),
        if (_picked != null) ...[
          const SizedBox(height: 8),
          Text(_picked == q.answerIndex ? 'Correct!' : 'Not quite.', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(q.explanation),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: () => setState(() {
              _index++;
              _picked = null;
            }),
            child: Text(_index + 1 < total ? 'Next' : 'See results'),
          ),
        ],
      ],
    );
  }

  Widget _summary(BuildContext context, int total) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('$_score / $total', style: theme.textTheme.displayMedium),
            const SizedBox(height: 8),
            Text(_missed.isEmpty ? 'Perfect score!' : '${_missed.length} to work on.'),
            const SizedBox(height: 24),
            if (!_saved) ...[
              if (_missed.isNotEmpty)
                FilledButton(
                  onPressed: () => _finish(total, addCards: true),
                  child: const Text('Save & turn misses into flashcards'),
                ),
              TextButton(
                onPressed: () => _finish(total, addCards: false),
                child: const Text('Save score only'),
              ),
            ] else
              const Text('Saved ✓'),
            const SizedBox(height: 16),
            OutlinedButton(onPressed: _restart, child: const Text('New quiz')),
          ],
        ),
      ),
    );
  }
}
