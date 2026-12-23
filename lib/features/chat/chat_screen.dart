import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show OrderingTerm;
import 'package:flutter/material.dart';

import '../../core/agent/quick_replies.dart';
import '../../core/agent/tools.dart';
import '../../core/app_context.dart';
import '../../core/db/database.dart';
import '../../core/secure/secrets.dart';
import '../../core/suggestions.dart';
import '../../core/voice/speech.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.ctx});

  final AppContext ctx;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _input = TextEditingController();
  bool _busy = false;
  bool _speak = false;
  late final Stream<List<Message>> _messages;

  AppDatabase get _db => widget.ctx.db;

  @override
  void initState() {
    super.initState();
    _messages = (_db.select(_db.messages)
          ..orderBy([(t) => OrderingTerm.desc(t.id)])
          ..limit(200))
        .watch();
    _greetIfNew();
    Secrets.flag(Secrets.speakReplies).then((on) {
      if (mounted) setState(() => _speak = on);
    });
  }

  Future<void> _toggleSpeak() async {
    setState(() => _speak = !_speak);
    await Secrets.setFlag(Secrets.speakReplies, _speak);
    if (!_speak) await Speech.instance.stopSpeaking();
  }

  /// Dictates into the text box, so mistakes can be fixed before sending.
  Future<void> _dictate() async {
    final messenger = ScaffoldMessenger.of(context);
    final before = _input.text.trim();
    final ok = await Speech.instance.listen((text, _) {
      if (mounted && !_busy) _input.text = before.isEmpty ? text : '$before $text';
    });
    if (!ok) {
      messenger.showSnackBar(const SnackBar(content: Text('Speech recognition is not available on this phone')));
    }
  }

  /// The setup bot's opening line on first launch.
  Future<void> _greetIfNew() async {
    final any = await (_db.select(_db.messages)..limit(1)).get();
    if (any.isNotEmpty) return;
    await _db.into(_db.messages).insert(MessagesCompanion.insert(
          role: 'model',
          content: "Hi! I'm Ulearn — your assistant, scheduler, teacher and coach.\n\n"
              "Let's get you set up. I'll ask a few quick questions so I can learn about you. "
              'First: what should I call you?',
        ));
  }

  /// Sends [picked], or what is in the text box.
  Future<void> _send([String? picked]) async {
    final text = (picked ?? _input.text).trim();
    if (text.isEmpty || _busy) return;
    setState(() => _busy = true);
    await Speech.instance.stopListening();
    _input.clear();
    try {
      final reply = await widget.ctx.agent.send(text, confirm: _confirm);
      if (_speak && mounted) unawaited(Speech.instance.speak(reply));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(AgentTool tool, Map<String, dynamic> args) async {
    if (!mounted) return false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tool.confirmTitle ?? 'Allow ${tool.name}?'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final MapEntry(:key, :value) in args.entries) ...[
                Text(key.replaceAll('_', ' '), style: Theme.of(c).textTheme.labelMedium),
                Text(value is String ? value : const JsonEncoder.withIndent('  ').convert(value)),
                const SizedBox(height: 8),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Allow')),
        ],
      ),
    );
    return ok ?? false;
  }

  /// Answers to the last question, or ideas to start with. Typing narrows them down.
  Widget _quickReplies() => StreamBuilder<List<Message>>(
        stream: _messages,
        builder: (context, snap) {
          final last = snap.data?.firstOrNull;
          final options =
              last == null || last.role == 'user' ? const <String>[] : splitQuickReplies(last.content).options;
          return ValueListenableBuilder(
            valueListenable: _input,
            builder: (_, value, _) {
              final typed = value.text.trim();
              final shown = typed.isEmpty
                  ? (options.isEmpty ? chatStarters : options)
                  : matchOptions(
                      [...options, ...chatStarters, for (final t in learningTopics) 'Teach me $t'], typed)
                      .take(8)
                      .toList();
              if (_busy || shown.isEmpty) return const SizedBox.shrink();
              // Answers to a question are all in view; ideas scroll sideways.
              if (typed.isEmpty && options.isNotEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Wrap(
                    spacing: 8,
                    children: [
                      for (final o in options) ActionChip(label: Text(o), onPressed: () => _send(o)),
                    ],
                  ),
                );
              }
              return SingleChildScrollView(
                key: ValueKey((last?.id, typed)),
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    for (final o in shown)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ActionChip(label: Text(o), onPressed: () => _send(o)),
                      ),
                  ],
                ),
              );
            },
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ulearn'),
        actions: [
          IconButton(
            tooltip: _speak ? 'Stop reading replies aloud' : 'Read replies aloud',
            icon: Icon(_speak ? Icons.volume_up : Icons.volume_off_outlined),
            onPressed: _toggleSpeak,
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: StreamBuilder<List<Message>>(
              stream: _messages,
              builder: (context, snap) {
                final messages = snap.data ?? const <Message>[];
                return ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  itemCount: messages.length,
                  itemBuilder: (_, i) => _Bubble(message: messages[i]),
                );
              },
            ),
          ),
          if (_busy) const LinearProgressIndicator(minHeight: 2),
          _quickReplies(),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      minLines: 1,
                      maxLines: 5,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: const InputDecoration(
                        hintText: 'Ask me anything',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  ValueListenableBuilder<bool>(
                    valueListenable: Speech.instance.listening,
                    builder: (_, on, _) => IconButton(
                      tooltip: on ? 'Stop' : 'Speak',
                      icon: Icon(on ? Icons.stop_circle_outlined : Icons.mic_none),
                      onPressed: _busy ? null : (on ? Speech.instance.stopListening : _dictate),
                    ),
                  ),
                  IconButton.filled(
                    onPressed: _busy ? null : _send,
                    icon: const Icon(Icons.send),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message});

  final Message message;

  @override
  Widget build(BuildContext context) {
    final mine = message.role == 'user';
    final scheme = Theme.of(context).colorScheme;
    if (!mine) {
      // Replies are for reading, so they get the full width instead of a bubble.
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: SelectableText(splitQuickReplies(message.content).text, style: Theme.of(context).textTheme.bodyLarge),
      );
    }
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.82),
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: scheme.primaryContainer,
          borderRadius: const BorderRadius.all(Radius.circular(20)).copyWith(bottomRight: const Radius.circular(4)),
        ),
        child: SelectableText(message.content, style: TextStyle(color: scheme.onPrimaryContainer, fontSize: 16)),
      ),
    );
  }
}
