import 'dart:math' as math;

/// How well the user recalled a card.
enum Rating {
  again(1, 'Again'),
  hard(2, 'Hard'),
  good(3, 'Good'),
  easy(4, 'Easy');

  const Rating(this.value, this.label);

  final int value;
  final String label;

  static Rating fromValue(int v) => Rating.values.firstWhere((r) => r.value == v);
}

/// Card states, stored in study_cards.state.
abstract final class CardState {
  static const newCard = 0;
  static const learning = 1;
  static const review = 2;
  static const relearning = 3;
}

/// The memory state of one card, independent of the database row.
class FsrsCard {
  const FsrsCard({
    this.stability = 0,
    this.difficulty = 0,
    this.state = CardState.newCard,
    this.reps = 0,
    this.lapses = 0,
    this.lastReview,
  });

  /// Days until recall probability drops to 90%.
  final double stability;

  /// 1 (easy) .. 10 (hard).
  final double difficulty;
  final int state;
  final int reps;
  final int lapses;
  final DateTime? lastReview;
}

class FsrsResult {
  const FsrsResult(this.card, this.due, this.interval, this.elapsedDays);

  final FsrsCard card;
  final DateTime due;
  final Duration interval;
  final double elapsedDays;
}

/// Free Spaced Repetition Scheduler (FSRS v4.5 formulas, default weights),
/// the algorithm Anki uses. Short learning steps are simplified to fixed
/// minute intervals. Reference: https://github.com/open-spaced-repetition
class Fsrs {
  Fsrs({
    this.requestRetention = 0.9,
    this.maximumIntervalDays = 365,
    List<double>? weights,
  }) : w = weights ?? defaultWeights;

  final double requestRetention;
  final int maximumIntervalDays;
  final List<double> w;

  static const defaultWeights = [
    0.4872, 1.4003, 3.7145, 13.8206, 5.1618, 1.2298, 0.8975, 0.031, 1.6474, //
    0.1367, 1.0461, 2.1072, 0.0793, 0.3246, 1.587, 0.2272, 2.8755,
  ];

  static const _decay = -0.5;
  static const _factor = 19 / 81;

  /// Probability of recall after [elapsedDays] for stability [s].
  double retrievability(double elapsedDays, double s) =>
      math.pow(1 + _factor * elapsedDays / s, _decay).toDouble();

  int nextIntervalDays(double s) {
    final days = s / _factor * (math.pow(requestRetention, 1 / _decay) - 1);
    return days.round().clamp(1, maximumIntervalDays);
  }

  double _initStability(Rating r) => math.max(w[r.value - 1], 0.1);

  double _initDifficulty(Rating r) => (w[4] - (r.value - 3) * w[5]).clamp(1, 10).toDouble();

  double _nextDifficulty(double d, Rating r) {
    final next = d - w[6] * (r.value - 3);
    // Mean reversion towards the default difficulty keeps cards from getting stuck.
    return (w[7] * w[4] + (1 - w[7]) * next).clamp(1, 10).toDouble();
  }

  double _recallStability(double d, double s, double r, Rating rating) {
    final hardPenalty = rating == Rating.hard ? w[15] : 1.0;
    final easyBonus = rating == Rating.easy ? w[16] : 1.0;
    return s *
        (1 +
            math.exp(w[8]) *
                (11 - d) *
                math.pow(s, -w[9]) *
                (math.exp((1 - r) * w[10]) - 1) *
                hardPenalty *
                easyBonus);
  }

  double _forgetStability(double d, double s, double r) => math.min(
        s,
        w[11] * math.pow(d, -w[12]) * (math.pow(s + 1, w[13]) - 1) * math.exp((1 - r) * w[14]),
      );

  FsrsResult review(FsrsCard card, Rating rating, DateTime now) {
    final elapsed = card.lastReview == null
        ? 0.0
        : math.max(0.0, now.difference(card.lastReview!).inMinutes / 1440);
    double s;
    double d;
    int state;
    var lapses = card.lapses;
    Duration interval;

    switch (card.state) {
      case CardState.newCard:
        s = _initStability(rating);
        d = _initDifficulty(rating);
        (state, interval) = switch (rating) {
          Rating.again => (CardState.learning, const Duration(minutes: 1)),
          Rating.hard => (CardState.learning, const Duration(minutes: 5)),
          Rating.good => (CardState.learning, const Duration(minutes: 10)),
          Rating.easy => (CardState.review, Duration(days: nextIntervalDays(s))),
        };

      case CardState.learning:
      case CardState.relearning:
        s = card.stability;
        d = _nextDifficulty(card.difficulty, rating);
        (state, interval) = switch (rating) {
          Rating.again => (card.state, const Duration(minutes: 5)),
          Rating.hard => (card.state, const Duration(minutes: 10)),
          Rating.good => (CardState.review, Duration(days: nextIntervalDays(s))),
          Rating.easy => (CardState.review, Duration(days: nextIntervalDays(s) + 1)),
        };

      default: // review
        final r = retrievability(elapsed, card.stability);
        d = _nextDifficulty(card.difficulty, rating);
        if (rating == Rating.again) {
          s = _forgetStability(card.difficulty, card.stability, r);
          lapses++;
          state = CardState.relearning;
          interval = const Duration(minutes: 10);
        } else {
          s = _recallStability(card.difficulty, card.stability, r, rating);
          state = CardState.review;
          interval = Duration(days: nextIntervalDays(s));
        }
    }

    return FsrsResult(
      FsrsCard(
        stability: s,
        difficulty: d,
        state: state,
        reps: card.reps + 1,
        lapses: lapses,
        lastReview: now,
      ),
      now.add(interval),
      interval,
      elapsed,
    );
  }

  /// Interval each button would give, for labels like "Good · 3d".
  Map<Rating, Duration> preview(FsrsCard card, DateTime now) =>
      {for (final r in Rating.values) r: review(card, r, now).interval};

  static String formatInterval(Duration d) {
    if (d.inMinutes < 60) return '${d.inMinutes}m';
    if (d.inHours < 24) return '${d.inHours}h';
    if (d.inDays < 30) return '${d.inDays}d';
    if (d.inDays < 365) return '${(d.inDays / 30).round()}mo';
    return '${(d.inDays / 365).toStringAsFixed(1)}y';
  }
}
