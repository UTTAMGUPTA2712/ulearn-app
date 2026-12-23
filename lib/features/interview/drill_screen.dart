import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_context.dart';
import '../../core/interview/drill_service.dart';
import '../../core/suggestions.dart';
import '../common/code_text.dart';
import '../common/dictation_field.dart';
import '../common/pick_field.dart';
import '../common/theme.dart';
import '../common/tide.dart';

/// A short round: pick a topic, answer questions on one snippet, see the score.
class DrillScreen extends StatefulWidget {
  const DrillScreen({super.key, required this.ctx, this.drill});

  final AppContext ctx;

  /// Starts with this drill instead of asking for a topic.
  final Drill? drill;

  @override
  State<DrillScreen> createState() => _DrillScreenState();
}

class _DrillScreenState extends State<DrillScreen> {
  final _topic = TextEditingController(text: drillTopics.first);
  final _clock = Stopwatch();
  Timer? _tick;
  Drill? _drill;
  DrillResult? _result;
  List<TextEditingController> _answers = [];
  int _at = 0;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.drill != null) _begin(widget.drill!);
  }

  @override
  void dispose() {
    _tick?.cancel();
    _topic.dispose();
    for (final a in _answers) {
      a.dispose();
    }
    super.dispose();
  }

  void _begin(Drill drill) {
    _drill = drill;
    _answers = [for (final _ in drill.questions) TextEditingController()];
    _clock.start();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  Future<void> _run(Future<void> Function() work) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await work();
    } catch (e) {
      _error = '$e';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _start() => _run(() async {
        final topic = _topic.text.trim();
        if (topic.isEmpty) return;
        final drill = await widget.ctx.drills.create(topic);
        if (mounted) _begin(drill);
      });

  /// Answers are kept if this fails, so it can be tried again.
  Future<void> _finish() => _run(() async {
        _result = await widget.ctx.drills.grade(_drill!, [for (final a in _answers) a.text]);
        _clock.stop();
        _tick?.cancel();
      });

  @override
  Widget build(BuildContext context) {
    final left = const Duration(minutes: DrillService.minutes) - _clock.elapsed;
    final s = left.inSeconds.abs();
    final drill = _drill;
    return ImmersiveScaffold(
      world: drill == null ? Palette.worlds.first : Palette.world(drill.topic),
      level: _result != null ? 1 : drill == null ? 0 : _at / drill.questions.length,
      title: 'Code drill',
      actions: [
          if (_drill != null && _result == null)
            Padding(
              padding: const EdgeInsets.only(right: 20),
              child: Text(
                '${left.isNegative ? '+' : ''}${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}',
                style: TextStyle(fontSize: 17, color: left.isNegative ? Palette.errorText : Colors.white),
              ),
            ),
      ],
      builder: (context) => SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: [
            if (_result != null)
              ..._report(context, _result!)
            else if (_drill != null)
              ..._question(context, _drill!)
            else
              ..._setup(),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            if (_busy)
              const Padding(
                padding: EdgeInsets.only(top: 24),
                child: Center(child: CircularProgressIndicator()),
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _setup() => [
        const Text('One snippet, 4 or 5 questions, about ${DrillService.minutes} minutes. '
            'You get the score and correct answers at the end, and weak answers become cards.'),
        const SizedBox(height: 16),
        PickField(controller: _topic, options: const [...drillTopics, ...codeTopics], label: 'Topic'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final t in drillTopics)
              ActionChip(label: Text(t), onPressed: () => setState(() => _topic.text = t)),
          ],
        ),
        const SizedBox(height: 16),
        FilledButton(onPressed: _busy ? null : _start, child: const Text('Start')),
      ];

  // One question at a time: later ones can give away earlier answers.
  List<Widget> _question(BuildContext context, Drill drill) {
    final last = _at == drill.questions.length - 1;
    return [
      CodeBlock(drill.code),
      const SizedBox(height: 16),
      Text('Question ${_at + 1} of ${drill.questions.length}', style: Theme.of(context).textTheme.labelLarge),
      const SizedBox(height: 4),
      FencedText(drill.questions[_at], style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 12),
      DictationField(key: ValueKey(_at), controller: _answers[_at], label: 'Your answer', enabled: !_busy),
      const SizedBox(height: 16),
      FilledButton(
        onPressed: _busy ? null : (last ? _finish : () => setState(() => _at++)),
        child: Text(last ? 'Finish and score' : 'Next question'),
      ),
      if (_at > 0)
        TextButton(onPressed: _busy ? null : () => setState(() => _at--), child: const Text('Previous question')),
    ];
  }

  List<Widget> _report(BuildContext context, DrillResult result) {
    final text = Theme.of(context).textTheme;
    return [
      Text('${result.score} / 10', style: text.displayMedium),
      Text('Scored by AI, not checked by running the code. '
          '${result.cardsAdded == 0 ? 'No cards added.' : 'Weak answers saved as cards: ${result.cardsAdded}.'}'),
      const SizedBox(height: 16),
      CodeBlock(_drill!.code),
      for (final a in result.answers) ...[
        const Divider(height: 32),
        FencedText(a.question, style: text.titleMedium),
        const SizedBox(height: 8),
        Text('You: ${a.given.isEmpty ? '(no answer)' : a.given}'),
        const SizedBox(height: 8),
        Text('${a.score} / 10', style: text.labelLarge),
        Text(a.feedback),
        const SizedBox(height: 8),
        Text('Correct answer', style: text.labelLarge),
        FencedText(a.correct),
      ],
      const SizedBox(height: 24),
      FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
    ];
  }
}
