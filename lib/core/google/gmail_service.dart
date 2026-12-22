import 'dart:convert';

import 'google_client.dart';

/// Gmail for the signed-in user. Everything read from mail is untrusted text.
class GmailService {
  GmailService(this.client);

  final GoogleClient client;

  static const _base = 'https://gmail.googleapis.com/gmail/v1/users/me';

  /// Headers and snippets for a Gmail search such as `from:bank newer_than:7d`.
  Future<List<Map<String, dynamic>>> search(String query, {int max = 10}) async {
    final list = await client.get('$_base/messages', {'q': query, 'maxResults': max.clamp(1, 25)});
    final ids = [for (final m in (list['messages'] as List? ?? const [])) '${(m as Map)['id']}'];
    return Future.wait(ids.map((id) async {
      final m = await client.get('$_base/messages/$id', {
        'format': 'metadata',
        'metadataHeaders': ['From', 'Subject', 'Date'],
      });
      return _summary(m);
    }));
  }

  Future<Map<String, dynamic>> read(String id) async {
    final m = await client.get('$_base/messages/${Uri.encodeComponent(id)}', {'format': 'full'});
    final body = plainBody((m['payload'] as Map?) ?? const {});
    return {
      ..._summary(m),
      'to': header(m, 'To'),
      'body': body.length > 12000 ? '${body.substring(0, 12000)}…' : body,
    };
  }

  Map<String, dynamic> _summary(Map<String, dynamic> m) => {
        'id': m['id'],
        'from': header(m, 'From'),
        'subject': header(m, 'Subject'),
        'date': header(m, 'Date'),
        'snippet': m['snippet'],
        'labels': m['labelIds'],
      };

  /// Saves a draft; nothing is sent. With [replyTo] it joins that thread.
  Future<Map<String, dynamic>> draft(
      {required String to, required String subject, required String body, String? replyTo}) async {
    final r = await client.post(
        '$_base/drafts', {'message': await _message(to: to, subject: subject, body: body, replyTo: replyTo)});
    return {'draft_id': r['id'], 'status': 'saved in Gmail drafts, not sent'};
  }

  Future<Map<String, dynamic>> send(
      {required String to, required String subject, required String body, String? replyTo}) async {
    final r = await client.post(
        '$_base/messages/send', await _message(to: to, subject: subject, body: body, replyTo: replyTo));
    return {'sent_id': r['id']};
  }

  Future<Map<String, dynamic>> _message(
      {required String to, required String subject, required String body, String? replyTo}) async {
    String? threadId, messageId;
    if (replyTo != null && replyTo.isNotEmpty) {
      final original = await client.get('$_base/messages/${Uri.encodeComponent(replyTo)}', {
        'format': 'metadata',
        'metadataHeaders': ['Message-ID'],
      });
      threadId = original['threadId'] as String?;
      messageId = header(original, 'Message-ID');
    }
    return {
      'raw': encodeMime(to: to, subject: subject, body: body, inReplyTo: messageId),
      'threadId': ?threadId,
    };
  }

  /// Archive, star, mark read/unread: anything expressed as label changes.
  Future<void> modify(List<String> ids, {List<String> add = const [], List<String> remove = const []}) =>
      client.post('$_base/messages/batchModify', {
        'ids': ids,
        'addLabelIds': add,
        'removeLabelIds': remove,
      });

  /// Moves to Trash (recoverable for 30 days); never deletes permanently.
  Future<void> trash(String id) =>
      client.post('$_base/messages/${Uri.encodeComponent(id)}/trash', null);

  // ------------------------------------------------------------- parsing

  static String header(Map<String, dynamic> message, String name) {
    for (final h in ((message['payload'] as Map?)?['headers'] as List? ?? const []).cast<Map>()) {
      if ('${h['name']}'.toLowerCase() == name.toLowerCase()) return '${h['value']}';
    }
    return '';
  }

  /// Prefers text/plain anywhere in the message, else HTML with tags removed.
  static String plainBody(Map<dynamic, dynamic> payload) {
    String? find(Map<dynamic, dynamic> part, String mime) {
      final data = (part['body'] as Map?)?['data'];
      if (part['mimeType'] == mime && data is String) {
        return utf8.decode(base64Url.decode(base64Url.normalize(data)), allowMalformed: true);
      }
      for (final p in (part['parts'] as List? ?? const []).cast<Map>()) {
        final found = find(p, mime);
        if (found != null) return found;
      }
      return null;
    }

    return (find(payload, 'text/plain') ?? htmlToText(find(payload, 'text/html') ?? '')).trim();
  }

  static String encodeMime(
      {required String to, required String subject, required String body, String? inReplyTo}) {
    // A line break in a header value could add extra headers (e.g. a hidden Bcc).
    String clean(String s) => s.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();
    final reply = clean(inReplyTo ?? '');
    final lines = [
      'To: ${clean(to)}',
      'Subject: =?UTF-8?B?${base64.encode(utf8.encode(clean(subject)))}?=',
      if (reply.isNotEmpty) ...['In-Reply-To: $reply', 'References: $reply'],
      'MIME-Version: 1.0',
      'Content-Type: text/plain; charset=UTF-8',
      'Content-Transfer-Encoding: base64',
      '',
      base64.encode(utf8.encode(body)),
    ];
    return base64Url.encode(utf8.encode(lines.join('\r\n')));
  }
}

/// Readable text from HTML. Good enough for summaries and change detection.
String htmlToText(String html) {
  var s = html
      .replaceAll(RegExp(r'<!--[\s\S]*?-->'), ' ')
      .replaceAll(RegExp(r'<(script|style|noscript|svg|head)\b[\s\S]*?</\1\s*>', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'<(br|/p|/div|/li|/tr|/h[1-6])\b[^>]*>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]+>'), ' ');
  const named = {'nbsp': ' ', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'", 'amp': '&'};
  s = s.replaceAllMapped(RegExp(r'&(#x[0-9a-fA-F]+|#\d+|[a-zA-Z]+);'), (m) {
    final e = m[1]!;
    if (!e.startsWith('#')) return named[e.toLowerCase()] ?? m[0]!;
    final code = e[1] == 'x' ? int.tryParse(e.substring(2), radix: 16) : int.tryParse(e.substring(1));
    return code == null || code > 0x10ffff ? ' ' : String.fromCharCode(code);
  });
  return s
      .split('\n')
      .map((l) => l.replaceAll(RegExp(r'\s+'), ' ').trim())
      .where((l) => l.isNotEmpty)
      .join('\n');
}
