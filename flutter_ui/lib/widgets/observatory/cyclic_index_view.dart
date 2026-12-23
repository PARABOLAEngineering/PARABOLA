import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../ffi_bridge.dart' show ParabolaBridge;
import '../../l10n/astro_names.dart';
import '../../l10n/parabola_l10n.dart';
import '../../theme.dart';
import '../../utils/astro_symbols.dart' show jdToUtcDateTime;
import '../../utils/civil_time.dart' show formatJdDay, formatMonthYear;

/// Loads the report: `at` for [jdUt], plus `series` when a range is given.
typedef CyclicIndexFetch = Future<Map<String, dynamic>> Function(
  double jdUt, {
  double? startJd,
  double? endJd,
  double? stepDays,
});

const double _year = 365.25;
const double _j2000 = 2451545.0;
const double _tableStart = 2378496.5; // 1 Jan 1800, 0h UT
const double _month = _year / 12;
// The highest the index can reach: five points spread as widely as possible.
const double _ceiling = 1080.0;
const List<int> _zoomYears = [300, 100, 40, 12];

double _nowJd() => DateTime.now().toUtc().millisecondsSinceEpoch / 86400000.0 + 2440587.5;

/// Barbault's planetary cyclic index over three centuries: a scrubbable,
/// zoomable line with labelled lows and highs, and the ten pair angles at
/// the chosen date.
class CyclicIndexView extends StatefulWidget {
  /// Where the cursor starts (the chart's moment).
  final double jdUt;
  final CyclicIndexFetch? fetch;

  const CyclicIndexView({super.key, required this.jdUt, this.fetch});

  @override
  State<CyclicIndexView> createState() => _CyclicIndexViewState();
}

class _Extremum {
  final double jd, value;
  final bool isMax;
  const _Extremum(this.jd, this.value, this.isMax);
}

class _CyclicIndexViewState extends State<CyclicIndexView> {
  List<double> _values = const [];
  double _start = 0, _step = 1;
  List<_Extremum> _extrema = const [];
  Map<String, dynamic>? _at;
  late double _cursor = widget.jdUt;
  int _zoom = 100;
  double _windowStart = 0;
  bool _failed = false;
  double _pinchStartYears = 100;
  double? _wantedAt;

  CyclicIndexFetch get _fetch =>
      widget.fetch ??
      (jd, {startJd, endJd, stepDays}) => ParabolaBridge()
          .getCyclicIndex(jdUt: jd, startJd: startJd, endJd: endJd, stepDays: stepDays);

