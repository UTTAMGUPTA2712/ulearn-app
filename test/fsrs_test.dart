import 'package:flutter_test/flutter_test.dart';
import 'package:ulearn_app/core/learning/fsrs.dart';
import 'package:ulearn_app/core/learning/learning_service.dart';

void main() {
  final fsrs = Fsrs();
  final t0 = DateTime(2026, 12, 8, 9);

  test('interval equals stability at 90% retention', () {
    expect(fsrs.nextIntervalDays(10), 10);
    expect(fsrs.nextIntervalDays(0.2), 1); // never below one day
    expect(fsrs.nextIntervalDays(10000), 365); // capped
  });

  test('new card: again/hard/good stay in learning with minute steps', () {
    const card = FsrsCard();
    final again = fsrs.review(card, Rating.again, t0);
    final good = fsrs.review(card, Rating.good, t0);
    expect(again.card.state, CardState.learning);
    expect(again.interval, const Duration(minutes: 1));
    expect(good.card.state, CardState.learning);
    expect(good.interval, const Duration(minutes: 10));
    expect(good.card.reps, 1);
  });

  test('new card: easy graduates straight to review (~2 weeks)', () {
    final easy = fsrs.review(const FsrsCard(), Rating.easy, t0);
    expect(easy.card.state, CardState.review);
    expect(easy.interval, const Duration(days: 14));
  });

  test('easier ratings never give shorter intervals', () {
    final learned = fsrs.review(const FsrsCard(), Rating.good, t0);
    final graduated = fsrs.review(learned.card, Rating.good, t0.add(const Duration(minutes: 10)));
    expect(graduated.card.state, CardState.review);
    final preview = fsrs.preview(graduated.card, graduated.due);
    expect(preview[Rating.hard]! <= preview[Rating.good]!, isTrue);
    expect(preview[Rating.good]! <= preview[Rating.easy]!, isTrue);
  });

  test('successful reviews grow the interval', () {
    var r = fsrs.review(const FsrsCard(), Rating.good, t0);
    r = fsrs.review(r.card, Rating.good, r.due);
    final first = r.interval;
    r = fsrs.review(r.card, Rating.good, r.due);
    expect(r.interval > first, isTrue);
    expect(r.card.state, CardState.review);
  });

  test('forgetting a review card lapses it into relearning with lower stability', () {
    var r = fsrs.review(const FsrsCard(), Rating.easy, t0);
    final before = r.card.stability;
    r = fsrs.review(r.card, Rating.again, r.due);
    expect(r.card.state, CardState.relearning);
    expect(r.card.lapses, 1);
    expect(r.card.stability < before, isTrue);
    expect(r.interval, const Duration(minutes: 10));
  });

  test('difficulty stays within 1..10', () {
    var r = fsrs.review(const FsrsCard(), Rating.again, t0);
    for (var i = 0; i < 20; i++) {
      r = fsrs.review(r.card, Rating.again, r.due);
    }
    expect(r.card.difficulty, inInclusiveRange(1, 10));
  });

  test('formatInterval', () {
    expect(Fsrs.formatInterval(const Duration(minutes: 10)), '10m');
    expect(Fsrs.formatInterval(const Duration(hours: 5)), '5h');
    expect(Fsrs.formatInterval(const Duration(days: 3)), '3d');
    expect(Fsrs.formatInterval(const Duration(days: 90)), '3mo');
  });

  test('streak counts consecutive days ending today or yesterday', () {
    final now = DateTime(2026, 12, 8, 20);
    expect(LearningService.computeStreak([], now), 0);
    expect(
      LearningService.computeStreak(
          [DateTime(2026, 12, 8, 7), DateTime(2026, 12, 7, 22), DateTime(2026, 12, 6, 9)], now),
      3,
    );
    // Nothing today yet, but yesterday counts: streak not broken until the day ends.
    expect(LearningService.computeStreak([DateTime(2026, 12, 7), DateTime(2026, 12, 6)], now), 2);
    expect(LearningService.computeStreak([DateTime(2026, 12, 5)], now), 0);
  });
}
