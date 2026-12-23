import 'package:flutter_test/flutter_test.dart';
import 'package:ulearn_app/core/agent/quick_replies.dart';
import 'package:ulearn_app/core/google/google_services.dart';
import 'package:ulearn_app/core/suggestions.dart';

void main() {
  test('options match by word, best first', () {
    const all = ['React Native', 'Next.js', 'React', 'Learn React'];
    expect(matchOptions(all, 'rea'), ['React Native', 'React', 'Learn React']);
    expect(matchOptions(all, 'nat rea'), ['React Native']);
    expect(matchOptions(all, 'react'), all, reason: 'a finished choice shows the list again');
    expect(matchOptions(all, 'zzz'), isEmpty);
  });

  test('quick replies are split from the message', () {
    final r = splitQuickReplies('Ready?\n\nOPTIONS: Yes | No |  | Yes\n');
    expect(r.text, 'Ready?');
    expect(r.options, ['Yes', 'No']);
    expect(splitQuickReplies('Hi\n**OPTIONS:** A | B').options, ['A', 'B']);
    expect(splitQuickReplies('OPTIONS: A | B').text, 'Pick one:');
    const plain = 'You have two options: wait or go.';
    expect(splitQuickReplies(plain), (text: plain, options: const <String>[]));
  });

  test('every listed stock has a usable symbol', () {
    for (final s in stocks) {
      expect(GoogleServices.isValidSymbol(stockSymbol(s)), isTrue, reason: s);
    }
    expect(stockSymbol('nse:infy'), 'NSE:INFY');
    expect(stockQuery('Apple (NASDAQ:AAPL)'), 'Apple stock');
    expect(stockQuery('RBI repo rate'), 'RBI repo rate');
  });
}