  double get _end => _start + (_values.length - 1) * _step;
  double get _windowDays => math.min(_zoom * _year, _end - _start);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      // The core's ready-made monthly table: 1 Jan 1800, through 1 Jan 2100.
      // shortcut: other dates are computed live at ~2 ms a position, so the
      // chart stays on 1800-2100; widen it if the core ever gets faster.
      const end = _tableStart + 3600 * _month;
      final rep = await _fetch(_cursor.clamp(_tableStart, end), startJd: _tableStart, endJd: end, stepDays: _month);
      final s = (rep['series'] as Map).cast<String, dynamic>();
      if (!mounted) return;
      setState(() {
        _values = [for (final v in s['values'] as List) (v as num).toDouble()];
        _start = (s['startJd'] as num).toDouble();
        _step = (s['stepDays'] as num).toDouble();
        _extrema = [
          for (final e in (s['extrema'] as List).cast<Map>())
            _Extremum((e['jdUt'] as num).toDouble(), (e['value'] as num).toDouble(), e['isMax'] == true),
        ];
        _at = (rep['at'] as Map).cast<String, dynamic>();
        _cursor = _cursor.clamp(_start, _end);
        _centreOn(_cursor);
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _centreOn(double jd) {
    _windowStart = (jd - _windowDays / 2).clamp(_start, _end - _windowDays);
  }

  double _valueAt(double jd) {
    if (_values.isEmpty) return 0;
    final i = ((jd - _start) / _step).round().clamp(0, _values.length - 1);
    return _values[i];
  }

  void _moveCursor(double jd, {bool settle = false}) {
    setState(() {
      _cursor = jd.clamp(_start, _end);
      if (_cursor < _windowStart || _cursor > _windowStart + _windowDays) _centreOn(_cursor);
    });
    if (settle) _loadAt(_cursor);
  }

  Future<void> _loadAt(double jd) async {
    _wantedAt = jd;
    try {
      final rep = await _fetch(jd);
      if (!mounted || _wantedAt != jd) return;
      setState(() => _at = (rep['at'] as Map).cast<String, dynamic>());
    } catch (_) {}
  }

  void _setZoom(double years) {
    setState(() {
      _zoom = years.clamp(5.0, (_end - _start) / _year).round();
      _centreOn(_cursor);
    });
  }

  _Extremum? _before(double jd) {
    _Extremum? last;
    for (final e in _extrema) {
      if (e.jd > jd) break;
      last = e;
    }
    return last;
  }

  _Extremum? _next(double jd, bool isMax) {
    for (final e in _extrema) {
      if (e.jd > jd && e.isMax == isMax) return e;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final l = l10nOf(context);
    if (_failed) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l.cyclesUnavailable, style: TextStyle(color: AppTheme.text, fontSize: 13.5)),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: _load, child: Text(l.actionRetry)),
        ],
      );
    }
    if (_values.length < 2) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Row(children: [
          const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 12),
          Expanded(child: Text(l.cyclesLoading, style: TextStyle(color: AppTheme.textMuted))),
        ]),
      );
    }

    String year(double jd) => '${jdToUtcDateTime(jd).year}';
    String month(double jd) => formatMonthYear(jdToUtcDateTime(jd), context: context);
    String deg(double v) => v.round().toString();
    // The exact value once the cursor's own breakdown has arrived, else the nearest monthly sample.
    final value = _at?['jdUt'] == _cursor ? (_at!['value'] as num).toDouble() : _valueAt(_cursor);
    final valueText = '${deg(value)}°';
    final dateText = formatJdDay(_cursor, context: context);
    final prev = _before(_cursor);
    final nextLow = _next(_cursor, false), nextHigh = _next(_cursor, true);
    final upcoming = prev == null ? null : _next(_cursor, !prev.isMax);
    final trend = prev == null || upcoming == null
        ? null
        : prev.isMax
            ? l.cyclesFalling(year(prev.jd), year(upcoming.jd))
            : l.cyclesRising(year(prev.jd), year(upcoming.jd));
    final nextLowText = nextLow == null ? null : l.cyclesNextLow(month(nextLow.jd), deg(nextLow.value));
    final nextHighText = nextHigh == null ? null : l.cyclesNextHigh(month(nextHigh.jd), deg(nextHigh.value));
    final summary = [
      l.cyclesChartLabel(year(_windowStart), year(_windowStart + _windowDays)),
      l.cyclesValueSpoken(dateText, deg(value)),
      ?trend,
      ?nextLowText,
      ?nextHighText,
    ].join('. ');
    final muted = TextStyle(color: AppTheme.textMuted, fontSize: 12.5, height: 1.4);

    Widget jumpTo(_Extremum? e, String? text, Key key) => e == null
        ? const SizedBox.shrink()
        : TextButton(
            key: key,
            style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8), minimumSize: const Size(48, 44)),
            onPressed: () => _moveCursor(e.jd, settle: true),
            child: Text(text!, style: TextStyle(color: AppTheme.secondary, fontSize: 13)),
          );

    return Column(
      key: const Key('cyclic_index_view'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l.cyclesIntro, style: muted),
        const SizedBox(height: 14),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.end,
          spacing: 12,
          runSpacing: 4,
          children: [
            Text(valueText,
                key: const Key('cyclic_index_value'),
                style: TextStyle(color: AppTheme.text, fontSize: 34, fontWeight: FontWeight.w800, height: 1)),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(l.cyclesValueOn(dateText), style: TextStyle(color: AppTheme.text, fontSize: 13.5)),
                if (trend != null) Text(trend, style: muted),
              ],
            ),
          ],
        ),
        const SizedBox(height: 4),
        Wrap(children: [
          jumpTo(nextLow, nextLowText, const Key('cyclic_next_low')),
          jumpTo(nextHigh, nextHighText, const Key('cyclic_next_high')),
        ]),
        const SizedBox(height: 6),
        Semantics(
          label: summary,
          excludeSemantics: true,
          child: LayoutBuilder(builder: (context, box) {
            double jdAtX(double x) => _windowStart + (x / box.maxWidth).clamp(0.0, 1.0) * _windowDays;
            return GestureDetector(
              key: const Key('cyclic_index_chart'),
              onScaleStart: (_) => _pinchStartYears = _zoom.toDouble(),
              onScaleUpdate: (d) => d.pointerCount > 1
                  ? _setZoom(_pinchStartYears / d.scale)
                  : _moveCursor(jdAtX(d.localFocalPoint.dx)),
              onScaleEnd: (_) => _loadAt(_cursor),
              onTapUp: (d) => _moveCursor(jdAtX(d.localPosition.dx), settle: true),
              child: CustomPaint(
                size: Size(box.maxWidth, 230),
                painter: CyclicIndexPainter(
                  values: _values,
                  start: _start,
                  step: _step,
                  windowStart: _windowStart,
                  windowDays: _windowDays,
                  cursor: _cursor,
                  now: _nowJd(),
                  extrema: [for (final e in _extrema) (e.jd, e.value, e.isMax)],
                  line: AppTheme.primary,
                  low: AppTheme.secondary,
                  high: AppTheme.gold,
                  axis: AppTheme.textMuted,
                  text: AppTheme.text,
                ),
              ),
            );
          }),
        ),
        Slider(
          key: const Key('cyclic_index_slider'),
          value: _cursor,
          min: _start,
          max: _end,
          label: dateText,
          semanticFormatterCallback: (jd) => l.cyclesValueSpoken(formatJdDay(jd, context: context), deg(_valueAt(jd))),
          onChanged: _moveCursor,
          onChangeEnd: _loadAt,
        ),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final y in _zoomYears)
              ChoiceChip(
                key: Key('cyclic_zoom_$y'),
                label: Text(l.cyclesZoomYears(y)),
                selected: _zoom == y,
                onSelected: (_) => _setZoom(y.toDouble()),
              ),
            ActionChip(
              key: const Key('cyclic_today'),
              label: Text(l.cyclesToday),
              onPressed: () => _moveCursor(_nowJd(), settle: true),
            ),
          ],
        ),
        if (_at != null) ...[
          const SizedBox(height: 18),
          _PairBreakdown(at: _at!),
        ],
      ],
    );
  }
}

