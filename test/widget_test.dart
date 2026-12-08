// Placeholder so `flutter create .` doesn't generate a default counter-app test.
// Real tests live in scheduler_test.dart.
import 'package:flutter_test/flutter_test.dart';
import 'package:ulearn_app/core/scheduler/scheduler.dart';

void main() {
  test('formatMinute', () {
    expect(Scheduler.formatMinute(555), '09:15');
  });
}
