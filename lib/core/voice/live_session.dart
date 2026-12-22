import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_pcm_sound/flutter_pcm_sound.dart';
import 'package:record/record.dart';
import 'package:web_socket_channel/io.dart';

import '../llm/gemini_client.dart';
import 'live_protocol.dart';

enum LiveState { connecting, listening, speaking, closed }

/// A spoken conversation with Gemini Live: microphone in, voice out, plus a
/// transcript of both sides through [onTurn].
class LiveSession {
  LiveSession({
    required this.apiKey,
    required this.model,
    required this.system,
    required this.onTurn,
    this.onUsage,
  });

  final String apiKey;
  final String model;
  final String system;

  /// Complete turns: role is 'user' or 'model'.
  final Future<void> Function(String role, String text) onTurn;
  final UsageLogger? onUsage;

  final state = ValueNotifier(LiveState.connecting);
  final muted = ValueNotifier(false);

  /// Set when the session ended because something went wrong.
  String? error;

  static const _maxReconnects = 5;

  final _recorder = AudioRecorder();
  IOWebSocketChannel? _socket;
  StreamSubscription<dynamic>? _messages;
  StreamSubscription<Uint8List>? _mic;
  Timer? _setupTimeout;
  Timer? _drain;
  Future<void> _saving = Future.value();
  String? _resume;
  String _heard = '', _said = '';
  int _reconnects = 0;
  int _prompt = 0, _output = 0;
  bool _ready = false, _started = false, _closing = false;

  Future<void> start() async {
    if (!await _recorder.hasPermission()) {
      await _fail('Allow the microphone to do a voice interview.');
      return;
    }
    try {
      await FlutterPcmSound.setLogLevel(LogLevel.error);
      await FlutterPcmSound.setup(sampleRate: 24000, channelCount: 1);
      await FlutterPcmSound.setFeedThreshold(2400);
      FlutterPcmSound.setFeedCallback(_onPlayback);
      await _startMicrophone();
    } catch (e) {
      await _fail('Could not start audio: $e');
      return;
    }
    if (!_closing) _connect();
  }

  Future<void> _startMicrophone() async {
    final stream = await _recorder.startStream(const RecordConfig(
      encoder: AudioEncoder.pcm16bits,
      sampleRate: 16000,
      numChannels: 1,
      // Without these the interviewer hears itself and interrupts its own answer.
      echoCancel: true,
      noiseSuppress: true,
      androidConfig: AndroidRecordConfig(
        audioSource: AndroidAudioSource.voiceCommunication,
        audioManagerMode: AudioManagerMode.modeInCommunication,
        speakerphone: true,
      ),
    ));
    _mic = stream.listen((pcm) {
      if (_ready && !muted.value) _send(LiveEvent.microphone(pcm));
    }, onError: (Object e) => _fail('Microphone error: $e'));
  }

  void _connect() {
    _ready = false;
    final socket = IOWebSocketChannel.connect(
      Uri.parse('wss://generativelanguage.googleapis.com/ws/'
          'google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent?key=$apiKey'),
      connectTimeout: const Duration(seconds: 15),
    );
    _socket = socket;
    // Failures are also reported to the stream below.
    socket.ready.then((_) {}, onError: (_) {});
    _messages = socket.stream.listen(
      (frame) => _onMessage(frame as Object),
      onError: (Object e) => _onClosed(socket),
      onDone: () => _onClosed(socket),
      cancelOnError: true,
    );
    _send(LiveEvent.setup(model: model, system: system, resumeHandle: _resume));
    _setupTimeout?.cancel();
    _setupTimeout = Timer(const Duration(seconds: 25), () => _fail('The voice service did not answer.'));
  }

  void _send(String message) {
    try {
      _socket?.sink.add(message);
    } catch (e) {
      debugPrint('live send failed: ${e.runtimeType}');
    }
  }

