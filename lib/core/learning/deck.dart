import 'dart:convert';

import 'learning_service.dart';

class DeckException implements Exception {
  DeckException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Trailing space and blank first lines are dropped; indentation is kept.
String? cleanCode(String? code) {
  final s = (code ?? '').replaceAll('\r\n', '\n').replaceFirst(RegExp(r'^([ \t]*\n)+'), '').trimRight();
  return s.isEmpty ? null : s;
}

/// A JSON file of cards. See decks/ for examples.
class Deck {
  Deck._(this.id, this.topic, this.cards);

  final String id;
  final String topic;

  /// By card ID, in file order.
  final Map<String, NewCard> cards;

  /// Checks everything before returning, so a bad file is refused as a whole.
  static Deck parse(String json) {
    final Object? data;
    try {
      data = jsonDecode(json);
    } on FormatException {
      throw DeckException('This is not a valid JSON file.');
    }
    if (data is! Map) throw DeckException('This is not a deck file.');

    String field(Map m, String key, String where) {
      final v = m[key];
      if (v is! String || v.trim().isEmpty) throw DeckException('$where: "$key" is missing or not text.');
      return v.trim();
    }

    String key(Map m, String name, String where) {
      final v = field(m, name, where);
      if (!RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(v)) {
        throw DeckException('$where: "$name" may only contain letters, digits, dots, dashes and underscores.');
      }
      return v;
    }

    final id = key(data, 'deck', 'Deck');
    final topic = field(data, 'topic', 'Deck');
    final list = data['cards'];
    if (list is! List || list.isEmpty) throw DeckException('The deck has no cards.');

    final cards = <String, NewCard>{};
    for (final (i, c) in list.indexed) {
      final where = 'Card ${i + 1}';
      if (c is! Map) throw DeckException('$where is not a card.');
      final cardId = key(c, 'id', where);
      if (cards.containsKey(cardId)) throw DeckException('$where: the ID "$cardId" is used twice.');
      final code = c['code'];
      if (code is! String?) throw DeckException('$where: "code" is not text.');
      cards[cardId] = NewCard(field(c, 'front', where), field(c, 'back', where), code: cleanCode(code));
    }
    return Deck._(id, topic, cards);
  }
}
