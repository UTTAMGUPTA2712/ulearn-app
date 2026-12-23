import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_context.dart';
import '../../core/db/database.dart';
import '../../core/interview/interview_service.dart';
import '../../core/voice/live_session.dart';
import '../../core/voice/speech.dart';
import '../common/code_text.dart';
import 'interview_screens.dart';
import '../common/theme.dart';
import '../common/tide.dart';

/// One interview: live voice with Gemini, or turn by turn using the phone's own
/// speech recognition or the keyboard.
class InterviewSessionScreen extends StatefulWidget {
  const InterviewSessionScreen({super.key, required this.ctx, required this.interview});

  final AppContext ctx;
  final Interview interview;

  @override
  State<InterviewSessionScreen> createState() => _InterviewSessionScreenState();
}

class _InterviewSessionScreenState extends State<InterviewSessionScreen> {
  late final Stream<List<InterviewTurn>> _turns = _service.watchTurns(widget.interview.id);
  final _answer = TextEditingController();
  final _clock = Stopwatch();
  Timer? _tick;
  LiveSession? _live;
  bool _typed = false;
  bool _busy = false;
  String? _notice;

  InterviewService get _service => widget.ctx.interviews;
  Interview get _interview => widget.interview;
  bool get _running => _live != null || _typed;

  @override
  void dispose() {
    _tick?.cancel();
    _live?.state.removeListener(_onLiveState);
    _live?.close();
    Speech.instance.stopListening();
    Speech.instance.stopSpeaking();
    _answer.dispose();
    super.dispose();
  }

