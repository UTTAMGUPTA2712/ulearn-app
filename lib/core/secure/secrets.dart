import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Shared by all services, so a change in Settings applies to the next request.
class ModelSettings {
  ModelSettings({required this.chatModel, required this.fastModel});

  /// Used for chat, teaching and interviews.
  String chatModel;

  /// Used for background jobs, memory extraction and news scoring.
  String fastModel;
}

/// API key and model choices, stored in the Android Keystore.
class Secrets {
  // resetOnError would silently wipe the API key and the database key if the
  // key store hiccups, so fail loudly instead.
  static const _storage = FlutterSecureStorage(aOptions: AndroidOptions(resetOnError: false));

  static const _kApiKey = 'gemini_api_key';
  static const _kChatModel = 'chat_model';
  static const _kFastModel = 'fast_model';

  static const defaultChatModel = 'gemini-2.5-flash';
  static const defaultFastModel = 'gemini-2.5-flash';

  /// Creates the encryption key on first launch. The plugin does that on first
  /// use without a lock, so if the app and a background engine both get there
  /// at once, one overwrites the other's key and nothing can be read again.
  /// Errors are left for the screens that read real values to show.
  static Future<void> prepare() async {
    try {
      await _storage.read(key: _kApiKey).timeout(const Duration(seconds: 10));
    } catch (e) {
      debugPrint('secure storage is not available: $e');
    }
  }

  static Future<String?> apiKey() => _storage.read(key: _kApiKey);

  /// The user chose to use the app without AI for now (no API key).
  static const offlineMode = 'offline_mode';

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
    await _storage.delete(key: offlineMode);
    await _storage.write(key: _kChatModel, value: chatModel);
    await _storage.write(key: _kFastModel, value: fastModel);
  }

  /// Changes the models only; the API key stays as it is.
  static Future<void> saveModels(ModelSettings m) async {
    await _storage.write(key: _kChatModel, value: m.chatModel);
    await _storage.write(key: _kFastModel, value: m.fastModel);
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
  static const speakReplies = 'speak_replies';

  static Future<String?> read(String name) => _storage.read(key: name);

  static Future<void> write(String name, String? value) =>
      value == null ? _storage.delete(key: name) : _storage.write(key: name, value: value);

  static Future<bool> flag(String name) async => await read(name) == 'true';

  static Future<void> setFlag(String name, bool on) => write(name, on ? 'true' : null);
}
