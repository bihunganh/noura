import 'package:flutter/material.dart';

/// Keep the last two words of UI copy together without imposing line breaks
/// or changing the text read by assistive technology. Never use for inputs.
class NouraWrapText extends StatelessWidget {
  const NouraWrapText(
    this.text, {
    super.key,
    this.style,
    this.textAlign,
    this.softWrap,
  });

  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;
  final bool? softWrap;

  static String _wrapLine(String line) {
    final split = line.lastIndexOf(' ');
    if (split <= 0 || split == line.length - 1) return line;
    final start = line.lastIndexOf(' ', split - 1) + 1;
    // Addresses and long identifiers need their full available width.
    if (start == 0 || line.indexOf('@', start) != -1) return line;
    return line.replaceRange(split, split + 1, '\u00a0');
  }

  @override
  Widget build(BuildContext context) {
    final copy = text.contains('\n')
        ? text.split('\n').map(_wrapLine).join('\n')
        : _wrapLine(text);
    if (copy == text) {
      return Text(text, style: style, textAlign: textAlign, softWrap: softWrap);
    }
    return Text.rich(
      TextSpan(text: copy, semanticsLabel: text),
      style: style,
      textAlign: textAlign,
      softWrap: softWrap,
    );
  }
}
