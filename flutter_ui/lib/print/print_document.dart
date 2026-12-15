import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme.dart';
import 'pdf_writer.dart';

/// One piece of a printed document.
sealed class PrintBlock {
  const PrintBlock();
}

class PrintHeading extends PrintBlock {
  final String text;
  const PrintHeading(this.text);
}

class PrintText extends PrintBlock {
  final String text;
  final bool mono, muted;
  const PrintText(this.text, {this.mono = false, this.muted = false});
}

/// Label/value pairs, set in as many columns as fit.
class PrintFacts extends PrintBlock {
  final List<(String, String)> facts;
  const PrintFacts(this.facts);
}

/// A table; its header repeats on every page it runs onto.
class PrintTable extends PrintBlock {
  final List<String> columns;
  final List<List<String>> rows;

  /// Rows to set in bold (e.g. the parent periods of a timeline).
  final Set<int> boldRows;
  const PrintTable(this.columns, this.rows, {this.boldRows = const {}});
}

/// A drawing. [paint] runs with the paper palette active, so build painters
/// inside it rather than capturing one made with the screen's colours.
class PrintFigure extends PrintBlock {
  final double aspect;
  final void Function(Canvas canvas, Size size) paint;
  final String? caption;

  /// Spoken description, for the on-screen preview.
  final String label;

  /// Largest share of the page's height the drawing may take.
  final double maxHeight;
  const PrintFigure({
    required this.aspect,
    required this.paint,
    required this.label,
    this.caption,
    this.maxHeight = 1.0,
  });
}

/// A part of the document people can leave out.
class PrintSection {
  final String label;
  final List<PrintBlock> blocks;
  final bool included;
  final bool startsPage;
  const PrintSection(this.label, this.blocks, {this.included = true, this.startsPage = false});
}

class PrintJob {
  final String title;
  final String subtitle;
  final List<PrintSection> sections;
  final bool landscape;
  const PrintJob({
    required this.title,
    this.subtitle = '',
    required this.sections,
    this.landscape = false,
  });

  /// A safe file name (without extension) made from the title.
  String get fileName {
    final s = title.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    return s.isEmpty ? 'PARABOLA' : (s.length > 80 ? s.substring(0, 80).trim() : s);
  }
}

enum PrintPaper {
  a4('A4', 595.28, 841.89),
  letter('Letter', 612, 792),
  legal('Legal', 612, 1008),
  a3('A3', 841.89, 1190.55),
  tabloid('Tabloid', 792, 1224);

  final String label;
  final double width, height;
  const PrintPaper(this.label, this.width, this.height);

  /// North America and a few neighbours use Letter; everyone else uses A4.
  static PrintPaper forCountry(String? code) =>
      const {'US', 'CA', 'MX', 'CO', 'VE', 'CL', 'PH', 'GT', 'CR', 'PR', 'DO', 'PA', 'SV', 'NI'}
              .contains(code?.toUpperCase())
          ? letter
          : a4;
}

/// White page, black ink, colours dark enough to print, and dashed aspect lines
/// so they can still be told apart in black and white.
final ParabolaThemePalette kPaperPalette = kCupertinoDaylightPalette.copyWith(
  id: 'paper',
  background: Colors.white,
  appBarSurface: Colors.white,
  surface: Colors.white,
  surfaceHighlight: const Color(0xFFF1F1F4),
  text: Colors.black,
  textMuted: const Color(0xFF4A4A50),
  surfaceStyle: 'apple_frosted',
  useAspectDashPatterns: true,
);

const _ink = Color(0xFF000000);
const _muted = Color(0xFF4A4A50);
const _rule = Color(0xFFB9B9C0);
const _wash = Color(0xFFF1F1F4);
const double _margin = 40; // a little over half an inch: inside every printer's reach
const double _gap = 8;

class _Op {
  final Offset at;
  final void Function(Canvas canvas) paint;
  const _Op(this.at, this.paint);
}

class _Page {
  final ops = <_Op>[];
  final spoken = <String>[];
}

/// A [PrintJob] laid out on paper. One unit is one point (1/72 inch).
class PrintLayout {
  final PrintJob job;
  final Size pageSize;
  final TextDirection direction;
  final String Function(int page, int pages) footer;
  final _pages = <_Page>[];
  double _y = 0;

