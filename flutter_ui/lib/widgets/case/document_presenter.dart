import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../../l10n/parabola_l10n.dart';
import '../../theme.dart';
import 'case_document_editor.dart';

/// Splits a document into slides on lines that are exactly `---`. Blank slides are dropped.
List<String> splitSlides(String text) {
  final slides = <String>[];
  var cur = <String>[];
  void flush() {
    final s = cur.join('\n').trim();
    if (s.isNotEmpty) slides.add(s);
    cur = [];
  }

  for (final line in text.split('\n')) {
    if (line.trimRight() == '---') {
      flush();
    } else {
      cur.add(line);
    }
  }
  flush();
  return slides;
}

/// Separates audience content from speaker notes (lines starting with `Note:`).
({String body, List<String> notes}) splitSpeakerNotes(String slide) {
  final body = <String>[], notes = <String>[];
  for (final line in slide.split('\n')) {
    if (line.trimLeft().startsWith('Note:')) {
      notes.add(line.trimLeft().substring(5).trim());
    } else {
      body.add(line);
    }
  }
  return (body: body.join('\n').trim(), notes: notes);
}

/// The slide's first heading, else its first non-empty line, for announcements.
String slideHeading(String body) {
  final lines = body.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty);
  final h = lines.where((l) => l.startsWith('#')).firstOrNull ?? lines.firstOrNull ?? '';
  return h.replaceFirst(RegExp(r'^#+\s*'), '').replaceAll(RegExp(r'[*`]'), '');
}

/// Lesson note ids of a course, in the order their `[[doc:<id>]]` lines appear.
List<String> courseLessonIds(String text) => [
      for (final l in text.split('\n'))
        if (kDocEmbed.firstMatch(l.trim()) case final m?) m[1]!,
    ];

/// Replaces each `[[doc:id]]` line with that document's content, one slide break apart.
String expandLessons(String text, List<Map<String, dynamic>> docs) => text.split('\n').map((l) {
      final m = kDocEmbed.firstMatch(l.trim());
      if (m == null) return l;
      final d = docs.where((d) => '${d['id']}' == m[1]).firstOrNull;
      return d == null ? l : '---\n# ${d['title'] ?? 'Lesson'}\n---\n${d['content'] ?? ''}\n---';
    }).join('\n');

String _esc(String s) =>
    s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');

String _inlineHtml(String s) => _esc(s)
    .replaceAllMapped(RegExp(r'\*\*(.+?)\*\*'), (m) => '<strong>${m[1]}</strong>')
    .replaceAllMapped(RegExp(r'\*(.+?)\*'), (m) => '<em>${m[1]}</em>')
    .replaceAllMapped(RegExp(r'`(.+?)`'), (m) => '<code>${m[1]}</code>');

/// One-line text summary of a chart embed (shared by HTML export and screen readers).
String chartSummary(String id, List<Map<String, dynamic>> charts, Map<String, Map<String, String>> facts) {
  final c = charts.where((c) => '${c['id']}' == id).firstOrNull;
  final f = facts[id] ?? const {};
  return [
    'Chart: ${c?['label'] ?? 'missing ($id)'}',
    for (final k in ['date', 'place', 'Sun sign', 'Moon sign', 'Ascendant sign'])
      if ((f[k] ?? '').isNotEmpty) k.endsWith('sign') ? '${k.replaceFirst(' sign', '')} ${f[k]}' : f[k]!,
  ].join(' · ');
}

