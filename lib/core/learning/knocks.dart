import 'package:drift/drift.dart';

import '../db/database.dart';
import '../scheduler/scheduler.dart';

/// When questions arrive. Times are minutes after midnight.
class KnockPlan {
  const KnockPlan({this.every = 120, this.from = 10 * 60, this.to = 20 * 60});

  KnockPlan.of(Job job)
      : every = job.intervalMinutes,
        from = (job.intervalMinutes == null ? job.atMinuteOfDay : job.windowStartMinute) ?? 10 * 60,
        to = job.windowEndMinute ?? 20 * 60;

  /// Minutes between knocks, or null for once a day at [from].
  final int? every;
  final int from;
  final int to;

  /// What is wrong with it, or null.
  String? get problem => every != null && to <= from ? 'The end time must be after the start time' : null;
}

/// Questions sent as notifications: the `card_drop` jobs. The first one is what
/// the Today screen sets up; more can be added in Schedules.
class Knocks {
  Knocks(this.db, this.scheduler);

  final AppDatabase db;
  final Scheduler scheduler;

  static const kind = 'card_drop';

  SimpleSelectStatement<$JobsTable, Job> _all() => db.select(db.jobs)
    ..where((t) => t.kind.equals(kind))
    ..orderBy([(t) => OrderingTerm.asc(t.id)]);

  Stream<List<Job>> watch() => _all().watch();

  static DateTime? next(Iterable<Job> jobs) {
    final times = [for (final j in jobs) if (j.enabled) ?j.nextRunAt]..sort();
    return times.firstOrNull;
  }

  /// Sets the times and switches knocks on.
  Future<void> save(KnockPlan plan) async {
    if (plan.problem case final p?) throw ArgumentError(p);
    final times = JobsCompanion(
      atMinuteOfDay: Value(plan.every == null ? plan.from : null),
      intervalMinutes: Value(plan.every),
      windowStartMinute: Value(plan.every == null ? null : plan.from),
      windowEndMinute: Value(plan.every == null ? null : plan.to),
      nextRunAt: const Value(null),
    );
    final first = await (_all()..limit(1)).getSingleOrNull();
    if (first == null) {
      // An empty payload means: any topic the user is learning.
      await scheduler.addJob(times.copyWith(
          kind: const Value(kind), title: const Value('Questions'), payload: const Value('')));
      return;
    }
    await (db.update(db.jobs)..where((t) => t.id.equals(first.id))).write(times);
    await scheduler.setEnabled((await (_all()..limit(1)).getSingle()), true);
  }

  Future<void> turnOff() async {
    for (final job in await _all().get()) {
      await scheduler.setEnabled(job, false);
    }
  }
}
