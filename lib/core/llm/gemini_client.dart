import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

class GeminiException implements Exception {
  GeminiException(this.message, [this.statusCode, this.network = false]);

  final String message;
  final int? statusCode;

  /// The request never reached Google (no internet, DNS, timeout).
  final bool network;

  /// Worth trying again, or on another model: rate limit or Google overloaded.
  bool get busy => const {429, 500, 502, 503, 504}.contains(statusCode);

  /// The daily allowance is gone: waiting a few seconds won't help.
  bool get daily => statusCode == 429 && message.startsWith('Today');

  /// A plain-language version of an HTTP failure.
  static GeminiException fromHttp(int? status, String raw) {
    final lower = raw.toLowerCase();
    final text = switch (status) {
      429 => lower.contains('per day') || lower.contains('perday')
          ? 'Today\'s free Gemini limit for this model is used up. It resets daily; I\'ll switch to a lighter model when I can.'
          : 'Gemini is rate-limiting this key (too many requests per minute). Wait a minute and try again.',
      500 || 502 || 503 || 504 => 'Gemini is overloaded right now. Try again in a moment.',
      401 || 403 => 'Google refused the API key. Check it in Settings.',
      400 when lower.contains('api key') => 'Google refused the API key. Check it in Settings.',
      404 => 'That model is not available for your key. Pick another in Settings.',
      _ => raw,
    };
    return GeminiException(text, status);
  }

  @override
  String toString() =>
      'Gemini error${statusCode == null ? '' : ' ($statusCode)'}: $message';
}

class FunctionCall {
  FunctionCall(this.name, this.args, this.id);

  final String name;
  final Map<String, dynamic> args;
  final String? id;
}

class Source {
  Source(this.title, this.uri);

  final String title;
  final String uri;
}

class GeminiResult {
  GeminiResult({
    required this.content,
    required this.text,
    required this.calls,
    required this.sources,
  });

  /// The raw model turn. Append it to `contents` unchanged so thought
  /// signatures and function-call ids round-trip correctly.
  final Map<String, dynamic> content;
  final String text;
  final List<FunctionCall> calls;
  final List<Source> sources;
}

typedef UsageLogger = Future<void> Function(
    String model, String purpose, int promptTokens, int outputTokens,
    {int cached});

/// Thin REST client for the Gemini Developer API using the user's own key.
/// Docs: https://ai.google.dev/api
class GeminiClient {
  GeminiClient(this.apiKey, {this.onUsage})
      : _dio = Dio(BaseOptions(
          baseUrl: 'https://generativelanguage.googleapis.com/v1beta',
          headers: {'x-goog-api-key': apiKey},
          contentType: 'application/json',
          connectTimeout: const Duration(seconds: 20),
          receiveTimeout: const Duration(minutes: 3),
        ));

  final String apiKey;
  final Dio _dio;
  final UsageLogger? onUsage;

  /// Built-in tools. On many models these can't be mixed with function
  /// declarations in one request, so the agent calls them in a sub-request.
  static const googleSearchTool = {'google_search': <String, dynamic>{}};
  static const urlContextTool = {'url_context': <String, dynamic>{}};

  static Map<String, dynamic> userText(String text) => {
        'role': 'user',
        'parts': [
          {'text': text}
        ],
      };

  static Map<String, dynamic> modelText(String text) => {
        'role': 'model',
        'parts': [
          {'text': text}
        ],
      };

  /// Validates the key and returns models that support generateContent.
  Future<List<String>> listModels() => _modelsFor('generateContent');

  static const _notText = ['tts', 'image', 'embedding', 'audio', 'live', 'aqa', 'imagen', 'veo', 'learnlm'];

  /// Models to choose from for chat and background work, newer versions first.
  Future<List<String>> listTextModels() async =>
      (await listModels()).where((m) => !_notText.any(m.contains)).toList()..sort((a, b) => b.compareTo(a));

  /// The best voice-conversation model this key can use, or null.
  Future<String?> liveModel() async => pickLiveModel(await _modelsFor('bidiGenerateContent'));

  static String? pickLiveModel(List<String> names) {
    // Preferred first. Others must be conversational, not translation etc.
    for (final name in ['gemini-live-1', 'gemini-4-live', 'gemini-3.8-live']) {
      if (names.contains(name)) return name;
    }
    final other = RegExp('translate|transcribe|duplex|robotics|tts');
    return names
        .where((n) => (n.contains('live') || n.contains('native-audio')) && !other.hasMatch(n))
        .firstOrNull;
  }

  Future<List<String>> _modelsFor(String method) async {
    final data =
        await _call(() => _dio.get('/models', queryParameters: {'pageSize': 1000}));
    final models = ((data['models'] as List?) ?? const []).cast<Map>();
    return [
      for (final m in models)
        if (((m['supportedGenerationMethods'] as List?) ?? const [])
            .contains(method))
          (m['name'] as String).replaceFirst('models/', ''),
    ];
  }

