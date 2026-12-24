import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'google_client.dart';

/// Calendar, Tasks and Drive backup for the signed-in user.
class GoogleServices {
  GoogleServices([GoogleClient? client]) : client = client ?? GoogleClient();

  final GoogleClient client;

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
}
