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
  // resetOnError would silently wipe the API key and the database key if the
  // key store hiccups, so fail loudly instead.
  static const _storage = FlutterSecureStorage(aOptions: AndroidOptions(resetOnError: false));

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

  // ------------------------------------------------- other private settings

  static const _kDatabaseKey = 'database_key';

  static Future<String?> databaseKey() => _storage.read(key: _kDatabaseKey);

  static Future<void> saveDatabaseKey(String key) =>
      _storage.write(key: _kDatabaseKey, value: key);

  /// Passphrase that encrypts Drive backups. Also typed in by hand to restore.
  static const backupPassphrase = 'backup_passphrase';
  static const appLock = 'app_lock';
  static const googleConnected = 'google_connected';
  static const pricesSheetId = 'prices_sheet_id';
  static const speakReplies = 'speak_replies';

  static Future<String?> read(String name) => _storage.read(key: name);

  static Future<void> write(String name, String? value) =>
      value == null ? _storage.delete(key: name) : _storage.write(key: name, value: value);

  static Future<bool> flag(String name) async => await read(name) == 'true';

  static Future<void> setFlag(String name, bool on) => write(name, on ? 'true' : null);

  static Future<void> clearApiKey() => _storage.delete(key: _kApiKey);
}
