import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../../core/app_context.dart';
import '../../core/learning/deck.dart';
import '../../core/learning/knocks.dart';
import '../../core/suggestions.dart';
import '../common/pick_field.dart';
import 'knock_times.dart';

/// What to learn and, the first time, when to knock. AI does the rest.
class StartForm extends StatefulWidget {
  const StartForm({super.key, required this.ctx, required this.askTimes, this.topic, this.onDone});

  final AppContext ctx;

  /// Also ask when questions should arrive.
  final bool askTimes;

  /// Add questions to this topic instead of asking for one.
  final String? topic;
  final VoidCallback? onDone;

  @override
  State<StartForm> createState() => _StartFormState();
}

class _StartFormState extends State<StartForm> {
  static const _levels = {'beginner': 'New to me', 'intermediate': 'I know some', 'advanced': 'I know a lot'};
  static const _count = 10;

  late final _topic = TextEditingController(text: widget.topic);
  String _level = 'beginner';
  KnockPlan _plan = const KnockPlan();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _topic.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final topic = _topic.text.trim();
    if (topic.isEmpty) return setState(() => _error = 'Pick a topic, or type your own');
    if (widget.askTimes && _plan.problem != null) return setState(() => _error = _plan.problem);
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    // On Today this form disappears once the first question is saved, so nothing
    // after that may depend on it still being on screen.
    try {
      final n = await widget.ctx.learning.generateCards(topic, count: _count, level: _level);
      if (n == 0) throw StateError('No questions came back');
      if (widget.askTimes) await Knocks(widget.ctx.db, widget.ctx.scheduler).save(_plan);
      if (mounted) widget.onDone?.call();
    } catch (e) {
      debugPrint('start failed: $e');
      if (mounted) setState(() => _error = '$e\n\nYou can try again, or use ready-made questions below.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// No API key: ready-made questions are the way in.
  Widget _withoutAi(TextTheme text) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Pick your first questions', style: text.headlineMedium),
          const SizedBox(height: 8),
          const Text('Ready-made and checked, no internet needed. Add a Gemini key in Me → Settings to make cards on any topic.'),
          if (widget.askTimes) ...[
            const SizedBox(height: 28),
            Text('When should I knock?', style: text.headlineMedium),
            const SizedBox(height: 12),
            KnockTimes(plan: _plan, onChanged: (p) => setState(() => _plan = p)),
          ],
          if (_error != null) ...[
            const SizedBox(height: 16),
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
          const SizedBox(height: 24),
          FilledButton(onPressed: _busy ? null : _pickStarter, child: const Text('Choose a deck')),
        ],
      );

  static const _starterDecks = [
    'js-closures', 'js-coercion', 'js-event-loop', 'js-this', 'js-utilities', 'typescript',
  ];

  /// Ready-made cards that need no AI and no internet.
  Future<void> _pickStarter() async {
    final decks = <String, Deck>{};
    for (final id in _starterDecks) {
      try {
        final json = await rootBundle.loadString('decks/$id.json');
        decks[json] = Deck.parse(json);
      } catch (e) {
        debugPrint('deck $id: $e');
      }
    }
    if (!mounted) return;
    final json = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => ListView(
        shrinkWrap: true,
        children: [
          const ListTile(
            title: Text('Ready-made questions'),
            subtitle: Text('No AI or internet needed'),
          ),
          for (final MapEntry(key: json, value: deck) in decks.entries)
            ListTile(
              leading: const Icon(Icons.style_outlined),
              title: Text(deck.topic),
              subtitle: Text('${deck.cards.length} questions'),
              onTap: () => Navigator.pop(c, json),
            ),
        ],
      ),
    );
    if (json == null) return;
    if (widget.askTimes && _plan.problem != null) return setState(() => _error = _plan.problem);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.ctx.learning.importDeck(json);
      if (widget.askTimes) await Knocks(widget.ctx.db, widget.ctx.scheduler).save(_plan);
      if (mounted) widget.onDone?.call();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    if (widget.ctx.gemini.apiKey.isEmpty) return _withoutAi(text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(widget.topic ?? 'What do you want to learn?', style: text.headlineMedium),
        const SizedBox(height: 16),
        if (widget.topic == null) ...[
          PickField(controller: _topic, options: learningTopics, label: 'Topic'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final t in popularTopics)
                ActionChip(label: Text(t), onPressed: _busy ? null : () => _topic.text = t),
            ],
          ),
          const SizedBox(height: 16),
        ],
        Wrap(
          spacing: 8,
          children: [
            for (final MapEntry(key: level, value: label) in _levels.entries)
              ChoiceChip(label: Text(label), selected: _level == level, onSelected: (_) => setState(() => _level = level)),
          ],
        ),
        if (widget.askTimes) ...[
          const SizedBox(height: 28),
          Text('When should I knock?', style: text.headlineMedium),
          const SizedBox(height: 4),
          const Text('I\'ll send you one small question each time.'),
          const SizedBox(height: 12),
          KnockTimes(plan: _plan, onChanged: (p) => setState(() => _plan = p)),
        ],
        if (_error != null) ...[
          const SizedBox(height: 16),
          Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
        const SizedBox(height: 24),
        FilledButton(
          onPressed: _busy ? null : _start,
          child: Text(_busy ? 'Writing your questions…' : widget.topic == null ? 'Start learning' : 'Add questions'),
        ),
        if (widget.topic == null)
          TextButton.icon(
            onPressed: _busy ? null : _pickStarter,
            icon: const Icon(Icons.style_outlined),
            label: const Text('Or use ready-made questions'),
          ),
      ],
    );
  }
}

/// [StartForm] on its own page, for one more topic or more questions.
class StartScreen extends StatelessWidget {
  const StartScreen({super.key, required this.ctx, required this.askTimes, this.topic});

  final AppContext ctx;
  final bool askTimes;
  final String? topic;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(topic == null ? 'Learn something new' : 'More questions')),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
            child: StartForm(ctx: ctx, askTimes: askTimes, topic: topic, onDone: () => Navigator.of(context).pop()),
          ),
        ),
      );
}