  void _startClock() {
    _clock.start();
    _tick ??= Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  Future<void> _startLive() async {
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      final model = await widget.ctx.gemini.liveModel();
      if (!mounted) return;
      if (model == null) {
        setState(() => _notice = 'Your API key has no live voice model. Use turn by turn instead.');
        return;
      }
      final earlier = (await _service.turns(_interview.id))
          .map((t) => '${t.role == 'user' ? 'Candidate' : 'Interviewer'}: ${t.content}')
          .join('\n');
      if (!mounted) return;
      final live = LiveSession(
        apiKey: widget.ctx.gemini.apiKey,
        model: model,
        system: '${_service.prompt(_interview, spoken: true)}'
            '${earlier.isEmpty ? '' : '\n\nThe interview was paused. Continue from here:\n$earlier'}',
        onTurn: (role, text) => _service.addTurn(_interview.id, role, text),
        onUsage: widget.ctx.gemini.onUsage,
      );
      live.state.addListener(_onLiveState);
      setState(() => _live = live);
      _startClock();
      await live.start();
    } catch (e) {
      if (mounted) setState(() => _notice = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _onLiveState() {
    final live = _live;
    if (!mounted || live == null) return;
    setState(() {
      if (live.state.value == LiveState.closed) {
        _notice = live.error;
        _live = null;
        _clock.stop();
      }
    });
  }

  Future<void> _startTyped() async {
    setState(() => _typed = true);
    _startClock();
    final turns = await _service.turns(_interview.id);
    if (turns.isEmpty || turns.last.role == 'user') await _ask();
  }

  Future<void> _ask() async {
    setState(() => _busy = true);
    try {
      final line = await _service.next(_interview);
      if (mounted) unawaited(Speech.instance.speak(line));
    } catch (e) {
      if (mounted) setState(() => _notice = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendAnswer() async {
    final text = _answer.text.trim();
    if (_busy) return;
    if (text.isEmpty) {
      // Lets "send" retry after a failed request.
      final turns = await _service.turns(_interview.id);
      if (turns.isEmpty || turns.last.role == 'user') await _ask();
      return;
    }
    setState(() => _notice = null);
    await Speech.instance.stopListening();
    await _service.addTurn(_interview.id, 'user', text);
    _answer.clear();
    await _ask();
  }

  Future<void> _dictate() async {
    final before = _answer.text.trim();
    final ok = await Speech.instance.listen((text, _) {
      if (mounted) _answer.text = before.isEmpty ? text : '$before $text';
    });
    if (!ok && mounted) setState(() => _notice = 'Speech recognition is not available. You can type instead.');
  }

  Future<void> _finish() async {
    setState(() {
      _busy = true;
      _notice = null;
    });
    _clock.stop();
    final live = _live;
    live?.state.removeListener(_onLiveState);
    try {
      await live?.close();
      _live = null;
      await Speech.instance.stopSpeaking();
      final report = await _service.finish(_interview);
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
        builder: (_) => ReportScreen(report: report, title: _interview.role),
      ));
    } catch (e) {
      if (mounted) {
        setState(() {
          _notice = '$e';
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final left = Duration(minutes: _interview.minutes) - _clock.elapsed;
    final seconds = left.inSeconds.abs();
    final clock = '${left.isNegative ? '+' : ''}${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
    return ImmersiveScaffold(
      world: Palette.world(_interview.role),
      // Fills up as the time runs out.
      level: _clock.elapsed.inSeconds / (_interview.minutes * 60),
      title: _interview.role,
      actions: [
          if (_running)
            Center(
              child: Text(clock,
                  style: TextStyle(fontSize: 17, color: left.isNegative ? Palette.errorText : Colors.white)),
            ),
          TextButton(onPressed: _busy ? null : _finish, child: const Text('Finish', style: TextStyle(color: Palette.accentText))),
        ],
      builder: (context) => SafeArea(
        child: Column(
          children: [
            Expanded(child: _transcript()),
            if (_busy) const LinearProgressIndicator(minHeight: 2),
            if (_notice != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(_notice!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: _live != null
                  ? _liveControls(_live!)
                  : _typed
                      ? _typedControls()
                      : _chooser(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _transcript() => StreamBuilder<List<InterviewTurn>>(
        stream: _turns,
        builder: (context, snap) {
          final turns = (snap.data ?? const <InterviewTurn>[]).reversed.toList();
          final scheme = Theme.of(context).colorScheme;
          return ListView.builder(
            reverse: true,
            padding: const EdgeInsets.all(12),
            itemCount: turns.length,
            itemBuilder: (_, i) {
              final mine = turns[i].role == 'user';
              return Align(
                alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.82),
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: mine ? scheme.primaryContainer : scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: FencedText(turns[i].content),
                ),
              );
            },
          );
        },
      );

  Widget _chooser() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton.icon(
            onPressed: _busy ? null : _startLive,
            icon: const Icon(Icons.graphic_eq),
            label: const Text('Live voice interview'),
          ),
          TextButton(
            onPressed: _busy ? null : _startTyped,
            child: const Text('Turn by turn (speak or type)'),
          ),
        ],
      );

  Widget _liveControls(LiveSession live) => Row(
        children: [
          Expanded(
            child: Text(switch (live.state.value) {
              LiveState.connecting => 'Connecting…',
              LiveState.listening => 'Listening. Speak normally.',
              LiveState.speaking => 'Interviewer speaking. You can interrupt.',
              LiveState.closed => 'Ended',
            }),
          ),
          ValueListenableBuilder<bool>(
            valueListenable: live.muted,
            builder: (_, muted, _) => IconButton.filledTonal(
              tooltip: muted ? 'Unmute' : 'Mute',
              icon: Icon(muted ? Icons.mic_off : Icons.mic),
              onPressed: () => live.muted.value = !muted,
            ),
          ),
        ],
      );

  Widget _typedControls() => Row(
        children: [
          Expanded(
            child: TextField(
              controller: _answer,
              minLines: 1,
              maxLines: 6,
              decoration: const InputDecoration(
                  hintText: 'Your answer', border: OutlineInputBorder(), isDense: true),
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
            tooltip: 'Send',
            onPressed: _busy ? null : _sendAnswer,
            icon: const Icon(Icons.send),
          ),
        ],
      );
}
