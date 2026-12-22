import 'dart:async';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'notification_actions.dart';

/// Local notifications. Safe to call from background isolates after [init].
///
/// Payloads: `card:<id>` for flashcards, `job:<id>` for schedules.
/// Action buttons are handled in notification_actions.dart, even when the app is closed.
class Notifier {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  static const _channelId = 'ulearn_assistant';
  static const _channelName = 'Assistant';

  // Action ids
  static const cardAgain = 'card_again';
  static const cardGood = 'card_good';
  static const jobDone = 'job_done';
  static const jobSnooze = 'job_snooze';

  static final _taps = StreamController<String>.broadcast();

  /// Payloads of notifications the user tapped while the app was running.
  static Stream<String> get taps => _taps.stream;

  static Future<void> init() async {
    if (_ready) return;
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
      onDidReceiveNotificationResponse: _onResponse,
      onDidReceiveBackgroundNotificationResponse: notificationActionBackground,
    );
    _ready = true;
  }

  static void _onResponse(NotificationResponse response) {
    final action = response.actionId;
    if (action != null && action.isNotEmpty) {
      unawaited(handleNotificationAction(action, response.payload));
    } else if (response.payload != null) {
      _taps.add(response.payload!);
    }
  }

  /// Payload of the notification that launched the app, if any.
  static Future<String?> launchPayload() async {
    final details = await _plugin.getNotificationAppLaunchDetails();
    if (details == null || !details.didNotificationLaunchApp) return null;
    return details.notificationResponse?.payload;
  }

  /// Notification + exact-alarm permission prompts (Android 13+ / 14+).
  static Future<void> requestPermissions() async {
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await android?.requestNotificationsPermission();
    await android?.requestExactAlarmsPermission();
  }

  static AndroidNotificationAction action(String id, String label) =>
      AndroidNotificationAction(id, label, cancelNotification: true);

  static Future<void> show(
    int id,
    String title,
    String body, {
    String? payload,
    List<AndroidNotificationAction> actions = const [],
  }) async {
    await init();
    await _plugin.show(
      id: id & 0x7fffffff,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          _channelName,
          channelDescription: 'Reminders, nudges, news alerts and cards',
          importance: Importance.high,
          priority: Priority.high,
          styleInformation: BigTextStyleInformation(body),
          actions: actions,
        ),
      ),
      payload: payload,
    );
  }
}
