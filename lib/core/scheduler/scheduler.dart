import 'package:android_alarm_manager_plus/android_alarm_manager_plus.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';

import '../app_context.dart';
import '../db/database.dart';
import '../notifications/today_widget.dart';
import 'background.dart';
import 'job_runner.dart';

/// Owns the jobs table: computes next run times, claims due jobs, arms the
/// single exact alarm for whichever job is due next.
class Scheduler {
  Scheduler(this.db);

  final AppDatabase db;

  static const alarmId = 4242;

  /// One-off copies created by a notification's Snooze button. Hidden from the
  /// Schedules list and cleaned up a day after they fire.
  static const snoozeKind = 'snooze';
  static const minIntervalMinutes = 15;
  static const dayNames = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];

  // ---------------------------------------------------------------- timing

  static bool dayOn(int mask, int weekday) => (mask & (1 << (weekday - 1))) != 0;

  static int maskFor(Iterable<String> days) {
    var mask = 0;
    for (final d in days) {
      final key = d.trim().toLowerCase();
      if (key.length < 3) continue;
      final i = dayNames.indexOf(key.substring(0, 3));
      if (i >= 0) mask |= 1 << i;
    }
    return mask == 0 ? 127 : mask;
  }

  /// "HH:MM" → minutes after midnight.
  static int? parseHhMm(String? s) {
    if (s == null) return null;
    final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(s.trim());
    if (m == null) return null;
    final h = int.parse(m.group(1)!), min = int.parse(m.group(2)!);
    if (h > 23 || min > 59) return null;
    return h * 60 + min;
  }

  static String formatMinute(int m) =>
      '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';

  /// Next run strictly after [from], or null if the job doesn't repeat.
  static DateTime? computeNext(Job job, DateTime from) {
    final interval = job.intervalMinutes;
    if (interval != null && interval > 0) return _nextInterval(job, from, interval);

    final at = job.atMinuteOfDay;
    if (at != null) {
      for (var d = 0; d <= 7; d++) {
        final t = DateTime(from.year, from.month, from.day + d, at ~/ 60, at % 60);
        if (t.isAfter(from) && dayOn(job.daysMask, t.weekday)) return t;
      }
    }
    return null; // one-off
  }

  static DateTime? _nextInterval(Job job, DateTime from, int interval) {
    final ws = job.windowStartMinute ?? 0;
    final we = job.windowEndMinute ?? 24 * 60;
    var c = from.add(Duration(minutes: interval));
    for (var i = 0; i < 15; i++) {
      final m = c.hour * 60 + c.minute;
      if (dayOn(job.daysMask, c.weekday)) {
        if (m < ws) return DateTime(c.year, c.month, c.day, ws ~/ 60, ws % 60);
        if (m <= we) return c;
      }
      c = DateTime(c.year, c.month, c.day + 1, ws ~/ 60, ws % 60);
    }
    return null;
  }

  static String describe(Job job) {
    final days = job.daysMask == 127
        ? 'every day'
        : [for (var i = 0; i < 7; i++) if (dayOn(job.daysMask, i + 1)) dayNames[i]].join(', ');
    if (job.intervalMinutes != null) {
      final window = job.windowStartMinute == null
          ? ''
          : ' from ${formatMinute(job.windowStartMinute!)} to ${formatMinute(job.windowEndMinute ?? 1439)}';
      final minutes = job.intervalMinutes!;
      final every = minutes % 60 != 0
          ? '$minutes min'
          : minutes == 60
              ? 'hour'
              : '${minutes ~/ 60} hours';
      return 'every $every$window, $days';
    }
    if (job.atMinuteOfDay != null) return 'at ${formatMinute(job.atMinuteOfDay!)}, $days';
    return 'once';
  }

  // ------------------------------------------------------------- job CRUD

  Future<int> addJob(JobsCompanion companion) async {
    final id = await db.into(db.jobs).insert(companion);
    final job = await (db.select(db.jobs)..where((t) => t.id.equals(id))).getSingle();
    if (job.nextRunAt == null) {
      await (db.update(db.jobs)..where((t) => t.id.equals(id)))
          .write(JobsCompanion(nextRunAt: Value(computeNext(job, DateTime.now()))));
    }
    await armNext();
    return id;
  }

  Future<void> setEnabled(Job job, bool enabled) async {
    DateTime? next = job.nextRunAt;
    if (enabled && (next == null || next.isBefore(DateTime.now()))) {
      next = computeNext(job, DateTime.now());
    }
    await (db.update(db.jobs)..where((t) => t.id.equals(job.id)))
        .write(JobsCompanion(enabled: Value(enabled && next != null), nextRunAt: Value(next)));
    await armNext();
  }

  Future<void> deleteJob(int id) async {
    await (db.delete(db.jobs)..where((t) => t.id.equals(id))).go();
    await (db.delete(db.jobRuns)..where((t) => t.jobId.equals(id))).go();
    await (db.delete(db.watchStates)
          ..where((t) => t.key.equals('page:$id') | t.key.like('price:$id:%')))
        .go();
    await armNext();
  }

  /// After restoring an old backup: move repeating jobs to their next time and
  /// switch off one-off jobs whose time has passed, instead of firing them all.
  Future<void> skipMissed() async {
    final missed = await (db.select(db.jobs)
          ..where((t) => t.enabled.equals(true) & t.nextRunAt.isSmallerThanValue(DateTime.now())))
        .get();
    for (final job in missed) {
      await setEnabled(job, true);
    }
    await armNext();
  }

  // --------------------------------------------------------------- running

  /// Sets one exact alarm for the earliest due job.
  Future<void> armNext() async {
    await TodayWidget.refresh(db);
    final next = await (db.select(db.jobs)
          ..where((t) => t.enabled.equals(true) & t.nextRunAt.isNotNull())
          ..orderBy([(t) => OrderingTerm.asc(t.nextRunAt)])
          ..limit(1))
        .getSingleOrNull();
    try {
      if (next == null) {
        await AndroidAlarmManager.cancel(alarmId);
        return;
      }
      var at = next.nextRunAt!;
      final soon = DateTime.now().add(const Duration(seconds: 5));
      if (at.isBefore(soon)) at = soon;
      await AndroidAlarmManager.oneShotAt(
        at,
        alarmId,
        alarmCallback,
        exact: true,
        wakeup: true,
        allowWhileIdle: true,
        rescheduleOnReboot: true,
      );
    } catch (e) {
      debugPrint('armNext failed: $e');
    }
  }

  /// Runs every due job once. Each job is claimed with a conditional update
  /// so the alarm and the WorkManager safety net never run it twice.
  Future<int> runDue(AppContext? ctx) async {
    final now = DateTime.now();
    await (db.delete(db.jobs)
          ..where((t) =>
              t.kind.equals(snoozeKind) &
              t.enabled.equals(false) &
              t.lastRunAt.isSmallerThanValue(now.subtract(const Duration(days: 1)))))
        .go();
    final due = await (db.select(db.jobs)
          ..where((t) =>
              t.enabled.equals(true) &
              t.nextRunAt.isSmallerOrEqualValue(now.add(const Duration(seconds: 30)))))
        .get();

    var ran = 0;
    for (final job in due) {
      final next = computeNext(job, now);
      final claimed = await (db.update(db.jobs)
            ..where((t) => t.id.equals(job.id) & t.nextRunAt.equals(job.nextRunAt!)))
          .write(JobsCompanion(
        nextRunAt: Value(next),
        lastRunAt: Value(now),
        enabled: Value(next != null),
      ));
      if (claimed == 0) continue;
      await runJob(job, ctx);
      ran++;
    }
    return ran;
  }

  /// Runs one job now (also used by "Run now" in the UI) and records the run.
  Future<void> runJob(Job job, AppContext? ctx) async {
    final runId = await db
        .into(db.jobRuns)
        .insert(JobRunsCompanion.insert(jobId: job.id, status: 'running'));
    String status = 'ok';
    String output;
    try {
      output = await JobRunner(db, ctx).run(job);
    } catch (e) {
      status = 'error';
      output = '$e';
      debugPrint('job ${job.id} failed: $e');
    }
    await (db.update(db.jobRuns)..where((t) => t.id.equals(runId))).write(JobRunsCompanion(
      status: Value(status),
      output: Value(output),
      finishedAt: Value(DateTime.now()),
    ));
  }
}
