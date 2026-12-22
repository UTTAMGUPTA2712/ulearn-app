import 'package:dio/dio.dart';

import 'google_auth.dart';

class GoogleApiException implements Exception {
  GoogleApiException(this.message, this.statusCode);

  final String message;
  final int? statusCode;

  @override
  String toString() => 'Google error${statusCode == null ? '' : ' ($statusCode)'}: $message';
}

/// Authorised JSON requests to Google APIs, with one retry on a stale token.
class GoogleClient {
  GoogleClient({Dio? dio, Future<String> Function()? token, Future<void> Function(String)? dropToken})
      : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 20),
              receiveTimeout: const Duration(minutes: 1),
            )),
        _token = token ?? GoogleAuth.token,
        _dropToken = dropToken ?? GoogleAuth.dropToken;

  final Dio _dio;
  final Future<String> Function() _token;
  final Future<void> Function(String) _dropToken;

  Future<Map<String, dynamic>> get(String url, [Map<String, dynamic>? query]) =>
      json('GET', url, query: query);

  Future<Map<String, dynamic>> post(String url, Object? body, [Map<String, dynamic>? query]) =>
      json('POST', url, body: body, query: query);

  Future<Map<String, dynamic>> json(String method, String url,
      {Object? body, Map<String, dynamic>? query}) async {
    final r = await send(method, url, body: body, query: query);
    return r.data is Map ? Map<String, dynamic>.from(r.data as Map) : {};
  }

  Future<Response<dynamic>> send(
    String method,
    String url, {
    Object? body,
    Map<String, dynamic>? query,
    String? contentType,
    ResponseType responseType = ResponseType.json,
  }) async {
    for (var attempt = 0;; attempt++) {
      final token = await _token();
      try {
        return await _dio.request<dynamic>(
          url,
          data: body,
          queryParameters: query,
          options: Options(
            method: method,
            headers: {'Authorization': 'Bearer $token'},
            contentType: contentType,
            responseType: responseType,
            listFormat: ListFormat.multi,
          ),
        );
      } on DioException catch (e) {
        final status = e.response?.statusCode;
        if (status == 401 && attempt == 0) {
          await _dropToken(token);
          continue;
        }
        final data = e.response?.data;
        final message = data is Map && data['error'] is Map
            ? '${data['error']['message']}'
            : (e.message ?? e.type.name);
        throw GoogleApiException(message, status);
      }
    }
  }
}
