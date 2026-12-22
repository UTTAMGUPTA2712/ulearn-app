import 'package:flutter/services.dart';

/// Text and links shared from other apps (see MainActivity.kt).
class ShareIntake {
  static const _channel = MethodChannel('ulearn/share');

  /// Calls [onText] for the share that opened the app and for later ones.
  static void listen(void Function(String text) onText) {
    Future<void> take() async {
      final text = await _channel.invokeMethod<String>('take');
      if (text != null && text.isNotEmpty) onText(text);
    }

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'shared') await take();
    });
    take();
  }

  static void stop() => _channel.setMethodCallHandler(null);

  static Uri? firstLink(String text) {
    final m = RegExp(r'https?://[^\s<>"]+').firstMatch(text);
    return m == null ? null : Uri.tryParse(m[0]!.replaceAll(RegExp(r'[).,;!?]+$'), ''));
  }
}
