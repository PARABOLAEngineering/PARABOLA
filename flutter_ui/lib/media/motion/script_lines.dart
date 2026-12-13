/// Script lines that Motion Studio's record mode writes into the editor.
library;

/// Seconds in script syntax: `4`, `1.5`, `1:05.5` (one decimal, m:ss past a minute).
String formatScriptTime(double sec) {
  final tenths = (sec.clamp(0.0, 1e7) * 10).round();
  final s = tenths / 10;
  String plain(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
  if (s < 60) return plain(s);
  final m = s ~/ 60;
  final rest = s - m * 60;
  final restStr = plain(rest);
  return '$m:${rest < 10 ? '0$restStr' : restStr}';
}

// shortcut: the script syntax has no escape for `"`; swap it for a typographic quote.
String _quote(String text) => '"${text.trim().replaceAll('"', '”')}"';

String _span(double start, double dur) =>
    '${formatScriptTime(start)}+${formatScriptTime(dur)}';

/// `1.5+3 tip Mercury sign,degree,rx` or `1.5+3 tip Venus "Don't text your ex"`.
String formatTipLine(
  double start,
  String body, {
  List<String> fields = const [],
  String? text,
  double durationSec = 3,
}) {
  final what = (text != null && text.trim().isNotEmpty)
      ? _quote(text)
      : fields.join(',');
  return '${_span(start, durationSec)} tip $body${what.isEmpty ? '' : ' $what'}';
}

/// `4+3 caption "Back up your files"`.
String formatCaptionLine(double start, String text, {double durationSec = 3}) =>
    '${_span(start, durationSec)} caption ${_quote(text)}';

/// Appends [line] to [source] on its own line.
String appendScriptLine(String source, String line) {
  if (source.isEmpty) return '$line\n';
  return source.endsWith('\n') ? '$source$line\n' : '$source\n$line\n';
}

/// Line number in a compiler error like `line 7: unknown command` (1-based).
int? errorLineNumber(String error) {
  final m = RegExp(r'line\s+(\d+)', caseSensitive: false).firstMatch(error);
  return m == null ? null : int.tryParse(m.group(1)!);
}
