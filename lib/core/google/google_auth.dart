import 'package:google_sign_in/google_sign_in.dart';

import '../secure/secrets.dart';

class GoogleAuthException implements Exception {
  GoogleAuthException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Access tokens for the user's own Google account.
///
/// Uses Android's authorization flow, which only needs an *Android* OAuth
/// client (package name + signing SHA-1) in the user's Cloud project: there is
/// no client id or secret in the app. Once granted, tokens can also be fetched
/// silently from background jobs.
class GoogleAuth {
  static const scopes = [
    'https://www.googleapis.com/auth/gmail.modify',
    'https://www.googleapis.com/auth/calendar.events',
    'https://www.googleapis.com/auth/tasks',
    // Only files this app created: the hidden backup and the prices sheet.
    'https://www.googleapis.com/auth/drive.appdata',
    'https://www.googleapis.com/auth/drive.file',
  ];

  static Future<void>? _init;

  static Future<GoogleSignInAuthorizationClient> _client() async {
    await (_init ??= GoogleSignIn.instance.initialize());
    return GoogleSignIn.instance.authorizationClient;
  }

  static Future<bool> isConnected() => Secrets.flag(Secrets.googleConnected);

  /// Shows Google's consent screen. Call from a button press.
  static Future<void> connect() async {
    try {
      await (await _client()).authorizeScopes(scopes);
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        throw GoogleAuthException('Google sign-in was cancelled. If you did not cancel it, check that '
            'the OAuth client in your Cloud project matches this app (see README, "Google setup").');
      }
      throw GoogleAuthException('Google sign-in failed: ${e.description ?? e.code.name}');
    }
    await Secrets.setFlag(Secrets.googleConnected, true);
  }

  /// Stops this app using the account. Access itself is revoked by the user at
  /// myaccount.google.com/permissions.
  static Future<void> disconnect() => Secrets.setFlag(Secrets.googleConnected, false);

  /// A token without any UI. Throws if the user must sign in again.
  static Future<String> token() async {
    if (!await isConnected()) {
      throw GoogleAuthException('Connect your Google account in Settings first.');
    }
    final authorization = await (await _client()).authorizationForScopes(scopes);
    if (authorization == null) {
      throw GoogleAuthException('Google access has expired. Reconnect it in Settings.');
    }
    return authorization.accessToken;
  }

  static Future<void> dropToken(String token) async =>
      (await _client()).clearAuthorizationToken(accessToken: token);
}
