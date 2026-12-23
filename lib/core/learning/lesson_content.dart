import 'dart:convert';

/// A question to guess at before reading on.
class Guess {
  const Guess(this.question, this.options, this.answerIndex, this.reveal);

  final String question;
  final List<String> options;
  final int answerIndex;
  final String reveal;
}

class LessonStep {
  const LessonStep(this.text, [this.guess]);

  final String text;
  final Guess? guess;
}

/// A lesson as short steps. Saved as JSON; older lessons are one plain text.
class LessonContent {
  const LessonContent(this.steps);

  final List<LessonStep> steps;

  static LessonContent parse(String saved) {
    if (saved.startsWith('{')) {
      try {
        final steps = [
          for (final s in ((jsonDecode(saved) as Map)['steps'] as List).cast<Map>())
            if ('${s['text'] ?? ''}'.trim().isNotEmpty) LessonStep('${s['text']}'.trim(), _guess(s)),
        ];
        return LessonContent(steps);
      } catch (_) {
        // not a lesson in steps
      }
    }
    return LessonContent([LessonStep(saved)]);
  }

  /// Null if the step has no question, or one that can't be answered.
  static Guess? _guess(Map s) {
    final question = '${s['question'] ?? ''}'.trim();
    final options = [for (final o in (s['options'] as List? ?? const [])) '$o'];
    final answer = (s['answer_index'] as num?)?.toInt() ?? -1;
    if (question.isEmpty || options.length < 2 || answer < 0 || answer >= options.length) return null;
    return Guess(question, options, answer, '${s['reveal'] ?? ''}'.trim());
  }

  /// For reading aloud and for making flashcards.
  String get plainText => [
        for (final s in steps) ...[
          s.text,
          if (s.guess case final g?) '${g.question}\n${g.options[g.answerIndex]}. ${g.reveal}',
        ],
      ].join('\n\n');

  static const schema = {
    'type': 'OBJECT',
    'properties': {
      'steps': {
        'type': 'ARRAY',
        'items': {
          'type': 'OBJECT',
          'properties': {
            'text': {'type': 'STRING'},
            'question': {'type': 'STRING'},
            'options': {
              'type': 'ARRAY',
              'items': {'type': 'STRING'},
            },
            'answer_index': {'type': 'INTEGER', 'description': 'Counted from 0'},
            'reveal': {'type': 'STRING'},
          },
          'required': ['text'],
        },
      },
    },
    'required': ['steps'],
  };
}
