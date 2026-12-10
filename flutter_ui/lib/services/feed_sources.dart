import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../l10n/generated/app_localizations.dart';
import '../widgets/case/case_sheets_view.dart' show parseCsv;

/// Connected sources: a sheet can pull its rows from an outside address — a CSV
/// download (price history), an RSS or Atom feed (news, a blog, a podcast) or a
/// JSON API. Fetching only happens when the user connects or refreshes.

const kFeedFormats = {'csv': 'CSV table', 'rss': 'RSS / Atom feed', 'json': 'JSON'};

String feedFormatLabel(AppLocalizations l10n, String format) => switch (format) {
      'csv' => l10n.caseFeedFormatCsv,
      'rss' => l10n.caseFeedFormatRss,
      _ => kFeedFormats[format] ?? format,
    };

// Error messages thrown below; [localizeFeedMessage] turns them into the app language.
const _errScheme = 'Enter an address starting with https://';
const _errStatus = 'The source answered ';
const _errTooLarge = 'The source is larger than 20 MB';
const _errEmpty = 'The source is empty';
const _errNoItems = 'No items found: is this an RSS or Atom feed?';
const _errNoRecords = 'No list of records found in the JSON';

/// The user-facing text for an exception message from this file; other text (a JSON
/// parser message, an OS error) is returned unchanged.
String localizeFeedMessage(AppLocalizations l10n, String message) => switch (message) {
      _errScheme => l10n.caseFeedErrorScheme,
      _errTooLarge => l10n.caseFeedErrorTooLarge,
      _errEmpty => l10n.caseFeedErrorEmpty,
      _errNoItems => l10n.caseFeedErrorNoItems,
      _errNoRecords => l10n.caseFeedErrorNoRecords,
      _ when message.startsWith(_errStatus) => l10n.caseFeedErrorStatus(message.substring(_errStatus.length)),
      _ => message,
    };

/// Largest response read, so a wrong address can't fill memory.
const kMaxFeedBytes = 20 * 1024 * 1024;

class FeedTable {
  final List<String> columns;
  final List<List<String>> rows;
  const FeedTable(this.columns, this.rows);
}

/// Downloads [url] (http or https only) and returns its text.
Future<String> fetchFeedText(String url, {HttpClient? client}) async {
  final uri = Uri.tryParse(url.trim());
  if (uri == null || !(uri.scheme == 'https' || uri.scheme == 'http') || uri.host.isEmpty) {
    throw const FormatException(_errScheme);
  }
  final http = client ?? HttpClient();
  http.connectionTimeout = const Duration(seconds: 15);
  http.userAgent = 'PARABOLA';
  try {
    final req = await http.getUrl(uri);
    final res = await req.close().timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) {
      throw HttpException('$_errStatus${res.statusCode} ${res.reasonPhrase}', uri: uri);
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in res.timeout(const Duration(seconds: 60))) {
      bytes.add(chunk);
      if (bytes.length > kMaxFeedBytes) {
        throw const FormatException(_errTooLarge);
      }
    }
    return utf8.decode(bytes.takeBytes(), allowMalformed: true);
  } finally {
    if (client == null) http.close(force: true);
  }
}

/// Guesses the format from the text itself.
String detectFeedFormat(String text) {
  final t = text.trimLeft();
  if (t.startsWith('{') || t.startsWith('[')) return 'json';
  if (t.startsWith('<')) return 'rss';
  return 'csv';
}

FeedTable parseFeed(String text, String format) => switch (format) {
      'rss' => parseRssOrAtom(text),
      'json' => parseJsonTable(text),
      _ => _csvTable(text),
    };

FeedTable _csvTable(String text) {
  final t = parseCsv(text);
  if (t.isEmpty) throw const FormatException(_errEmpty);
  final width = t.map((r) => r.length).reduce((a, b) => a > b ? a : b);
  List<String> pad(List<String> r) => [...r, for (var i = r.length; i < width; i++) ''];
  return FeedTable(pad(t.first), [for (final r in t.skip(1)) if (r.any((c) => c.isNotEmpty)) pad(r)]);
}

// ---- RSS / Atom ------------------------------------------------------------

