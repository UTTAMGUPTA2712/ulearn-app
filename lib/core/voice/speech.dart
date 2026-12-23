import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// The phone's own speech recognition and text-to-speech.
class Speech {
  Speech._();

  static final instance = Speech._();

  final _stt = SpeechToText();
  final _tts = FlutterTts();
  final listening = ValueNotifier(false);
  bool _ttsReady = false;
  void Function(String error)? _onError;

  /// Listens until a pause. [onText] gets the text so far; `done` is true once.
  /// Returns false if speech recognition or the microphone is not available.
  Future<bool> listen(void Function(String text, bool done) onText, {void Function(String error)? onError}) async {
    await stopSpeaking();
    _onError = onError;
    final ready = await _stt.initialize(
      onStatus: (s) => listening.value = s == SpeechToText.listeningStatus,
      onError: (e) {
        listening.value = false;
        _onError?.call(e.errorMsg);
      },
    );
    if (!ready) return false;
    await _stt.listen(
      onResult: (r) => onText(r.recognizedWords, r.finalResult),
      listenOptions: SpeechListenOptions(
        listenMode: ListenMode.dictation,
        pauseFor: const Duration(seconds: 4),
        listenFor: const Duration(minutes: 3),
        cancelOnError: true,
      ),
    );
    return true;
  }

  Future<void> stopListening() => _stt.stop();

  Future<void> speak(String text) async {
    if (!_ttsReady) {
      await _tts.awaitSpeakCompletion(true);
      _ttsReady = true;
    }
    await _tts.stop();
    await _tts.speak(forSpeech(text));
  }

  Future<void> stopSpeaking() => _tts.stop();

  /// Drops links and Markdown marks, which sound bad read aloud.
  static String forSpeech(String text) {
    final s = text
        .replaceAll(RegExp(r'```[\s\S]*?(```|$)'), ' The code is on the screen. ')
        .replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]+\)'), (m) => m[1]!)
        .replaceAll(RegExp(r'https?://\S+'), '')
        .replaceAll(RegExp(r'[*_`#>|]'), '')
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .trim();
    // Android engines reject very long texts.
    return s.length > 3900 ? s.substring(0, 3900) : s;
  }
}
