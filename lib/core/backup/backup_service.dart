import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart';

import '../db/database.dart';

class BackupException implements Exception {
  BackupException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Copies every table to one passphrase-encrypted file and back.
///
/// The file does not depend on this phone's database key, so it can be
/// restored on a new phone. API keys and tokens are never included.
class BackupService {
  BackupService(this.db);

  final AppDatabase db;

  static const _magic = 'ULBK1';
  static const _iterations = 310000;
  static const minPassphrase = 8;

  /// Layout: magic (5) + salt (16) + nonce (12) + ciphertext + tag (16).
  Future<Uint8List> create(String passphrase) async {
    if (passphrase.length < minPassphrase) {
      throw BackupException('Use a passphrase of at least $minPassphrase characters.');
    }
    final snapshot = await exportJson();
    return Isolate.run(() => _seal(snapshot, passphrase));
  }

  /// Replaces all data on this phone with the backup, or changes nothing.
  Future<void> restore(Uint8List bytes, String passphrase) async {
    final text = await Isolate.run(() => _open(bytes, passphrase));
    await importJson(text);
  }

  Future<String> exportJson() => db.transaction(() async {
        final tables = <String, List<Map<String, Object?>>>{};
        for (final t in db.allTables) {
          final rows = await db.customSelect('SELECT * FROM "${t.actualTableName}"').get();
          tables[t.actualTableName] = [
            for (final r in rows)
              r.data.map((k, v) => MapEntry(k, v is Uint8List ? {'base64': base64.encode(v)} : v)),
          ];
        }
        return jsonEncode({
          'schema': db.schemaVersion,
          'created': DateTime.now().toIso8601String(),
          'tables': tables,
        });
      });

  Future<void> importJson(String text) async {
    final data = jsonDecode(text) as Map<String, dynamic>;
    final schema = data['schema'] as int;
    if (schema > db.schemaVersion) {
      throw BackupException('This backup was made by a newer version of the app. Update the app first.');
    }
    final tables = data['tables'] as Map<String, dynamic>;
    await db.transaction(() async {
      for (final t in db.allTables) {
        final name = t.actualTableName;
        await db.customStatement('DELETE FROM "$name"');
        final known = {for (final c in t.$columns) c.name};
        for (final row in (tables[name] as List? ?? const []).cast<Map<String, dynamic>>()) {
          final cols = row.keys.where(known.contains).toList();
          if (cols.isEmpty) continue;
          await db.customStatement(
            'INSERT INTO "$name" (${cols.map((c) => '"$c"').join(', ')}) '
            'VALUES (${List.filled(cols.length, '?').join(', ')})',
            [
              for (final c in cols)
                row[c] is Map ? base64.decode((row[c] as Map)['base64'] as String) : row[c],
            ],
          );
        }
      }
      await db.deleteRetiredJobs();
    });
    db.markTablesUpdated(db.allTables);
  }

  // -------------------------------------------------------------- crypto

  static Future<SecretKey> _key(String passphrase, List<int> salt) =>
      Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: _iterations, bits: 256)
          .deriveKeyFromPassword(password: passphrase, nonce: salt);

  static Future<Uint8List> _seal(String text, String passphrase) async {
    final salt = SecretKeyData.random(length: 16).bytes;
    final box = await AesGcm.with256bits()
        .encrypt(gzip.encode(utf8.encode(text)), secretKey: await _key(passphrase, salt));
    return Uint8List.fromList([...ascii.encode(_magic), ...salt, ...box.concatenation()]);
  }

  static Future<String> _open(Uint8List bytes, String passphrase) async {
    if (bytes.length < 49 || String.fromCharCodes(bytes.take(5)) != _magic) {
      throw BackupException('This is not a LearnKnock backup file.');
    }
    final box = SecretBox.fromConcatenation(bytes.sublist(21), nonceLength: 12, macLength: 16);
    try {
      final clear =
          await AesGcm.with256bits().decrypt(box, secretKey: await _key(passphrase, bytes.sublist(5, 21)));
      return utf8.decode(gzip.decode(clear));
    } on SecretBoxAuthenticationError {
      throw BackupException('Wrong passphrase, or the backup is damaged.');
    }
  }
}