  PrintLayout({
    required this.job,
    required PrintPaper paper,
    required bool landscape,
    required this.footer,
    Set<int>? sections,
    this.direction = TextDirection.ltr,
  }) : pageSize = landscape ? Size(paper.height, paper.width) : Size(paper.width, paper.height) {
    _newPage();
    _title();
    var first = true;
    for (var i = 0; i < job.sections.length; i++) {
      final s = job.sections[i];
      if (sections != null ? !sections.contains(i) : !s.included) continue;
      if (s.blocks.isEmpty) continue;
      if (s.startsPage && !first) _newPage();
      first = false;
      for (final b in s.blocks) {
        _add(b);
      }
    }
  }

  int get pageCount => _pages.length;
  double get _w => pageSize.width - 2 * _margin;
  double get _bottom => pageSize.height - _margin - 16;
  bool get _rtl => direction == TextDirection.rtl;
  _Page get _page => _pages.last;

  /// What a screen reader says for a page of the preview.
  String spokenPage(int i) {
    final s = _pages[i].spoken.join('. ');
    return s.length > 1200 ? '${s.substring(0, 1200)}…' : s;
  }

  @visibleForTesting
  List<String> get wordsForTest => [
        for (final p in _pages) ...p.spoken.skip(identical(p, _pages.first) ? 1 : 0).expand((s) => s.trim().split(RegExp(r'\s+'))),
      ];

  void _newPage() {
    _pages.add(_Page());
    _y = _margin;
    if (_pages.length > 1) {
      final tp = _text(job.title, size: 8.5, color: _muted, maxLines: 1);
      _place(tp, 0, _y);
      _y += tp.height + 10;
    }
  }

