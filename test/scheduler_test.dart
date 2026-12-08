import 'package:flutter_test/flutter_test.dart';
import 'package:ulearn_app/core/db/database.dart';
import 'package:ulearn_app/core/scheduler/job_runner.dart';
import 'package:ulearn_app/core/scheduler/scheduler.dart';

Job _job({
  int? at,
  int? interval,
  int days = 127,
  int? windowStart,
  int? windowEnd,
}) =>
    Job(
      id: 1,
      kind: 'reminder',
      title: 't',
      payload: 'p',
      atMinuteOfDay: at,
      intervalMinutes: interval,
      daysMask: days,
      windowStartMinute: windowStart,
      windowEndMinute: windowEnd,
      enabled: true,
      createdAt: DateTime(2026),
    );

void main() {
  // 2026-12-08 is a Tuesday, 2026-12-11 a Friday, 2026-12-14 a Monday.
  test('calendar sanity', () {
    expect(DateTime(2026, 12, 8).weekday, DateTime.tuesday);
    expect(DateTime(2026, 12, 11).weekday, DateTime.friday);
  });

  group('daily at a time', () {
    final nine = _job(at: 9 * 60);

    test('later today', () {
      expect(Scheduler.computeNext(nine, DateTime(2026, 12, 8, 8)), DateTime(2026, 12, 8, 9));
    });

    test('tomorrow once passed', () {
      expect(Scheduler.computeNext(nine, DateTime(2026, 12, 8, 10)), DateTime(2026, 12, 9, 9));
    });

    test('exactly at the time moves to next day', () {
      expect(Scheduler.computeNext(nine, DateTime(2026, 12, 8, 9)), DateTime(2026, 12, 9, 9));
    });

    test('weekdays only skips the weekend', () {
      final weekdays = _job(at: 9 * 60, days: Scheduler.maskFor(['mon', 'tue', 'wed', 'thu', 'fri']));
      expect(Scheduler.computeNext(weekdays, DateTime(2026, 12, 11, 10)), DateTime(2026, 12, 14, 9));
    });

    test('month rollover', () {
      expect(Scheduler.computeNext(nine, DateTime(2026, 12, 31, 10)), DateTime(2027, 1, 1, 9));
    });
  });

  group('interval with window', () {
    final market = _job(
      interval: 30,
      days: Scheduler.maskFor(['mon', 'tue', 'wed', 'thu', 'fri']),
      windowStart: 9 * 60 + 15,
      windowEnd: 15 * 60 + 30,
    );

    test('inside window adds interval', () {
      expect(Scheduler.computeNext(market, DateTime(2026, 12, 8, 10)), DateTime(2026, 12, 8, 10, 30));
    });

    test('before window jumps to window start', () {
      expect(Scheduler.computeNext(market, DateTime(2026, 12, 8, 7)), DateTime(2026, 12, 8, 9, 15));
    });

    test('after window jumps to next day start', () {
      expect(Scheduler.computeNext(market, DateTime(2026, 12, 8, 15, 20)), DateTime(2026, 12, 9, 9, 15));
    });

    test('friday evening jumps to monday', () {
      expect(Scheduler.computeNext(market, DateTime(2026, 12, 11, 16)), DateTime(2026, 12, 14, 9, 15));
    });
  });

  test('one-off jobs do not repeat', () {
    expect(Scheduler.computeNext(_job(), DateTime(2026, 12, 8)), isNull);
  });

  test('helpers', () {
    expect(Scheduler.parseHhMm('09:15'), 555);
    expect(Scheduler.parseHhMm('24:00'), isNull);
    expect(Scheduler.maskFor([]), 127);
    expect(Scheduler.maskFor(['Saturday', 'sun']), 0x60);
  });

  test('rss parser', () {
    const xml = '<rss><channel><item><title><![CDATA[Stock A &amp; B rally]]></title>'
        '<link>https://example.com/a</link></item><item><title>No link</title></item></channel></rss>';
    final items = JobRunner.parseRss(xml);
    expect(items, hasLength(1));
    expect(items.first.title, 'Stock A & B rally');
    expect(items.first.link, 'https://example.com/a');
  });
}
