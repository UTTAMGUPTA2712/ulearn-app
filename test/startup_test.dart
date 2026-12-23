import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ulearn_app/core/secure/secrets.dart';
import 'package:ulearn_app/features/lock/app_lock.dart';

/// Uses the real storage plugin's channel, so failures arrive as on a phone.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  void storage(Future<Object?>? Function(MethodCall) handler) =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, handler);
  Future<Object?> broken(MethodCall _) async => throw PlatformException(code: 'x', message: 'Key mismatch');

  testWidgets('a storage failure is shown, stays locked, and can be retried', (t) async {
    storage(broken);
    await t.pumpWidget(const MaterialApp(home: AppLock(child: Text('private'))));
    await t.pump(const Duration(milliseconds: 50));
    expect(find.textContaining('Key mismatch'), findsOneWidget);

    await t.tap(find.text('Try again'));
    await t.pump(const Duration(milliseconds: 50));
    expect(find.text('Try again'), findsOneWidget);

    storage((_) async => null);
    await t.tap(find.text('Try again'));
    await t.pump(const Duration(milliseconds: 50));
    expect(find.text('Try again'), findsNothing);
    expect(find.text('Unlock'), findsNothing);
  });

  testWidgets('storage that never answers ends in an error', (t) async {
    storage((_) => Future.any([]));
    await t.pumpWidget(const MaterialApp(home: AppLock(child: Text('private'))));
    await t.pump(const Duration(seconds: 11));
    expect(find.text('Try again'), findsOneWidget);
  });

  test('the manifest declares what the plugins need', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    for (final name in ['ActionBroadcastReceiver', 'AlarmBroadcastReceiver', 'AlarmService']) {
      expect(manifest, contains(name));
    }
  });

  test('preparing never stops the app from starting', () async {
    storage(broken);
    await Secrets.prepare();
  });
}
