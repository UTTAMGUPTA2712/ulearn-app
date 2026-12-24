import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';

import '../db/database.dart';
import '../learning/learning_service.dart';

/// Feeds the home-screen widget (TodayWidget.kt). Best effort: never throws.
///
/// The widget's text is stored outside the encrypted database, because Android
/// draws it while the app is closed.
class TodayWidget {
  static Future<void> refresh(AppDatabase db) async {
    try {
      final due = await LearningService(db).due(limit: 100);
      final next = await (db.select(db.jobs)
            ..where((t) => t.enabled.equals(true) & t.nextRunAt.isNotNull() & t.kind.isIn(['reminder', 'nudge']))
            ..orderBy([(t) => OrderingTerm.asc(t.nextRunAt)])
            ..limit(1))
          .getSingleOrNull();
      final at = next?.nextRunAt;
      String two(int n) => n.toString().padLeft(2, '0');

      await HomeWidget.saveWidgetData<String>(
          'due', due.isEmpty ? 'No questions waiting' : '${due.length}${due.length == 100 ? '+' : ''} ${due.length == 1 ? 'question' : 'questions'} ready');
      await HomeWidget.saveWidgetData<String>('card', due.isEmpty ? 'All caught up!' : due.first.plainFront);
      await HomeWidget.saveWidgetData<String>(
          'next', at == null ? '' : 'Next: ${next!.title}, ${at.day}/${at.month} ${two(at.hour)}:${two(at.minute)}');
      await HomeWidget.updateWidget(androidName: 'TodayWidget');
    } catch (e) {
      debugPrint('widget refresh failed: $e');
    }
  }
}
