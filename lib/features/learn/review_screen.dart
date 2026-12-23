import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/db/database.dart';
import '../../core/learning/fsrs.dart';
import '../../core/learning/learning_service.dart';
import '../common/code_text.dart';
import '../common/dictation_field.dart';
import '../common/theme.dart';
import '../common/tide.dart';

/// Flashcard review: show front → predict or explain (optional) → reveal back → grade with FSRS.
class ReviewScreen extends StatefulWidget {
  const ReviewScreen({super.key, required this.learning, this.topic, this.focusCardId});

  final LearningService learning;

  /// Only review this topic (null = all due cards).
  final String? topic;

  /// Show this card first (opened from a notification).
  final int? focusCardId;

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  List<StudyCard> _queue = [];
  bool _loading = true;
  bool _revealed = false;
  bool _practice = false;
  int _done = 0;

  /// New cards held back until tomorrow.
  int _waiting = 0;

  /// Goes up with every card shown, so late replies for an earlier one are dropped.
  int _shown = 0;
  final _prediction = TextEditingController();
  final _explanation = TextEditingController();
  bool _explaining = false;
  bool _checking = false;
  ExplanationReview? _check;
  String? _checkError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _prediction.dispose();
    _explanation.dispose();
    super.dispose();
  }

  void _resetCard() {
    _shown++;
    _prediction.clear();
    _explanation.clear();
    _explaining = _checking = _revealed = false;
    _check = null;
    _checkError = null;
  }

  Future<void> _load({bool practice = false}) async {
    setState(() => _loading = true);
    var queue = practice && widget.topic != null
        ? ([...await widget.learning.allInTopic(widget.topic!)]..shuffle())
        : await widget.learning.due(topic: widget.topic);
    if (widget.focusCardId != null && _done == 0) {
      final focus = await widget.learning.card(widget.focusCardId!);
      if (focus != null) queue = [focus, ...queue.where((c) => c.id != focus.id)];
    }
    final waiting = await widget.learning.newWaiting(topic: widget.topic);
    if (!mounted) return;
    setState(() {
      _resetCard();
      _waiting = waiting;
      _queue = queue;
      _practice = practice;
      // A notification shows an ordinary question in full, but not a snippet.
      _revealed = widget.focusCardId != null && _done == 0 && queue.isNotEmpty && !queue.first.hasCode;
      _loading = false;
    });
  }

  Future<void> _grade(Rating rating) async {
    final card = _queue.first;
    await widget.learning.review(card.id, rating);
    if (!mounted) return;
    setState(() {
      _queue = _queue.sublist(1);
      // "Again" cards come back at the end of this session.
      if (rating == Rating.again) _queue = [..._queue, card];
      _resetCard();
      _done++;
    });
  }

  Future<void> _delete() async {
    final card = _queue.first;
    await widget.learning.deleteCard(card.id);
    if (!mounted) return;
    setState(() {
      _queue = _queue.sublist(1);
      _resetCard();
    });
  }

  Future<void> _edit() async {
    final card = _queue.first;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _EditCardDialog(learning: widget.learning, card: card),
    );
    if (saved != true) return;
    final updated = await widget.learning.card(card.id);
    if (!mounted || updated == null) return;
    setState(() => _queue = [for (final c in _queue) c.id == card.id ? updated : c]);
  }

  Future<void> _checkExplanation() async {
    final shown = _shown;
    setState(() {
      _checking = true;
      _checkError = null;
    });
    ExplanationReview? check;
    String? error;
    try {
      check = await widget.learning.checkExplanation(_queue.first, _explanation.text.trim(),
          prediction: _prediction.text.trim());
    } catch (e) {
      error = '$e';
    }
    if (!mounted || shown != _shown) return;
    setState(() {
      _checking = false;
      _check = check;
      _checkError = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final topic = widget.topic ?? _queue.firstOrNull?.topic;
    final total = _done + _queue.length;
    return ImmersiveScaffold(
      world: topic == null ? Palette.worlds.first : Palette.world(topic),
      // The water rises as cards are done.
      level: _loading ? 0 : total == 0 ? 1 : _done / total,
      title: topic ?? 'Review',
      actions: [
        if (_queue.isNotEmpty) ...[
          Center(child: Text('${_queue.length} left')),

          IconButton(tooltip: 'Edit card', icon: const Icon(Icons.edit_outlined), onPressed: _edit),
          IconButton(tooltip: 'Delete card', icon: const Icon(Icons.delete_outline), onPressed: _delete),
        ],
      ],
      builder: (context) => _loading
          ? const Center(child: CircularProgressIndicator())
          : _queue.isEmpty
              ? _finished(context)
              : _cardView(context, _queue.first),
    );
  }

  Widget _finished(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_done == 0 ? 'Nothing due right now.' : 'Done! $_done reviews.',
                style: Theme.of(context).textTheme.displaySmall, textAlign: TextAlign.center),
            if (_waiting > 0) ...[
              const SizedBox(height: 8),
              Text('$_waiting new ${_waiting == 1 ? 'card is' : 'cards are'} waiting. '
                  'You get up to ${LearningService.newPerDay} new cards a day.', textAlign: TextAlign.center),
            ],
            const SizedBox(height: 24),
            if (widget.topic != null && !_practice)
              OutlinedButton(
                onPressed: () => _load(practice: true),
                child: const Text('Practice all cards anyway'),
              ),
            const SizedBox(height: 8),
            FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Back')),
          ],
        ),
      ),
    );
  }

  Widget _cardView(BuildContext context, StudyCard card) {
    final theme = Theme.of(context);
    final preview = widget.learning.preview(card);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (_, box) => SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: box.maxHeight),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [_content(theme, card)],
                    ),
                  ),
                ),
              ),
            ),
            if (!_revealed)
              FilledButton(
                onPressed: () => setState(() => _revealed = true),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                child: const Text('Show answer'),
              )
            else
              Row(
                children: [
                  for (final r in Rating.values)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: FilledButton(
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            _grade(r);
                          },
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(60),
                            padding: EdgeInsets.zero,
                            foregroundColor: Palette.ink,
                            backgroundColor: switch (r) {
                              Rating.again => Palette.again,
                              Rating.hard => Palette.hard,
                              Rating.good => Palette.good,
                              Rating.easy => Palette.easy,
                            },
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(r.label),
                              Text(Fsrs.formatInterval(preview[r]!), style: theme.textTheme.labelSmall?.copyWith(color: Palette.ink)),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _content(ThemeData theme, StudyCard card) {
    final code = card.hasCode;
    const align = TextAlign.start;
    final predicted = _prediction.text.trim();
    final explained = _explanation.text.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        FencedText(card.front,
            style: code ? theme.textTheme.titleLarge : theme.textTheme.headlineMedium, textAlign: align),
        if (card.code != null) ...[const SizedBox(height: 12), CodeBlock(card.code!)],
        if (card.isUnchecked)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('Written by AI, not checked',
                style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.error)),
          ),
        const SizedBox(height: 16),
        if (!_revealed) ...[
          if (code)
            TextField(
              controller: _prediction,
              minLines: 1,
              maxLines: 6,
              autocorrect: false,
              enableSuggestions: false,
              style: codeStyle,
              decoration: InputDecoration(
                labelText: (card.code ?? '').contains('____') ? 'Fill in the gap' : 'Your prediction (optional)',
                border: const OutlineInputBorder(),
              ),
            ),
          const SizedBox(height: 12),
          if (_explaining)
            DictationField(key: ValueKey(_shown), controller: _explanation, label: 'Explain why')
          else
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => _explaining = true),
                icon: const Icon(Icons.record_voice_over_outlined),
                label: const Text('Explain it first'),
              ),
            ),
        ] else ...[
          if (predicted.isNotEmpty) ...[
            Text('You answered', style: theme.textTheme.labelLarge),
            const SizedBox(height: 4),
            CodeBlock(predicted),
            const SizedBox(height: 16),
          ],
          Reveal(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (code) Text('Answer', style: theme.textTheme.labelLarge) else const Divider(),
                const SizedBox(height: 12),
                ..._back(theme, card, align),
              ],
            ),
          ),
          if (explained.isNotEmpty) ..._explanationCheck(theme, explained),
        ],
        const SizedBox(height: 16),
      ],
    );
  }

  /// A code card's back starts with the exact output or missing line.
  List<Widget> _back(ThemeData theme, StudyCard card, TextAlign align) {
    final why = card.code == null ? -1 : card.back.indexOf('\n\nWhy:');
    return [
      if (why > 0) ...[CodeBlock(card.back.substring(0, why)), const SizedBox(height: 12)],
      FencedText(why > 0 ? card.back.substring(why).trim() : card.back,
          style: theme.textTheme.bodyLarge?.copyWith(fontSize: 19), textAlign: align),
    ];
  }

  List<Widget> _explanationCheck(ThemeData theme, String explained) {
    final check = _check;
    Widget section(String title, List<String> lines) => Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.textTheme.labelLarge),
              for (final l in lines) Text(l),
            ],
          ),
        );
    return [
      const Divider(height: 32),
      Text('Your explanation', style: theme.textTheme.labelLarge),
      Text(explained),
      const SizedBox(height: 8),
      if (check != null) ...[
        if (check.contradiction.isNotEmpty) section('Doesn\'t match your prediction', [check.contradiction]),
        if (check.wrong.isNotEmpty) section('Wrong', [for (final w in check.wrong) '• $w']),
        if (check.missed.isNotEmpty) section('Missed', [for (final m in check.missed) '• $m']),
        if (check.wrong.isEmpty && check.missed.isEmpty) section('Nothing missing', const []),
        section('A stronger way to say it', [check.stronger]),
      ] else if (_checking)
        const Center(child: CircularProgressIndicator())
      else if (widget.learning.ctx != null)
        OutlinedButton(onPressed: _checkExplanation, child: const Text('Check my explanation')),
      if (_checkError != null) Text(_checkError!, style: TextStyle(color: theme.colorScheme.error)),
    ];
  }
}

