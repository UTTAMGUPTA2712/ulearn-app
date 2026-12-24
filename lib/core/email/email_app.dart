import 'package:flutter/services.dart';

/// Opens a new email, already filled in, in the user's own email app. This app
/// never sends or reads email, so it needs no permission for it.
class EmailApp {
  static const _channel = MethodChannel('ulearn/email');

  /// Longer texts may be cut off or refused by email apps.
  static const maxBody = 8000;

  /// False if the phone has no email app.
  static Future<bool> compose({String to = '', required String subject, required String body}) async =>
      await _channel.invokeMethod<bool>('compose', '${mailto(to: to, subject: subject, body: body)}') ?? false;

  static Uri mailto({String to = '', required String subject, required String body}) {
    if (body.length > maxBody) throw ArgumentError('The email is too long, keep it under $maxBody characters');
    // Everything is escaped, so an address can't add hidden fields such as bcc.
    final address = to.split(',').map((a) => Uri.encodeComponent(a.trim())).where((a) => a.isNotEmpty).join(',');
    return Uri.parse('mailto:$address?subject=${Uri.encodeComponent(subject.trim())}'
        '&body=${Uri.encodeComponent(body.trim().replaceAll(RegExp(r'\r?\n'), '\r\n'))}');
  }
}