  TextPainter _text(
    String text, {
    double size = 9.5,
    FontWeight weight = FontWeight.w400,
    Color color = _ink,
    bool mono = false,
    double? width,
    int? maxLines,
  }) =>
      TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            color: color,
            fontSize: size,
            fontWeight: weight,
            height: 1.28,
            fontFamily: mono ? 'IntelOneMono' : 'Inter',
            // The app's symbol font covers the planet and sign glyphs.
            fontFamilyFallback: const ['AstroSymbols'],
          ),
        ),
        textDirection: direction,
        maxLines: maxLines,
        ellipsis: maxLines == null ? null : '…',
      )..layout(maxWidth: width ?? _w);

  /// Places [tp] [x] points in from the start edge (the right one in RTL).
  void _place(TextPainter tp, double x, double y, {double? width}) {
    final left = _rtl ? pageSize.width - _margin - x - (width ?? tp.width) : _margin + x;
    final dx = _rtl && width != null ? width - tp.width : 0.0;
    _page.ops.add(_Op(Offset(left + dx, y), (c) => tp.paint(c, Offset.zero)));
  }

  void _line(double y, [Color color = _rule, double weight = 0.6]) {
    final w = _w;
    _page.ops.add(_Op(Offset(_margin, y),
        (c) => c.drawLine(Offset.zero, Offset(w, 0), Paint()..color = color..strokeWidth = weight)));
  }

  void _title() {
    final t = _text(job.title, size: 19, weight: FontWeight.w700, maxLines: 3);
    _place(t, 0, _y);
    _page.spoken.add(job.title);
    _y += t.height + 2;
    if (job.subtitle.isNotEmpty) {
      final s = _text(job.subtitle, size: 10, color: _muted);
      _place(s, 0, _y);
      _page.spoken.add(job.subtitle);
      _y += s.height + 4;
    }
    _y += 4;
    _line(_y, _ink, 0.9);
    _y += 10;
  }

  void _add(PrintBlock b) {
    switch (b) {
      case PrintHeading():
        final t = _text(b.text, size: 12.5, weight: FontWeight.w700);
        // Keep a heading with at least a few lines of what it introduces.
        if (_y + t.height + 48 > _bottom) _newPage();
        _y += 4;
        _place(t, 0, _y);
        _page.spoken.add(b.text);
        _y += t.height + 5;
      case PrintText():
        for (final para in b.text.replaceAll('\r', '').split('\n')) {
          if (para.trim().isEmpty) {
            _y += 6;
          } else {
            _paragraph(para, b);
          }
        }
        _y += _gap;
      case PrintFacts():
        _facts(b.facts);
      case PrintTable():
        _table(b);
      case PrintFigure():
        _figure(b);
    }
  }

  void _paragraph(String text, PrintText b) {
    var rest = text;
    while (rest.isNotEmpty) {
      final t = _text(rest, size: b.mono ? 8.5 : 9.5, color: b.muted ? _muted : _ink, mono: b.mono);
      if (_y + t.height <= _bottom) {
        _place(t, 0, _y);
        _page.spoken.add(rest);
        _y += t.height + 2;
        return;
      }
      var h = 0.0, fit = 0;
      for (final l in t.computeLineMetrics()) {
        if (_y + h + l.height > _bottom) break;
        h += l.height;
        fit++;
      }
      if (fit == 0) {
        _newPage();
        continue;
      }
      final cut = t.getLineBoundary(t.getPositionForOffset(Offset(1, h + 1))).start;
      if (cut <= 0 || cut >= rest.length) {
        _newPage();
        continue;
      }
      final head = _text(rest.substring(0, cut).trimRight(),
          size: b.mono ? 8.5 : 9.5, color: b.muted ? _muted : _ink, mono: b.mono);
      _place(head, 0, _y);
      _page.spoken.add(rest.substring(0, cut));
      rest = rest.substring(cut).trimLeft();
      _newPage();
    }
  }

  void _facts(List<(String, String)> facts) {
    if (facts.isEmpty) return;
    final cols = _w > 640 ? 3 : 2;
    final colW = (_w - 14 * (cols - 1)) / cols;
    for (var i = 0; i < facts.length; i += cols) {
      final cells = [
        for (final (label, value) in facts.skip(i).take(cols))
          (
            _text(label, size: 8, color: _muted, width: colW),
            _text(value, size: 9.5, weight: FontWeight.w600, width: colW),
            '$label: $value',
          ),
      ];
      final h = cells.map((c) => c.$1.height + c.$2.height).reduce(math.max);
      if (_y + h > _bottom) _newPage();
      for (var c = 0; c < cells.length; c++) {
        _place(cells[c].$1, c * (colW + 14), _y);
        _place(cells[c].$2, c * (colW + 14), _y + cells[c].$1.height);
        _page.spoken.add(cells[c].$3);
      }
      _y += h + 5;
    }
    _y += _gap - 2;
  }

  void _table(PrintTable t) {
    final n = t.columns.length;
    if (n == 0 || t.rows.isEmpty) return;
    // Too many columns to read: split into bands that each repeat the first one.
    final perBand = math.max(2, _w ~/ 46);
    if (n > perBand) {
      for (var from = 1; from < n; from += perBand - 1) {
        final pick = [0, for (var c = from; c < math.min(n, from + perBand - 1); c++) c];
        _table(PrintTable(
          [for (final c in pick) t.columns[c]],
          [for (final r in t.rows) [for (final c in pick) c < r.length ? r[c] : '']],
          boldRows: t.boldRows,
        ));
      }
      return;
    }
    const pad = 4.0;
    final size = n > 9 ? 7.0 : (n > 6 ? 8.0 : 8.8);
    TextPainter cell(String s, double w, {bool head = false, bool bold = false}) => _text(
          s,
          size: head ? size - 0.6 : size,
          weight: head ? FontWeight.w700 : (bold ? FontWeight.w700 : FontWeight.w400),
          color: head ? _muted : _ink,
          width: w,
          maxLines: 14,
        );

    // Natural widths (from the first rows), then shrink only the wide columns.
    final want = List<double>.generate(n, (c) {
      var w = cell(t.columns[c], double.infinity, head: true).width;
      for (final r in t.rows.take(150)) {
        if (c < r.length) w = math.max(w, cell(r[c], double.infinity, bold: true).width);
      }
      return w + 2 * pad + 1;
    });
    final widths = List<double>.filled(n, 0);
    var free = _w;
    var open = [for (var c = 0; c < n; c++) c]..sort((a, b) => want[a].compareTo(want[b]));
    while (open.isNotEmpty) {
      final c = open.first;
      widths[c] = math.min(want[c], free / open.length);
      free -= widths[c];
      open = open.sublist(1);
    }
    if (free > 0) {
      for (var c = 0; c < n; c++) {
        widths[c] += free / n;
      }
    }

    double rowH(List<TextPainter> cells) => cells.map((c) => c.height).reduce(math.max) + 2 * 2.4;
    void drawRow(List<TextPainter> cells, double h, {bool wash = false}) {
      if (wash) {
        final w = _w;
        _page.ops.add(_Op(Offset(_margin, _y),
            (c) => c.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = _wash)));
      }
      var x = 0.0;
      for (var c = 0; c < n; c++) {
        _place(cells[c], x + pad, _y + 2.4, width: widths[c] - 2 * pad);
        x += widths[c];
      }
      _y += h;
    }

    final head = [for (var c = 0; c < n; c++) cell(t.columns[c], widths[c] - 2 * pad, head: true)];
    final headH = rowH(head);
    void header() {
      drawRow(head, headH);
      _line(_y, _ink, 0.7);
    }

    if (_y + headH + 30 > _bottom) _newPage();
    header();
    for (var i = 0; i < t.rows.length; i++) {
      final r = t.rows[i];
      final cells = [
        for (var c = 0; c < n; c++)
          cell(c < r.length ? r[c] : '', widths[c] - 2 * pad, bold: t.boldRows.contains(i)),
      ];
      final h = rowH(cells);
      if (_y + h > _bottom) {
        _newPage();
        header();
      }
      drawRow(cells, h, wash: t.boldRows.isEmpty ? i.isOdd : t.boldRows.contains(i));
      _page.spoken.add(r.where((s) => s.isNotEmpty).join(', '));
    }
    _line(_y);
    _y += _gap + 2;
  }

  void _figure(PrintFigure f) {
    final cap = f.caption == null ? null : _text(f.caption!, size: 8.5, color: _muted);
    final capH = cap == null ? 0.0 : cap.height + 4;
    final full = _bottom - _margin - 20;
    Size fit(double maxH) {
      final w = math.min(_w, maxH * f.aspect);
      return Size(w, w / f.aspect);
    }

    var size = fit(full * f.maxHeight - capH);
    final left = _bottom - _y - capH;
    if (size.height > left) {
      // Shrink a little to stay on this page, otherwise start a new one.
      if (left >= size.height * 0.72) {
        size = fit(left);
      } else {
        _newPage();
        size = fit(math.min(full * f.maxHeight, _bottom - _y) - capH);
      }
    }
    _page.ops.add(_Op(Offset((pageSize.width - size.width) / 2, _y), (c) => f.paint(c, size)));
    _page.spoken.add(f.label);
    _y += size.height + 4;
    if (cap != null) {
      _page.ops.add(_Op(Offset((pageSize.width - cap.width) / 2, _y), (c) => cap.paint(c, Offset.zero)));
      _y += capH;
    }
    _y += _gap;
  }

  /// Draws page [i] (in points) on [canvas], in paper colours.
  void paintPage(Canvas canvas, int i) {
    AppThemeController.instance.withPaintPalette(kPaperPalette, () {
      canvas.drawRect(Offset.zero & pageSize, Paint()..color = Colors.white);
      for (final op in _pages[i].ops) {
        canvas.save();
        canvas.translate(op.at.dx, op.at.dy);
        op.paint(canvas);
        canvas.restore();
      }
      final foot = _text(footer(i + 1, pageCount), size: 7.5, color: _muted, maxLines: 1);
      foot.paint(canvas, Offset((pageSize.width - foot.width) / 2, pageSize.height - _margin + 2));
    });
  }

  /// Page [i] as pixels: 288 dpi, less for paper so large that the image would
  /// pass the 4096-pixel texture limit of older phones.
  Future<PdfPageImage> renderPage(int i, {bool gray = false}) async {
    final scale = math.min(4.0, 4000 / pageSize.longestSide);
    final w = (pageSize.width * scale).round(), h = (pageSize.height * scale).round();
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec)..scale(w / pageSize.width, h / pageSize.height);
    paintPage(canvas, i);
    final picture = rec.endRecording();
    final image = await picture.toImage(w, h);
    picture.dispose();
    final Uint8List rgba;
    try {
      rgba = (await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
    return compute(_pack, (rgba, w, h, gray));
  }

  /// The whole document as a PDF. Stops early and returns null once [cancelled]
  /// says so.
  Future<Uint8List?> toPdf({
    bool gray = false,
    String? language,
    void Function(int done)? onProgress,
    bool Function()? cancelled,
  }) async {
    final pages = <PdfPageImage>[];
    for (var i = 0; i < pageCount; i++) {
      if (cancelled?.call() == true) return null;
      pages.add(await renderPage(i, gray: gray));
      onProgress?.call(i + 1);
    }
    return writePdf(
      pages: pages,
      widthPt: pageSize.width,
      heightPt: pageSize.height,
      title: job.title,
      language: language,
    );
  }
}

PdfPageImage _pack((Uint8List, int, int, bool) a) =>
    PdfPageImage.fromRgba(a.$1, a.$2, a.$3, gray: a.$4);

/// [path] as dashes of [on] points with gaps of [off].
Path dashPath(Path path, double on, double off) {
  final out = Path();
  for (final m in path.computeMetrics()) {
    for (var d = 0.0; d < m.length; d += on + off) {
      out.addPath(m.extractPath(d, math.min(m.length, d + on)), Offset.zero);
    }
  }
  return out;
}