class _PairBreakdown extends StatelessWidget {
  final Map<String, dynamic> at;
  const _PairBreakdown({required this.at});

  @override
  Widget build(BuildContext context) {
    final l = l10nOf(context);
    final pairs = (at['pairs'] as List? ?? const []).cast<Map>();
    final span = (at['span'] as num?)?.toDouble();
    return Column(
      key: const Key('cyclic_pairs'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(l.cyclesPairsHeader(formatJdDay((at['jdUt'] as num).toDouble(), context: context)),
              style: TextStyle(color: AppTheme.text, fontSize: 14, fontWeight: FontWeight.w700)),
        ),
        if (span != null)
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 6),
            child: Text(l.cyclesSpan(span.round().toString()),
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5)),
          ),
        for (final p in pairs) _pairRow(context, p),
      ],
    );
  }

  Widget _pairRow(BuildContext context, Map p) {
    final l = l10nOf(context);
    final a = localizeAstroName(l, '${p['a']}'), b = localizeAstroName(l, '${p['b']}');
    final angle = (p['angle'] as num).toDouble();
    final phase = p['waxing'] == true ? l.cyclesWaxing : l.cyclesWaning;
    final angleText = '${angle.round()}° $phase';
    return MergeSemantics(
      child: Semantics(
        label: l.cyclesPairSpoken(a, b, angle.round().toString(), phase),
        excludeSemantics: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(children: [
            SizedBox(
              width: 150,
              child: Text('$a – $b', style: TextStyle(color: AppTheme.text, fontSize: 13)),
            ),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: angle / 180,
                  minHeight: 6,
                  color: AppTheme.primary,
                  backgroundColor: AppTheme.border,
                ),
              ),
            ),
            SizedBox(
              width: 112,
              child: Text(angleText,
                  textAlign: TextAlign.end, style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5)),
            ),
          ]),
        ),
      ),
    );
  }
}

/// The index line inside a time window, gridlines every 360°, lows and highs
/// marked with their year, today as a faint tick, and the cursor.
class CyclicIndexPainter extends CustomPainter {
  final List<double> values;
  final double start, step, windowStart, windowDays, cursor, now;
  final List<(double, double, bool)> extrema;
  final Color line, low, high, axis, text;

