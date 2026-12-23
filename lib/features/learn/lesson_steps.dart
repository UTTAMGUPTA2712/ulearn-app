import 'package:flutter/material.dart';

import '../../core/learning/lesson_content.dart';
import '../common/code_text.dart';
import '../common/tide.dart';

/// Shows a lesson one step at a time. A step with a question waits for a guess.
class LessonSteps extends StatefulWidget {
  const LessonSteps({super.key, required this.content, required this.footer, this.showAll = false, this.onProgress});

  final LessonContent content;

  /// Shown after the last step.
  final List<Widget> footer;

  /// Told how many steps are open.
  final ValueChanged<int>? onProgress;

  /// For a lesson that is already done: nothing is hidden.
  final bool showAll;

  @override
  State<LessonSteps> createState() => _LessonStepsState();
}

class _LessonStepsState extends State<LessonSteps> {
  int _shown = 1;
  final _picked = <int, int>{};

  bool _open(int i) => widget.showAll || _picked.containsKey(i);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final steps = widget.content.steps;
    final shown = widget.showAll ? steps.length : _shown;
    final last = shown - 1;
    final waiting = steps[last].guess != null && !_open(last);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < shown; i++) ...[
          FencedText(steps[i].text, style: theme.textTheme.bodyLarge),
          const SizedBox(height: 16),
          if (steps[i].guess case final g?) ..._guess(theme, i, g),
        ],
        if (!waiting && shown < steps.length)
          FilledButton(onPressed: () {
              setState(() => _shown++);
              widget.onProgress?.call(_shown);
            }, child: const Text('Continue')),
        if (!waiting && shown == steps.length) ...widget.footer,
      ],
    );
  }

  List<Widget> _guess(ThemeData theme, int i, Guess g) {
    final open = _open(i);
    final picked = _picked[i];
    return [
      Text(g.question, style: theme.textTheme.titleLarge),
      const SizedBox(height: 12),
      for (final (n, option) in g.options.indexed)
        AnswerOption(
          text: option,
          onPick: () => setState(() => _picked[i] = n),
          right: open ? n == g.answerIndex : null,
          picked: n == picked,
        ),
      if (open) ...[
        if (picked != null)
          Text(picked == g.answerIndex ? 'You got it.' : 'Good guess, but no.', style: theme.textTheme.titleSmall),
        Reveal(child: FencedText(g.reveal, style: theme.textTheme.bodyLarge)),
        const SizedBox(height: 16),
      ],
    ];
  }
}