/// Items of an RSS 2.0, RSS 1.0 or Atom feed as Date, Title, Link, Summary rows,
/// newest first. Dates are written as ISO so the sheet can graph and overlay them.
// shortcut: tag-level parsing rather than a full XML parser; fine for feeds, upgrade if
// a feed with nested same-name elements shows up.
FeedTable parseRssOrAtom(String xml) {
  final items = RegExp(r'<(item|entry)\b[^>]*>([\s\S]*?)</\1>', caseSensitive: false).allMatches(xml);
  if (items.isEmpty) throw const FormatException(_errNoItems);
  String? field(String body, List<String> tags) {
    for (final tag in tags) {
      final m = RegExp('<$tag\\b[^>]*>([\\s\\S]*?)</$tag>', caseSensitive: false).firstMatch(body);
      if (m != null) return _xmlText(m.group(1)!);
    }
    return null;
  }

  final rows = <List<String>>[];
  for (final m in items) {
    final body = m.group(2)!;
    final rawDate = field(body, ['pubDate', 'published', 'updated', 'dc:date']) ?? '';
    final date = parseFeedDate(rawDate);
    var link = field(body, ['link']) ?? '';
    if (link.isEmpty) {
      link = RegExp(r'''<link\b[^>]*href=["']([^"']+)["']''', caseSensitive: false).firstMatch(body)?.group(1) ?? '';
    }
    var summary = field(body, ['description', 'summary', 'content']) ?? '';
    summary = summary.replaceAll(RegExp(r'<[^>]+>'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (summary.length > 400) summary = '${summary.substring(0, 400)}…';
    rows.add([
      date == null ? rawDate : _iso(date),
      field(body, ['title']) ?? '',
      _xmlText(link),
      summary,
    ]);
  }
  rows.sort((a, b) => b[0].compareTo(a[0]));
  return FeedTable(const ['Date', 'Title', 'Link', 'Summary'], rows);
}

String _xmlText(String s) {
  final cdata = RegExp(r'^\s*<!\[CDATA\[([\s\S]*?)\]\]>\s*$').firstMatch(s);
  final t = cdata != null ? cdata.group(1)! : s;
  return t
      .replaceAllMapped(RegExp(r'&#(x?)([0-9a-fA-F]+);'),
          (m) => String.fromCharCode(int.parse(m.group(2)!, radix: m.group(1)!.isEmpty ? 10 : 16)))
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&')
      .trim();
}

const _months = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];

/// ISO 8601 or RFC 822 ("Tue, 10 Jun 2003 04:00:00 +0200") to UTC.
DateTime? parseFeedDate(String s) {
  final iso = DateTime.tryParse(s.trim());
  if (iso != null) return iso.toUtc();
  final m = RegExp(r'(\d{1,2})\s+([A-Za-z]{3})[a-z]*\s+(\d{2,4})(?:\s+(\d{1,2}):(\d{2})(?::(\d{2}))?)?\s*([+-]\d{4}|[A-Za-z]+)?')
      .firstMatch(s);
  if (m == null) return null;
  final mon = _months.indexOf(m.group(2)!.toLowerCase());
  if (mon < 0) return null;
  var year = int.parse(m.group(3)!);
  if (year < 100) year += year < 70 ? 2000 : 1900;
  var t = DateTime.utc(year, mon + 1, int.parse(m.group(1)!), int.parse(m.group(4) ?? '0'),
      int.parse(m.group(5) ?? '0'), int.parse(m.group(6) ?? '0'));
  final zone = m.group(7) ?? 'GMT';
  final offsetMin = switch (zone.toUpperCase()) {
    'EST' => -300, 'EDT' => -240, 'CST' => -360, 'CDT' => -300,
    'MST' => -420, 'MDT' => -360, 'PST' => -480, 'PDT' => -420,
    _ when RegExp(r'^[+-]\d{4}$').hasMatch(zone) =>
      (zone.startsWith('-') ? -1 : 1) * (int.parse(zone.substring(1, 3)) * 60 + int.parse(zone.substring(3))),
    _ => 0,
  };
  t = t.subtract(Duration(minutes: offsetMin));
  return t;
}

String _iso(DateTime d) {
  String two(int v) => v.toString().padLeft(2, '0');
  final date = '${d.year.toString().padLeft(4, '0')}-${two(d.month)}-${two(d.day)}';
  return d.hour == 0 && d.minute == 0 ? date : '${date}T${two(d.hour)}:${two(d.minute)}';
}

// ---- JSON ------------------------------------------------------------------

/// A JSON array of objects (or the first such array inside an object) becomes one
/// row per element; an array of arrays (e.g. `[[timestampMs, price], …]`) becomes
/// numbered columns, with epoch timestamps turned into dates.
FeedTable parseJsonTable(String text) {
  final Object? root = jsonDecode(text);
  List<Object?>? list;
  if (root is List) {
    list = root;
  } else if (root is Map) {
    list = _firstList(root);
  }
  if (list == null || list.isEmpty) throw const FormatException(_errNoRecords);
  String cell(Object? v, {bool maybeTime = false}) {
    if (v is num && maybeTime && v > 1e11 && v < 1e14) {
      return _iso(DateTime.fromMillisecondsSinceEpoch(v.round(), isUtc: true));
    }
    if (v is num && maybeTime && v > 1e8 && v < 1e11) {
      return _iso(DateTime.fromMillisecondsSinceEpoch((v * 1000).round(), isUtc: true));
    }
    if (v == null) return '';
    if (v is Map || v is List) return jsonEncode(v);
    return '$v';
  }

  if (list.first is List) {
    final width = list.whereType<List>().map((r) => r.length).fold(0, (a, b) => a > b ? a : b);
    final cols = [for (var i = 0; i < width; i++) i == 0 ? 'Date' : 'Value ${i == 1 ? '' : i}'.trim()];
    return FeedTable(cols, [
      for (final r in list.whereType<List>())
        [for (var i = 0; i < width; i++) i < r.length ? cell(r[i], maybeTime: i == 0) : ''],
    ]);
  }
  final cols = <String>[];
  for (final o in list.whereType<Map>()) {
    for (final k in o.keys) {
      if (!cols.contains('$k')) cols.add('$k');
    }
  }
  bool timeKey(String k) => RegExp(r'time|date|timestamp|^t$', caseSensitive: false).hasMatch(k);
  return FeedTable(cols, [
    for (final o in list.whereType<Map>()) [for (final c in cols) cell(o[c], maybeTime: timeKey(c))],
  ]);
}

List<Object?>? _firstList(Map<Object?, Object?> m) {
  for (final v in m.values) {
    if (v is List && v.isNotEmpty && (v.first is Map || v.first is List)) return v;
  }
  for (final v in m.values) {
    if (v is Map) {
      final inner = _firstList(v);
      if (inner != null) return inner;
    }
  }
  return null;
}
