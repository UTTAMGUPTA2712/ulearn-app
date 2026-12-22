import 'dart:convert';
import 'dart:typed_data';

/// One message from the Gemini Live API, reduced to what the app uses.
class LiveEvent {
  LiveEvent({
    this.ready = false,
    this.audio = const [],
    this.heard = '',
    this.said = '',
    this.interrupted = false,
    this.turnComplete = false,
    this.goAway = false,
    this.resumeHandle,
    this.promptTokens = 0,
    this.outputTokens = 0,
  });

  final bool ready;

  /// 16-bit little-endian PCM, 24 kHz mono.
  final List<Uint8List> audio;

  /// Transcript pieces: the user's speech and the model's speech.
  final String heard;
  final String said;
  final bool interrupted;
  final bool turnComplete;

  /// The server is about to close this connection.
  final bool goAway;
  final String? resumeHandle;
  final int promptTokens;
  final int outputTokens;

  /// Frames arrive as text or as binary UTF-8, both holding JSON.
  static LiveEvent parse(Object frame) {
    final m = jsonDecode(frame is String ? frame : utf8.decode((frame as List).cast<int>())) as Map;
    final c = (m['serverContent'] as Map?) ?? const {};
    final resume = m['sessionResumptionUpdate'] as Map?;
    final usage = m['usageMetadata'] as Map?;
    int count(String key) => (usage?[key] as num?)?.toInt() ?? 0;
    return LiveEvent(
      ready: m.containsKey('setupComplete'),
      audio: [
        for (final p in ((c['modelTurn'] as Map?)?['parts'] as List? ?? const []).cast<Map>())
          if (p['inlineData'] case {'data': final String data}) base64.decode(data),
      ],
      heard: '${(c['inputTranscription'] as Map?)?['text'] ?? ''}',
      said: '${(c['outputTranscription'] as Map?)?['text'] ?? ''}',
      interrupted: c['interrupted'] == true,
      turnComplete: c['turnComplete'] == true,
      goAway: m.containsKey('goAway'),
      resumeHandle: resume?['resumable'] == true ? resume!['newHandle'] as String? : null,
      promptTokens: count('promptTokenCount'),
      outputTokens: count('responseTokenCount') + count('thoughtsTokenCount'),
    );
  }

  static String setup({required String model, required String system, String? resumeHandle}) => jsonEncode({
        'setup': {
          'model': 'models/$model',
          'generationConfig': {
            'responseModalities': ['AUDIO'],
          },
          'systemInstruction': {
            'parts': [
              {'text': system}
            ],
          },
          'inputAudioTranscription': <String, dynamic>{},
          'outputAudioTranscription': <String, dynamic>{},
          // Keeps long interviews going past the per-connection limit.
          'contextWindowCompression': {'slidingWindow': <String, dynamic>{}},
          'sessionResumption': {'handle': ?resumeHandle},
        },
      });

  static String text(String text) => jsonEncode({
        'realtimeInput': {'text': text},
      });

  static String microphone(List<int> pcm16k) => jsonEncode({
        'realtimeInput': {
          'audio': {'mimeType': 'audio/pcm;rate=16000', 'data': base64.encode(pcm16k)},
        },
      });
}
