import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class ModelSettings {
  const ModelSettings({required this.chatModel, required this.fastModel});

  /// Used for chat, teaching and interviews.
  final String chatModel;

  /// Used for background jobs, memory extraction and news scoring.
  final String fastModel;
}

/// API key and model choices, stored in the Android Keystore.
class Secrets {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  static const _kApiKey = 'gemini_api_key';
  static const _kChatModel = 'chat_model';
  static const _kFastModel = 'fast_model';

  static const defaultChatModel = 'gemini-2.5-pro';
  static const defaultFastModel = 'gemini-2.5-flash';

  static Future<String?> apiKey() => _storage.read(key: _kApiKey);

  static Future<ModelSettings> models() async => ModelSettings(
        chatModel: await _storage.read(key: _kChatModel) ?? defaultChatModel,
        fastModel: await _storage.read(key: _kFastModel) ?? defaultFastModel,
      );

  static Future<void> save({
    required String apiKey,
    required String chatModel,
    required String fastModel,
  }) async {
    await _storage.write(key: _kApiKey, value: apiKey);
    await _storage.write(key: _kChatModel, value: chatModel);
    await _storage.write(key: _kFastModel, value: fastModel);
  }

  static Future<void> clearApiKey() => _storage.delete(key: _kApiKey);
}