/// A self-contained HTML page: inline CSS, one `<section>` per slide, speaker notes left
/// out, chart embeds as their text summary. `[[doc:id]]` lessons are expanded from [docs].
String exportDocumentHtml({
  required String title,
  required String text,
  List<Map<String, dynamic>> docs = const [],
  List<Map<String, dynamic>> charts = const [],
  Map<String, Map<String, String>> chartFacts = const {},
  List<Map<String, dynamic>> sheets = const [],
}) {
  final out = StringBuffer()
    ..writeln('<!DOCTYPE html><html lang="en"><head><meta charset="utf-8">')
    ..writeln('<meta name="viewport" content="width=device-width, initial-scale=1">')
    ..writeln('<title>${_esc(title)}</title><style>')
    ..writeln('body{font-family:system-ui,sans-serif;max-width:52rem;margin:0 auto;padding:2rem;'
        'line-height:1.6;color:#1b1b1f;background:#fff}'
        'section{border-bottom:1px solid #ccc;padding:1.5rem 0;min-height:40vh}'
        'blockquote{border-left:3px solid #555;margin:0;padding-left:1rem;font-style:italic}'
        '.chart{border:1px solid #ccc;border-radius:8px;padding:.75rem;margin:.5rem 0}'
        'table{border-collapse:collapse}td,th{border:1px solid #ccc;padding:.25rem .5rem}'
        '@media print{section{page-break-after:always;border:0}}')
    ..writeln('</style></head><body><main>')
    ..writeln('<h1>${_esc(title)}</h1>');
  final slides = splitSlides(expandLessons(text, docs));
  for (var i = 0; i < slides.length; i++) {
    out.writeln('<section aria-label="Slide ${i + 1} of ${slides.length}">');
    String? list;
    void closeList() {
      if (list != null) out.writeln('</$list>');
      list = null;
    }

    for (final raw in splitSpeakerNotes(slides[i]).body.split('\n')) {
      final line = raw.trimRight(), t = line.trim();
      final h = RegExp(r'^(#{1,3}) (.*)$').firstMatch(line);
      final li = RegExp(r'^\s*([-*]|\d+\.) (.*)$').firstMatch(line);
      final kind = li == null ? null : (RegExp(r'\d').hasMatch(li[1]!) ? 'ol' : 'ul');
      if (kind != list) closeList();
      if (t.isEmpty) continue;
      if (h != null) {
        final lv = h[1]!.length + 1;
        out.writeln('<h$lv>${_inlineHtml(h[2]!)}</h$lv>');
      } else if (kChartEmbed.firstMatch(t) case final m?) {
        out.writeln('<p class="chart">${_esc(chartSummary(m[1]!, charts, chartFacts))}</p>');
      } else if (kSheetEmbed.firstMatch(t) case final m?) {
        final s = sheets.where((s) => '${s['id']}' == m[1]).firstOrNull;
        if (s == null) {
          out.writeln('<p>Missing sheet (${_esc(m[1]!)})</p>');
        } else {
          out.writeln('<table><caption>${_esc('${s['title']}')}</caption><tr>'
              '${[for (final c in s['columns'] as List? ?? const []) '<th>${_esc('$c')}</th>'].join()}</tr>');
          for (final r in s['rows'] as List? ?? const []) {
            out.writeln('<tr>${[for (final c in r as List) '<td>${_esc('$c')}</td>'].join()}</tr>');
          }
          out.writeln('</table>');
        }
      } else if (kDocEmbed.firstMatch(t) case final m?) {
        out.writeln('<p>Lesson: ${_esc(m[1]!)}</p>');
      } else if (line.startsWith('> ')) {
        out.writeln('<blockquote>${_inlineHtml(line.substring(2))}</blockquote>');
      } else if (li != null) {
        if (list == null) out.writeln('<${list = kind}>');
        out.writeln('<li>${_inlineHtml(li[2]!)}</li>');
      } else {
        out.writeln('<p>${_inlineHtml(line)}</p>');
      }
    }
    closeList();
    out.writeln('</section>');
  }
  out.writeln('</main></body></html>');
  return out.toString();
}

/// Full-screen slide presenter for case documents, built to be screen-shared or recorded.
/// Wide windows (≥1100 px) get a presenter panel with speaker notes, a timer and the next slide.
class DocumentPresenter extends StatefulWidget {
  final String title;
  final List<String> slides;
  final List<Map<String, dynamic>> charts;
  final Map<String, Map<String, String>> chartFacts;
  final List<Map<String, dynamic>> sheets;

  const DocumentPresenter({
    super.key,
    required this.title,
    required this.slides,
    this.charts = const [],
    this.chartFacts = const {},
    this.sheets = const [],
  });

  static Future<void> open(
    BuildContext context, {
    required String title,
    required String text,
    List<Map<String, dynamic>> charts = const [],
    Map<String, Map<String, String>> chartFacts = const {},
    List<Map<String, dynamic>> sheets = const [],
  }) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => DocumentPresenter(
          title: title,
          slides: splitSlides(text),
          charts: charts,
          chartFacts: chartFacts,
          sheets: sheets,
        ),
      ));

  @override
  State<DocumentPresenter> createState() => _DocumentPresenterState();
}

class _DocumentPresenterState extends State<DocumentPresenter> {
  int _i = 0;
  bool _blank = false;
  final _watch = Stopwatch()..start();
  Timer? _tick;

  int get _n => widget.slides.length;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
    WidgetsBinding.instance.addPostFrameCallback((_) => _announce());
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  String _label(int i) =>
      l10nOf(context).casePresenterSlideLabel(i + 1, _n, slideHeading(splitSpeakerNotes(widget.slides[i]).body));

  void _announce() {
    if (!mounted || _n == 0) return;
    SemanticsService.sendAnnouncement(View.of(context), _label(_i), Directionality.of(context));
  }

  void _go(int to) {
    final t = to.clamp(0, _n == 0 ? 0 : _n - 1);
    if (t == _i) return;
    setState(() => _i = t);
    _announce();
  }

