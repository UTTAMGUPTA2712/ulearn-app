/// Readable text from HTML. Good enough for summaries and change detection.
String htmlToText(String html) {
  var s = html
      .replaceAll(RegExp(r'<!--[\s\S]*?-->'), ' ')
      .replaceAll(RegExp(r'<(script|style|noscript|svg|head)\b[\s\S]*?</\1\s*>', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'<(br|/p|/div|/li|/tr|/h[1-6])\b[^>]*>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]+>'), ' ');
  const named = {'nbsp': ' ', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'", 'amp': '&'};
  s = s.replaceAllMapped(RegExp(r'&(#x[0-9a-fA-F]+|#\d+|[a-zA-Z]+);'), (m) {
    final e = m[1]!;
    if (!e.startsWith('#')) return named[e.toLowerCase()] ?? m[0]!;
    final code = e[1] == 'x' ? int.tryParse(e.substring(2), radix: 16) : int.tryParse(e.substring(1));
    return code == null || code > 0x10ffff ? ' ' : String.fromCharCode(code);
  });
  return s
      .split('\n')
      .map((l) => l.replaceAll(RegExp(r'\s+'), ' ').trim())
      .where((l) => l.isNotEmpty)
      .join('\n');
}
