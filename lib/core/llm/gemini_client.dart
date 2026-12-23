import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

class GeminiException implements Exception {
  GeminiException(this.message, [this.statusCode]);

  final String message;
  final int? statusCode;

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

    final data = await _call(
        () => _dio.post('/models/$model:generateContent', data: body));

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
        await onUsage!(model, purpose, prompt, output,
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

  Future<Map<String, dynamic>> _call(
      Future<Response<dynamic>> Function() request) async {
    try {
      final response = await request();
      return Map<String, dynamic>.from(response.data as Map);
    } on DioException catch (e) {
      final data = e.response?.data;
      final message = data is Map && data['error'] is Map
          ? '${data['error']['message']}'
          : (e.message ?? e.type.name);
      throw GeminiException(message, e.response?.statusCode);
    }
  }
}
