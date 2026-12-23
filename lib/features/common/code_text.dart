import 'package:flutter/material.dart';

const codeStyle = TextStyle(fontFamily: 'AtkinsonMono', fontFamilyFallback: ['monospace'], fontSize: 14, height: 1.5);

/// Left-aligned monospace code that scrolls sideways instead of wrapping.
class CodeBlock extends StatelessWidget {
  const CodeBlock(this.code, {super.key});

  final String code;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.all(12),
          child: Text(code, style: codeStyle, softWrap: false, textAlign: TextAlign.left),
        ),
      );
}

/// Text that may contain Markdown ``` blocks, which are shown as code.
class FencedText extends StatelessWidget {
  const FencedText(this.text, {super.key, this.style, this.textAlign});

  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;

  static final _fence = RegExp(r'```[^\n]*\n([\s\S]*?)(?:```|$)');

  @override
  Widget build(BuildContext context) {
    if (!text.contains(_fence)) return SelectableText(text, style: style, textAlign: textAlign);
    final parts = <Widget>[];
    void prose(String s) {
      if (s.trim().isNotEmpty) parts.add(SelectableText(s.trim(), style: style));
    }

    var at = 0;
    for (final m in _fence.allMatches(text)) {
      prose(text.substring(at, m.start));
      parts.add(CodeBlock(m[1]!.trimRight()));
      at = m.end;
    }
    prose(text.substring(at));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: parts);
  }
}
