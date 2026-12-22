import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../secure/secrets.dart';
import 'gmail_service.dart';
import 'google_client.dart';

/// Calendar, Tasks, Drive backup and price lookups for the signed-in user.
class GoogleServices {
  GoogleServices([GoogleClient? client]) : client = client ?? GoogleClient();

  final GoogleClient client;
  late final gmail = GmailService(client);

  // ------------------------------------------------------------ calendar

  static const _calendar = 'https://www.googleapis.com/calendar/v3/calendars/primary/events';

  Future<List<Map<String, dynamic>>> events(DateTime from, DateTime to) async {
    final r = await client.get(_calendar, {
      'timeMin': from.toUtc().toIso8601String(),
      'timeMax': to.toUtc().toIso8601String(),
      'singleEvents': true,
      'orderBy': 'startTime',
      'maxResults': 50,
    });
    return [
      for (final e in (r['items'] as List? ?? const []).cast<Map>())
        {
          'title': e['summary'] ?? '(no title)',
          'start': (e['start'] as Map?)?['dateTime'] ?? (e['start'] as Map?)?['date'],
          'end': (e['end'] as Map?)?['dateTime'] ?? (e['end'] as Map?)?['date'],
          'location': ?e['location'],
        },
    ];
  }

  Future<Map<String, dynamic>> addEvent(
      {required String title, required DateTime start, required DateTime end, String? notes, String? location}) async {
    final r = await client.post(_calendar, {
      'summary': title,
      'start': {'dateTime': start.toUtc().toIso8601String()},
      'end': {'dateTime': end.toUtc().toIso8601String()},
      'description': ?notes,
      'location': ?location,
    });
    return {'event_id': r['id'], 'link': r['htmlLink']};
  }

  // --------------------------------------------------------------- tasks

  static const _tasks = 'https://tasks.googleapis.com/tasks/v1/lists/@default/tasks';

  Future<List<Map<String, dynamic>>> openTasks() async {
    final r = await client.get(_tasks, {'showCompleted': false, 'maxResults': 50});
    return [
      for (final t in (r['items'] as List? ?? const []).cast<Map>())
        {'id': t['id'], 'title': t['title'], 'due': ?t['due'], 'notes': ?t['notes']},
    ];
  }

  Future<Map<String, dynamic>> addTask(String title, {DateTime? due, String? notes}) async {
    final r = await client.post(_tasks, {
      'title': title,
      'notes': ?notes,
      // Google Tasks keeps only the date part.
      if (due != null) 'due': DateTime.utc(due.year, due.month, due.day).toIso8601String(),
    });
    return {'task_id': r['id']};
  }

  Future<void> completeTask(String id) =>
      client.json('PATCH', '$_tasks/${Uri.encodeComponent(id)}', body: {'status': 'completed'});

  // -------------------------------------------------------- drive backup

  static const _drive = 'https://www.googleapis.com/drive/v3/files';
  static const _upload = 'https://www.googleapis.com/upload/drive/v3/files';
  static const _backupName = 'ulearn-backup.bin';

  Future<({String id, DateTime modified})?> latestBackup() async {
    final r = await client.get(_drive, {
      'spaces': 'appDataFolder',
      'q': "name = '$_backupName' and trashed = false",
      'orderBy': 'modifiedTime desc',
      'pageSize': 1,
      'fields': 'files(id,modifiedTime)',
    });
    final files = (r['files'] as List? ?? const []).cast<Map>();
    if (files.isEmpty) return null;
    return (id: '${files.first['id']}', modified: DateTime.parse('${files.first['modifiedTime']}').toLocal());
  }

  /// Replaces the backup in the app's hidden Drive folder. Drive keeps the
  /// previous versions of the file for a while.
  Future<void> uploadBackup(Uint8List bytes) async {
    final existing = await latestBackup();
    final id = existing?.id ??
        (await client.post(_drive, {
          'name': _backupName,
          'parents': ['appDataFolder'],
        }))['id'];
    await client.send(
      'PATCH',
      '$_upload/$id',
      query: {'uploadType': 'media'},
      body: bytes,
      contentType: 'application/octet-stream',
    );
  }

  Future<Uint8List> downloadBackup(String id) async {
    final r = await client.send('GET', '$_drive/$id',
        query: {'alt': 'media'}, responseType: ResponseType.bytes);
    return Uint8List.fromList((r.data as List).cast<int>());
  }

  // -------------------------------------------------------------- prices

  static const _sheets = 'https://sheets.googleapis.com/v4/spreadsheets';

  /// Symbols go into a spreadsheet formula, so only plain tickers are allowed.
  static final _symbol = RegExp(r'^[A-Za-z0-9.:&_^-]{1,30}$');

  static bool isValidSymbol(String s) => _symbol.hasMatch(s);

  /// Latest prices through GOOGLEFINANCE() in a sheet this app creates.
  /// Can lag the market by up to ~20 minutes. Unknown symbols are left out.
  Future<Map<String, double>> prices(List<String> symbols) async {
    final wanted = symbols.toSet().toList();
    for (final s in wanted) {
      if (!isValidSymbol(s)) throw ArgumentError('"$s" is not a valid ticker, use e.g. NSE:RELIANCE');
    }
    if (wanted.isEmpty) return {};

    final values = [
      for (final s in wanted) ["'$s", '=IFERROR(GOOGLEFINANCE("$s","price"),"")'],
    ];
    final range = 'A1:B${values.length}';
    Future<void> write(String id) => client.json('PUT', '$_sheets/$id/values/$range',
        query: {'valueInputOption': 'USER_ENTERED'}, body: {'values': values});

    var id = await Secrets.read(Secrets.pricesSheetId);
    if (id == null) {
      id = await _createSheet();
      await write(id);
    } else {
      try {
        await write(id);
      } on GoogleApiException catch (e) {
        if (e.statusCode != 404) rethrow; // 404: the user deleted the sheet
        id = await _createSheet();
        await write(id);
      }
    }

    // Google fills the formulas in a moment after they are written.
    var result = <String, double>{};
    for (var i = 0; i < 4; i++) {
      await Future<void>.delayed(const Duration(seconds: 2));
      final r = await client.get('$_sheets/$id/values/$range', {'valueRenderOption': 'UNFORMATTED_VALUE'});
      result = {
        for (final row in (r['values'] as List? ?? const []).cast<List>())
          if (row.length > 1 && row[1] is num && wanted.contains('${row[0]}'))
            '${row[0]}': (row[1] as num).toDouble(),
      };
      if (result.length == wanted.length) break;
    }
    return result;
  }

  Future<String> _createSheet() async {
    final r = await client.post(_sheets, {
      'properties': {'title': 'Ulearn prices (used by the app)'},
    });
    final id = '${r['spreadsheetId']}';
    await Secrets.write(Secrets.pricesSheetId, id);
    return id;
  }
}