class _EditCardDialog extends StatefulWidget {
  const _EditCardDialog({required this.learning, required this.card});

  final LearningService learning;
  final StudyCard card;

  @override
  State<_EditCardDialog> createState() => _EditCardDialogState();
}

class _EditCardDialogState extends State<_EditCardDialog> {
  late final _front = TextEditingController(text: widget.card.front);
  late final _code = TextEditingController(text: widget.card.code);
  late final _back = TextEditingController(text: widget.card.back);
  String? _error;

  @override
  void dispose() {
    _front.dispose();
    _code.dispose();
    _back.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_front.text.trim().isEmpty || _back.text.trim().isEmpty) {
      setState(() => _error = 'The question and answer can\'t be empty.');
      return;
    }
    await widget.learning.updateCard(widget.card.id, front: _front.text, back: _back.text, code: _code.text);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    Widget field(TextEditingController c, String label, {TextStyle? style}) => Padding(
          padding: const EdgeInsets.only(top: 12),
          child: TextField(
            controller: c,
            minLines: 1,
            maxLines: 8,
            style: style,
            decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
          ),
        );
    return AlertDialog(
      title: const Text('Edit card'),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.card.deckKey != null)
                const Text('This card came from a deck. Importing that deck again replaces your changes.'),
              field(_front, 'Question'),
              field(_code, 'Code (optional)', style: codeStyle),
              field(_back, 'Answer'),
              if (_error != null)
                Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}
