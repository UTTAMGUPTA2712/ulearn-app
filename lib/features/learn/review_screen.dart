import 'package:flutter/material.dart';

import '../../core/db/database.dart';
import '../../core/learning/fsrs.dart';
import '../../core/learning/learning_service.dart';

/// Flashcard review: show front → reveal back → grade with FSRS.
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

  @override
  void initState() {
    super.initState();
    _load();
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
    if (!mounted) return;
    setState(() {
      _queue = queue;
      _practice = practice;
      _revealed = widget.focusCardId != null && _done == 0;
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
      _revealed = false;
      _done++;
    });
  }

  Future<void> _delete() async {
    final card = _queue.first;
    await widget.learning.deleteCard(card.id);
    if (mounted) setState(() => _queue = _queue.sublist(1));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.topic ?? 'Review'),
        actions: [
          if (_queue.isNotEmpty)
            IconButton(
              tooltip: 'Delete card',
              icon: const Icon(Icons.delete_outline),
              onPressed: _delete,
            ),
        ],
        bottom: _queue.isEmpty
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(4),
                child: LinearProgressIndicator(value: _done / (_done + _queue.length)),
              ),
      ),
      body: _loading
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
            const Icon(Icons.celebration_outlined, size: 64),
            const SizedBox(height: 16),
            Text(_done == 0 ? 'Nothing due right now.' : 'Done! $_done reviews.',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 24),
            if (widget.topic != null && !_practice)
              OutlinedButton(
                onPressed: () => _load(practice: true),
                child: const Text('Practice all cards anyway'),
              ),
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Back')),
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
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.topic == null)
              Text(card.topic, style: theme.textTheme.labelLarge, textAlign: TextAlign.center),
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    const SizedBox(height: 32),
                    Text(card.front, style: theme.textTheme.headlineSmall, textAlign: TextAlign.center),
                    if (_revealed) ...[
                      const Padding(padding: EdgeInsets.symmetric(vertical: 24), child: Divider()),
                      SelectableText(card.back, style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
                    ],
                  ],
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
                        child: FilledButton.tonal(
                          onPressed: () => _grade(r),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(56),
                            padding: EdgeInsets.zero,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(r.label),
                              Text(Fsrs.formatInterval(preview[r]!), style: theme.textTheme.labelSmall),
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
}
