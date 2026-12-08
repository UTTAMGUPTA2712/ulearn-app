import 'dart:ui';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../db/database.dart';
import '../learning/fsrs.dart';
import '../learning/learning_service.dart';
import '../scheduler/scheduler.dart';
import 'notifier.dart';

/// Called by flutter_local_notifications in a background isolate when an
/// action button is pressed while the app is not running.
@pragma('vm:entry-point')
void notificationActionBackground(NotificationResponse response) {
  final action = response.actionId;
  if (action == null || action.isEmpty) return;
  handleNotificationAction(action, response.payload);
}

const snoozeMinutes = 10;

Future<void> handleNotificationAction(String action, String? payload) async {
  try {
    WidgetsFlutterBinding.ensureInitialized();
    DartPluginRegistrant.ensureInitialized();

    final db = AppDatabase.instance;
    final id = int.tryParse((payload ?? '').split(':').last);
    if (id == null) return;

    switch (action) {
      case Notifier.cardAgain:
        await LearningService(db).review(id, Rating.again);
      case Notifier.cardGood:
        await LearningService(db).review(id, Rating.good);
      case Notifier.jobSnooze:
        final job = await (db.select(db.jobs)..where((t) => t.id.equals(id))).getSingleOrNull();
        if (job == null) return;
        await Scheduler(db).addJob(JobsCompanion.insert(
          kind: Scheduler.snoozeKind,
          title: job.title,
          payload: job.payload,
          nextRunAt: Value(DateTime.now().add(const Duration(minutes: snoozeMinutes))),
        ));
      case Notifier.jobDone:
        break; // notification is dismissed by cancelNotification: true
    }
  } catch (e) {
    debugPrint('notification action $action failed: $e');
  }
}