  void _onMessage(Object frame) {
    if (_closing) return;
    final LiveEvent e;
    try {
      e = LiveEvent.parse(frame);
    } catch (_) {
      debugPrint('live: skipped an unreadable message');
      return;
    }
    if (e.ready) {
      _setupTimeout?.cancel();
      _ready = true;
      state.value = LiveState.listening;
      if (!_started) {
        _started = true;
        _send(LiveEvent.text('(The candidate has joined. Greet them and begin.)'));
      }
    }
    if (e.resumeHandle != null) {
      _resume = e.resumeHandle;
      _reconnects = 0;
    }
    _prompt += e.promptTokens;
    _output += e.outputTokens;

    if (e.heard.isNotEmpty) {
      _flushModel();
      _heard += e.heard;
    }
    if (e.said.isNotEmpty) {
      _flushUser();
      _said += e.said;
    }
    if (e.interrupted) {
      _stopPlayback();
      _flushModel();
    }
    for (final pcm in e.audio) {
      state.value = LiveState.speaking;
      // Copied, because the plugin sends the whole underlying buffer.
      FlutterPcmSound.feed(PcmArrayInt16(bytes: ByteData.sublistView(Uint8List.fromList(pcm))));
    }
    if (e.turnComplete) {
      _flushUser();
      _flushModel();
    }
    if (e.goAway) _reconnect();
  }

  void _flushUser() {
    final text = _heard;
    _heard = '';
    _save('user', text);
  }

  void _flushModel() {
    final text = _said;
    _said = '';
    _save('model', text);
  }

  /// One at a time, so turns are stored in the order they were spoken.
  void _save(String role, String text) {
    if (text.trim().isEmpty) return;
    _saving = _saving.then((_) => onTurn(role, text)).catchError((Object e) {
      debugPrint('live: could not save a turn: $e');
    });
  }

  void _onPlayback(int remainingFrames) {
    _drain?.cancel();
    if (remainingFrames == 0 && state.value == LiveState.speaking) {
      _drain = Timer(const Duration(milliseconds: 300), () {
        if (state.value == LiveState.speaking) state.value = LiveState.listening;
      });
    }
  }

  /// The user spoke over the interviewer: drop the audio still queued.
  Future<void> _stopPlayback() async {
    if (state.value == LiveState.speaking) state.value = LiveState.listening;
    await FlutterPcmSound.release();
    if (_closing) return;
    await FlutterPcmSound.setup(sampleRate: 24000, channelCount: 1);
    await FlutterPcmSound.setFeedThreshold(2400);
  }

  void _onClosed(IOWebSocketChannel socket) {
    if (_closing || socket != _socket) return;
    final reason = socket.closeReason;
    if (_resume != null) {
      _reconnect();
    } else {
      _fail(reason == null || reason.isEmpty
          ? 'The voice connection was lost.'
          : 'The voice service closed the connection: $reason');
    }
  }

  void _reconnect() {
    if (_closing) return;
    if (_resume == null || ++_reconnects > _maxReconnects) {
      _fail('The voice connection was lost.');
      return;
    }
    state.value = LiveState.connecting;
    _ready = false;
    final old = _socket;
    _socket = null;
    _messages?.cancel();
    old?.sink.close();
    Timer(Duration(milliseconds: 300 * _reconnects), () {
      if (!_closing) _connect();
    });
  }

  Future<void> _fail(String message) async {
    if (_closing) return;
    error = message;
    await close();
  }

  /// Ends the call and waits until the whole transcript is stored.
  Future<void> close() async {
    if (_closing) return _saving;
    _closing = true;
    _setupTimeout?.cancel();
    _drain?.cancel();
    _flushUser();
    _flushModel();
    final socket = _socket;
    _socket = null;
    await _messages?.cancel();
    unawaited(socket?.sink.close() ?? Future.value());
    await _mic?.cancel();
    try {
      await _recorder.dispose();
      FlutterPcmSound.setFeedCallback(null);
      await FlutterPcmSound.release();
    } catch (e) {
      debugPrint('live: audio cleanup failed: $e');
    }
    await _saving;
    if (_prompt + _output > 0) await onUsage?.call(model, 'live', _prompt, _output);
    state.value = LiveState.closed;
  }
}
