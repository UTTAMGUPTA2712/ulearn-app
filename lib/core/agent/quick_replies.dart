/// Answers the user can tap instead of typing. The model puts them on the last
/// line of a message, as "OPTIONS: one | two | three".
({String text, List<String> options}) splitQuickReplies(String content) {
  final trimmed = content.trimRight();
  final start = trimmed.lastIndexOf('\n') + 1;
  final match = RegExp(r'^\W*OPTIONS\W*?:[\s*]*(.+)$').firstMatch(trimmed.substring(start));
  if (match == null) return (text: content, options: const []);
  final options = {
    for (final o in match.group(1)!.split('|'))
      if (o.replaceAll('*', '').trim() case final s when s.isNotEmpty) s,
  }.take(6).toList();
  final text = trimmed.substring(0, start).trimRight();
  return (text: text.isEmpty ? 'Pick one:' : text, options: options);
}