  Future<GeminiResult> generate({
    required String model,
    required List<Map<String, dynamic>> contents,
    String? system,
    List<Map<String, dynamic>>? tools,
    Map<String, dynamic>? responseSchema,
    double? temperature,
    String purpose = 'chat',
  }) async {
    final body = <String, dynamic>{
      'contents': contents,
      if (system != null)
        'systemInstruction': {
          'parts': [
            {'text': system}
          ]
        },
      if (tools != null && tools.isNotEmpty) 'tools': tools,
      'generationConfig': {
        'temperature': ?temperature,
        if (responseSchema != null) ...{
          'responseMimeType': 'application/json',
          'responseSchema': responseSchema,
        },
      },
    };

    final (data, usedModel) = await _generateRaw(model, body);

    final candidates = (data['candidates'] as List?) ?? const [];
    if (candidates.isEmpty) {
      final reason = data['promptFeedback']?['blockReason'];
      throw GeminiException(
          'No answer returned${reason == null ? '' : ' (blocked: $reason)'}');
    }
    final cand = (candidates.first as Map).cast<String, dynamic>();
    final content = Map<String, dynamic>.from(
        (cand['content'] as Map?) ?? const {'parts': []});
    content['role'] ??= 'model';

    final text = StringBuffer();
    final calls = <FunctionCall>[];
    for (final part in ((content['parts'] as List?) ?? const []).cast<Map>()) {
      if (part['thought'] == true) continue;
      if (part['text'] is String) text.write(part['text']);
      final fc = part['functionCall'];
      if (fc is Map) {
        calls.add(FunctionCall(
          fc['name'] as String,
          ((fc['args'] as Map?) ?? const {}).cast<String, dynamic>(),
          fc['id'] as String?,
        ));
      }
    }

    final sources = <Source>[];
    final chunks = (cand['groundingMetadata']?['groundingChunks'] as List?) ??
        const [];
    for (final chunk in chunks.cast<Map>()) {
      final web = chunk['web'];
      if (web is Map && web['uri'] is String) {
        sources.add(Source('${web['title'] ?? web['uri']}', web['uri'] as String));
      }
    }

    final usage = data['usageMetadata'];
    if (usage is Map && onUsage != null) {
      final prompt = (usage['promptTokenCount'] as num?)?.toInt() ?? 0;
      final output = ((usage['candidatesTokenCount'] as num?)?.toInt() ?? 0) +
          ((usage['thoughtsTokenCount'] as num?)?.toInt() ?? 0);
      try {
        await onUsage!(usedModel, purpose, prompt, output,
            cached: (usage['cachedContentTokenCount'] as num?)?.toInt() ?? 0);
      } catch (e) {
        debugPrint('usage log failed: $e');
      }
    }

    return GeminiResult(
      content: content,
      text: text.toString().trim(),
      calls: calls,
      sources: sources,
    );
  }

  /// Models to fall back on when the chosen one is rate-limited or overloaded.
  /// Free keys have a separate, much larger allowance for these.
  static const fallbackModels = ['gemini-2.5-flash', 'gemini-2.5-flash-lite'];

  Future<(Map<String, dynamic>, String)> _generateRaw(
      String model, Map<String, dynamic> body) async {
    GeminiException? first;
    for (final m in [model, ...fallbackModels.where((f) => f != model)]) {
      try {
        final data = await _call(() => _dio.post('/models/$m:generateContent', data: body));
        if (m != model) debugPrint('gemini: $model unavailable, answered by $m');
        return (data, m);
      } on GeminiException catch (e) {
        first ??= e;
        // Only a limit, an outage or a missing model is worth another model.
        if (!(e.busy || e.statusCode == 404)) {
          // A fallback's own error would hide the real cause.
          throw first;
        }
      }
    }
    throw first!;
  }

  Future<List<double>> embed(String text,
      {String model = 'gemini-embedding-001', int dimensions = 768}) async {
    final data = await _call(() => _dio.post('/models/$model:embedContent', data: {
          'content': {
            'parts': [
              {'text': text}
            ]
          },
          'outputDimensionality': dimensions,
        }));
    final values = (data['embedding']?['values'] as List?) ?? const [];
    return [for (final v in values) (v as num).toDouble()];
  }

  static const _retryDelays = [Duration(seconds: 2), Duration(seconds: 6)];

  /// Retries short outages and rate limits a couple of times before giving up.
  Future<Map<String, dynamic>> _call(
      Future<Response<dynamic>> Function() request) async {
    if (apiKey.isEmpty) {
      throw GeminiException('This needs AI. Add a Gemini API key in Me → Settings.');
    }
    for (var attempt = 0;; attempt++) {
      try {
        final response = await request();
        return Map<String, dynamic>.from(response.data as Map);
      } on DioException catch (e) {
        final error = _toException(e);
        final retry =
            error.network ? e.type != DioExceptionType.receiveTimeout : error.busy && !error.daily;
        if (!retry || attempt >= _retryDelays.length) throw error;
        await Future<void>.delayed(_retryDelays[attempt]);
      }
    }
  }

  static GeminiException _toException(DioException e) {
    final status = e.response?.statusCode;
    if (status == null) {
      return GeminiException(
          'Can\'t reach Google\'s servers. Check your internet connection, turn off any VPN, and try again.',
          null,
          true);
    }
    final data = e.response?.data;
    final raw = data is Map && data['error'] is Map
        ? '${data['error']['message']}'
        : (e.message ?? e.type.name);
    return GeminiException.fromHttp(status, raw);
  }
}
