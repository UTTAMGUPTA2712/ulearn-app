import 'package:android_alarm_manager_plus/android_alarm_manager_plus.dart';
import 'package:flutter/material.dart';
import 'package:workmanager/workmanager.dart';

import 'app.dart';
import 'core/notifications/notifier.dart';
import 'core/scheduler/background.dart';
import 'core/secure/secrets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Must finish before any background engine starts, see Secrets.prepare.
  await Secrets.prepare();
  await Notifier.init();
  await AndroidAlarmManager.initialize();

  // Safety net: every ~15 min, run anything the exact alarm missed.
  await Workmanager().initialize(workmanagerDispatcher);
  await Workmanager().registerPeriodicTask(
    kSafetyNetTask,
    kSafetyNetTask,
    frequency: const Duration(minutes: 15),
    // Without this the first run starts at once, alongside the app's own start.
    initialDelay: const Duration(minutes: 15),
  );

  runApp(const LearnKnockApp());
}