  CyclicIndexPainter({
    required this.values,
    required this.start,
    required this.step,
    required this.windowStart,
    required this.windowDays,
    required this.cursor,
    required this.now,
    required this.extrema,
    required this.line,
    required this.low,
    required this.high,
    required this.axis,
    required this.text,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2 || windowDays <= 0) return;
    const top = 18.0, bottom = 22.0, left = 34.0;
    final plotW = size.width - left, plotH = size.height - top - bottom;
    double x(double jd) => left + (jd - windowStart) / windowDays * plotW;
    double y(double v) => top + plotH * (1 - v / _ceiling);
    TextPainter label(String s, Color c, {double fs = 10, FontWeight w = FontWeight.w500}) =>
        TextPainter(text: TextSpan(text: s, style: TextStyle(color: c, fontSize: fs, fontWeight: w)), textDirection: TextDirection.ltr)
          ..layout();

    final grid = Paint()
      ..color = axis.withValues(alpha: 0.25)
      ..strokeWidth = 1;
    for (var v = 0.0; v <= _ceiling; v += 360) {
      canvas.drawLine(Offset(left, y(v)), Offset(size.width, y(v)), grid);
      final tp = label('${v.round()}°', axis);
      tp.paint(canvas, Offset(left - tp.width - 4, y(v) - tp.height / 2));
    }

    // Year ticks on round numbers that fit about six labels.
    final spanYears = windowDays / _year;
    final tick = [1, 2, 5, 10, 20, 25, 50, 100].firstWhere((t) => spanYears / t <= 6, orElse: () => 100);
    final y0 = jdToUtcDateTime(windowStart).year, y1 = jdToUtcDateTime(windowStart + windowDays).year;
    for (var yr = (y0 / tick).ceil() * tick; yr <= y1; yr += tick) {
      final jd = _j2000 + (yr - 2000) * _year;
      final tp = label('$yr', axis);
      tp.paint(canvas, Offset((x(jd) - tp.width / 2).clamp(left, size.width - tp.width), size.height - bottom + 6));
    }

    canvas.save();
    canvas.clipRect(Rect.fromLTRB(left, 0, size.width, size.height));
    if (now >= windowStart && now <= windowStart + windowDays) {
      canvas.drawLine(Offset(x(now), top), Offset(x(now), top + plotH), grid..color = axis.withValues(alpha: 0.4));
    }
    final i0 = ((windowStart - start) / step).floor().clamp(0, values.length - 1);
    final i1 = ((windowStart + windowDays - start) / step).ceil().clamp(0, values.length - 1);
    final path = Path();
    for (var i = i0; i <= i1; i++) {
      final p = Offset(x(start + i * step), y(values[i]));
      i == i0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
        path,
        Paint()
          ..color = line
          ..strokeWidth = 1.8
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round);

    // Turning points; labels only where they don't collide with the last one.
    var lastLabelRight = <bool, double>{true: -1e9, false: -1e9};
    for (final (jd, v, isMax) in extrema) {
      if (jd < windowStart || jd > windowStart + windowDays) continue;
      final c = isMax ? high : low;
      final p = Offset(x(jd), y(v));
      canvas.drawCircle(p, 3.5, Paint()..color = c);
      final tp = label('${jdToUtcDateTime(jd).year}', c, w: FontWeight.w700);
      final lx = p.dx - tp.width / 2;
      if (lx > lastLabelRight[isMax]! + 4) {
        tp.paint(canvas, Offset(lx, isMax ? p.dy - tp.height - 4 : p.dy + 5));
        lastLabelRight[isMax] = lx + tp.width;
      }
    }

    final cx = x(cursor);
    canvas.drawLine(Offset(cx, top), Offset(cx, top + plotH), Paint()..color = text.withValues(alpha: 0.6)..strokeWidth = 1.2);
    final i = ((cursor - start) / step).round().clamp(0, values.length - 1);
    canvas.drawCircle(Offset(cx, y(values[i])), 5, Paint()..color = text);
    canvas.drawCircle(Offset(cx, y(values[i])), 3, Paint()..color = line);
    canvas.restore();
  }

  @override
  bool shouldRepaint(CyclicIndexPainter old) =>
      old.cursor != cursor ||
      old.windowStart != windowStart ||
      old.windowDays != windowDays ||
      !identical(old.values, values) ||
      old.line != line;
}
