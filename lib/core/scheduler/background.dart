import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:workmanager/workmanager.dart';

import '../app_context.dart';
import '../db/database.dart';
import '../notifications/notifier.dart';
import 'scheduler.dart';

const kSafetyNetTask = 'ulearn.safetyNet';

/// Exact alarm fired by android_alarm_manager_plus (runs in its own isolate).
@pragma('vm:entry-point')
Future<void> alarmCallback() async {
  await runDueJobsInBackground();
}

/// WorkManager periodic task (every ~15 min): catches anything the alarm missed
/// (OEM battery killers, reboots, denied exact-alarm permission).
@pragma('vm:entry-point')
void workmanagerDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    await runDueJobsInBackground();
    return true;
  });
}

Future<void> runDueJobsInBackground() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  await Notifier.init();

  final db = AppDatabase.instance;
  final scheduler = Scheduler(db);
  try {
    // ctx is null until an API key is saved; plain reminders still run.
    final ctx = await AppContext.create(db);
    await scheduler.runDue(ctx);
  } catch (e) {
    debugPrint('background run failed: $e');
  } finally {
    await scheduler.armNext();
  }
}