  void _toggleBlank() {
    setState(() => _blank = !_blank);
    if (_blank) {
      SemanticsService.sendAnnouncement(View.of(context), l10nOf(context).casePresenterScreenBlanked, Directionality.of(context));
    } else {
      _announce();
    }
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.arrowRight || k == LogicalKeyboardKey.space || k == LogicalKeyboardKey.pageDown) {
      _go(_i + 1);
    } else if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.pageUp) {
      _go(_i - 1);
    } else if (k == LogicalKeyboardKey.home) {
      _go(0);
    } else if (k == LogicalKeyboardKey.end) {
      _go(_n - 1);
    } else if (k == LogicalKeyboardKey.keyF && e is KeyDownEvent) {
      _toggleBlank();
    } else if (k == LogicalKeyboardKey.escape) {
      Navigator.of(context).maybePop();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  // Scales on top of the user's own text size so large-text settings still apply.
  Widget _slide(String body, {double scale = 1.6}) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(MediaQuery.textScalerOf(context).scale(scale)),
        ),
        child: MarkdownDocumentView(
          text: body,
          charts: widget.charts,
          chartFacts: widget.chartFacts,
          sheets: widget.sheets,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 1100;
    final l10n = l10nOf(context);
    final parts = _n == 0 ? null : splitSpeakerNotes(widget.slides[_i]);
    final stage = _blank
        ? Semantics(
            key: const Key('presenter_blank'),
            label: l10n.casePresenterBlankedLabel,
            child: const ColoredBox(color: Color(0xFF000000), child: SizedBox.expand()),
          )
        : Container(
            color: AppTheme.background,
            padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 32),
            child: parts == null
                ? Center(child: Text(l10n.casePresenterEmpty, style: TextStyle(color: AppTheme.textMuted)))
                : SingleChildScrollView(
                    key: ValueKey('presenter_slide_$_i'),
                    child: _slide(parts.body),
                  ),
          );
    final elapsed = _watch.elapsed;
    final clock = '${elapsed.inMinutes.toString().padLeft(2, '0')}:'
        '${(elapsed.inSeconds % 60).toString().padLeft(2, '0')}';
    final next = _i + 1 < _n ? splitSpeakerNotes(widget.slides[_i + 1]).body : null;
    final panel = Container(
      key: const Key('presenter_panel'),
      width: 360,
      color: AppTheme.surface,
      padding: const EdgeInsets.all(16),
      child: ListView(
        children: [
          Text(l10n.casePresenterElapsed(clock),
              key: const Key('presenter_timer'),
              style: TextStyle(color: AppTheme.text, fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          Semantics(header: true, child: Text(l10n.casePresenterSpeakerNotes, style: TextStyle(color: AppTheme.textMuted))),
          for (final n in parts?.notes ?? const <String>[])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(n, style: TextStyle(color: AppTheme.text, fontSize: 16, height: 1.4)),
            ),
          if (parts?.notes.isEmpty ?? true) Text(l10n.casePresenterNoNotes, style: TextStyle(color: AppTheme.textMuted)),
          const SizedBox(height: 16),
          Semantics(
            header: true,
            child: Text(next == null ? l10n.casePresenterLastSlide : l10n.casePresenterNextSlide(slideHeading(next)),
                style: TextStyle(color: AppTheme.textMuted)),
          ),
          if (next != null)
            Container(
              key: const Key('presenter_next'),
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(8),
              height: 220,
              decoration: BoxDecoration(
                color: AppTheme.background,
                border: Border.all(color: AppTheme.border),
                borderRadius: BorderRadius.circular(8),
              ),
              child: ExcludeSemantics(child: ClipRect(child: SingleChildScrollView(
                physics: const NeverScrollableScrollPhysics(),
                child: _slide(next, scale: 0.8),
              ))),
            ),
        ],
      ),
    );
    final bar = Material(
      color: AppTheme.surface,
      child: Row(
        children: [
          IconButton(
            tooltip: l10n.casePresenterExitTooltip,
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: Text(widget.title,
                overflow: TextOverflow.ellipsis, style: TextStyle(color: AppTheme.textMuted)),
          ),
          IconButton(
            tooltip: l10n.casePresenterPrevTooltip,
            icon: const Icon(Icons.chevron_left),
            onPressed: _i > 0 ? () => _go(_i - 1) : null,
          ),
          Text(_n == 0 ? '0 / 0' : '${_i + 1} / $_n',
              key: const Key('presenter_counter'), style: TextStyle(color: AppTheme.text)),
          IconButton(
            tooltip: l10n.casePresenterNextTooltip,
            icon: const Icon(Icons.chevron_right),
            onPressed: _i + 1 < _n ? () => _go(_i + 1) : null,
          ),
          IconButton(
            tooltip: _blank ? l10n.casePresenterShowTooltip : l10n.casePresenterBlankTooltip,
            icon: Icon(_blank ? Icons.visibility : Icons.visibility_off),
            onPressed: _toggleBlank,
          ),
        ],
      ),
    );
    return Focus(
      autofocus: true,
      skipTraversal: true, // holds the keys for the page; not a stop itself
      onKeyEvent: _onKey,
      child: Scaffold(
        backgroundColor: AppTheme.background,
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: SelectionArea(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [Expanded(child: stage), if (wide && !_blank) panel],
                  ),
                ),
              ),
              bar,
            ],
          ),
        ),
      ),
    );
  }
}
