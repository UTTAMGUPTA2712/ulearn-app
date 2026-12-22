import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/common.dart' show CommonDatabase;
import 'package:sqlite3/sqlite3.dart';

import '../secure/secrets.dart';

/// Encrypts the database file with a random key kept in the Android Keystore.
/// Uses SQLite3MultipleCiphers (see `hooks:` in pubspec.yaml).
class DbCipher {
  static const _plainHeader = 'SQLite format 3\u0000';

  /// Makes sure a key exists and the file is encrypted. Runs before every open;
  /// after the first launch it only reads the key.
  static Future<({String path, String key})> prepare() async {
    final dir = await getApplicationDocumentsDirectory();
    final path = p.join(dir.path, 'ulearn.sqlite');
    return _exclusive('$path.lock', () async {
      final file = File(path);
      final exists = file.existsSync() && file.lengthSync() > 0;
      final plain = exists && isPlaintext(file);
      var key = await Secrets.databaseKey();
      if (key == null) {
        if (exists && !plain) {
          throw StateError('The database key is missing from this phone\'s key store, so the '
              'saved data can\'t be opened. Reinstall the app and restore a Drive backup.');
        }
        key = newKey();
        await Secrets.saveDatabaseKey(key);
      }
      if (plain) encryptInPlace(path, key);
      return (path: path, key: key);
    });
  }

  static String newKey() {
    final random = Random.secure();
    return [for (var i = 0; i < 32; i++) random.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
  }

  static bool isPlaintext(File file) {
    final raf = file.openSync();
    try {
      return String.fromCharCodes(raf.readSync(16)) == _plainHeader;
    } finally {
      raf.closeSync();
    }
  }

  /// Upgrades a database made before encryption. The encrypted copy is checked
  /// before it replaces the original.
  static void encryptInPlace(String path, String key) {
    final temp = File('$path.encrypting');
    if (temp.existsSync()) temp.deleteSync();

    final source = sqlite3.open(path);
    final int version;
    try {
      _requireCipher(source);
      version = source.userVersion;
      source.execute('VACUUM INTO ?', [temp.path]);
    } finally {
      source.close();
    }

    final copy = sqlite3.open(temp.path);
    try {
      copy.execute("PRAGMA rekey = '$key'");
    } finally {
      copy.close();
    }

    final check = sqlite3.open(temp.path);
    try {
      unlock(key)(check);
      final ok = check.select('PRAGMA integrity_check').first.values.first;
      if (ok != 'ok' || check.userVersion != version || isPlaintext(temp)) {
        throw StateError('Encrypting the database failed; the original was kept.');
      }
    } finally {
      check.close();
    }

    temp.renameSync(path);
    // Leftovers of the plaintext file must not be applied to the encrypted one.
    for (final suffix in ['-wal', '-shm', '-journal']) {
      final f = File('$path$suffix');
      if (f.existsSync()) f.deleteSync();
    }
  }

  /// Runs on each new connection, before drift uses it.
  static void Function(CommonDatabase) unlock(String key) => (db) {
        _requireCipher(db);
        db.execute("PRAGMA key = '$key'");
        db.select('SELECT count(*) FROM sqlite_master'); // throws on a wrong key
      };

  static void _requireCipher(CommonDatabase db) {
    if (db.select('PRAGMA cipher').isEmpty) {
      throw StateError('This build has no database encryption support.');
    }
  }

  /// UI and background isolates may start together. OS file locks don't work
  /// between isolates of one process, so use an exclusively created file.
  static Future<T> _exclusive<T>(String lockPath, Future<T> Function() body) async {
    final lock = File(lockPath);
    for (;;) {
      try {
        lock.createSync(exclusive: true);
        break;
      } on FileSystemException {
        if (!lock.existsSync()) continue;
        final DateTime modified;
        try {
          modified = lock.lastModifiedSync();
        } on FileSystemException {
          continue;
        }
        // Left behind by a crash.
        if (DateTime.now().difference(modified) > const Duration(minutes: 1)) {
          try {
            lock.deleteSync();
          } on FileSystemException {
            // another isolate removed it first
          }
          continue;
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
    try {
      return await body();
    } finally {
      if (lock.existsSync()) lock.deleteSync();
    }
  }
}
