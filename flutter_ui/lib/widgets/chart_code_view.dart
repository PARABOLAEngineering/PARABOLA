import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../accessibility/astro_semantics.dart';
import '../ffi_bridge.dart';
import '../icons/parabola_icons.dart';
import '../services/platform_service.dart';
import '../theme.dart';

// Geometry in units of the code's radius; must match src/chart_code.rs.
const _discR = 0.30, _rayIn = 0.38, _rayStep = 0.075, _rayWidth = 0.045;

/// How a Chart Code is dressed. Colour never carries data, so every style
/// scans the same.
enum ChartCodeStyle { night, day, sticker }

/// Draws a Chart Code: 36 decan rays round the PARABOLA mark, the empty notch
/// at 9 o'clock (the Ascendant's place), counter-clockwise like the houses.
class ChartCodePainter extends CustomPainter {
  final List<int?> levels;
  final ChartCodeStyle style;
  const ChartCodePainter(this.levels, this.style);

  static const _night = [Color(0xFF8FA6FF), Color(0xFFAAA0FF), Color(0xFFD2BEDC), Color(0xFFF0D28C), Color(0xFFFFE945)];
  static const _day = [Color(0xFF00204C), Color(0xFF31446B), Color(0xFF5A506E), Color(0xFF8C5F28), Color(0xFFB07A00)];

  bool get _dark => style != ChartCodeStyle.day;

  Color _sweep(double t) {
    final stops = _dark ? _night : _day;
    final x = t.clamp(0.0, 1.0) * 4;
    final i = math.min(x.floor(), 3);
    return Color.lerp(stops[i], stops[i + 1], x - i)!;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2 * 0.92;
    final c = size.center(Offset.zero);
    final ray = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = _rayWidth * r;
    for (var k = 0; k < levels.length; k++) {
      final l = levels[k];
      if (l == null) continue;
      final a = (180 + 10.0 * k) * math.pi / 180;
      final dir = Offset(math.cos(a), -math.sin(a));
      ray.color = _sweep(k / 35);
      canvas.drawLine(c + dir * (_rayIn * r), c + dir * ((_rayIn + (l + 1) * _rayStep) * r), ray);
    }
    final fg = _dark ? const Color(0xFFFFE945) : const Color(0xFF00204C);
    final d = _discR * r;
    canvas.drawCircle(c, d, Paint()..color = fg);
    // The parabola mark, cut out of the disc.
    final path = Path();
    for (var i = 0; i <= 24; i++) {
      final t = -1 + i / 12;
      final p = Offset(c.dx + t * d * 0.62, c.dy + d * 0.45 - (1 - t * t) * d * 0.85);
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = d * 0.16
        ..color = style == ChartCodeStyle.sticker
            ? const Color(0xFF0B1020)
            : (_dark ? const Color(0xFF0B1020) : const Color(0xFFFBF8F1)),
    );
  }

  @override
  bool shouldRepaint(ChartCodePainter old) => old.style != style || !_same(old.levels, levels);

  static bool _same(List<int?> a, List<int?> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// The Chart Code for a saved chart ([caseId]/[chartId]) or for chart data
/// from [chartContext] (jdUt, lat, lon, hsys), with share actions.
class ChartCodePanel extends StatefulWidget {
  final String? caseId;
  final String? chartId;
  final Map<String, dynamic>? chartContext;
  final String title;
  const ChartCodePanel({super.key, this.caseId, this.chartId, this.chartContext, required this.title});

  @override
  State<ChartCodePanel> createState() => _ChartCodePanelState();
}

class _ChartCodePanelState extends State<ChartCodePanel> {
  final _boundary = GlobalKey();
  List<int?>? _levels;
  String? _svg;
  String? _error;
  ChartCodeStyle _style = ChartCodeStyle.night;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _encode();
  }

  void _encode() {
    final ctx = widget.chartContext;
    final cmd = <String, dynamic>{
      'EncodeChartCode': {
        'caption': widget.title,
        'dark': _style != ChartCodeStyle.day,
        if (ctx != null && ctx['jdUt'] is num)
          'data': {
            'jdUt': ctx['jdUt'],
            'timeKnown': ctx['timeKnown'] ?? true,
            'lat': ctx['hasLocation'] == false ? null : ctx['lat'],
            'lon': ctx['hasLocation'] == false ? null : ctx['lon'],
            'hsys': ctx['hsys'] ?? 'P',
          }
        else ...{'case_id': widget.caseId, 'chart_id': widget.chartId},
      },
    };
    try {
      final res = ParabolaBridge().dispatchIntent(cmd);
      final ok = res is Map ? res['ChartCode'] : null;
      if (ok is Map) {
        setState(() {
          _levels = [for (final l in (ok['code']['levels'] as List)) (l as num?)?.toInt()];
          _svg = ok['svg'] as String?;
          _error = null;
        });
      } else {
        final err = res is Map ? res['Error'] : null;
        final reason = err is Map ? err['reason'] as String? : null;
        setState(() => _error = reason ?? 'Could not make a Chart Code.');
      }
    } catch (e) {
      setState(() => _error = '$e');
    }
  }

  Future<File> _temp(String name) async => File('${Directory.systemTemp.path}/$name');

  String get _fileStem => widget.title.replaceAll(RegExp(r'[^\w\- ]'), '').trim().replaceAll(' ', '_');

  Future<void> _shareImage() async {
    setState(() => _busy = true);
    try {
      final boundary = _boundary.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: 4);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) return;
      final f = await _temp('${_fileStem.isEmpty ? 'chart' : _fileStem}_chart_code.png');
      await f.writeAsBytes(bytes.buffer.asUint8List());
      final ok = await ParabolaPlatformService.instance.shareFile(f.path,
          mimeType: 'image/png',
          title: 'Chart Code · ${widget.title}',
          text: 'Scan with PARABOLA to open ${widget.title}\'s chart.');
      if (mounted && !ok) announceForAccessibility(context, 'Saved the Chart Code to ${f.path}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _shareSvg() async {
    final svg = _svg;
    if (svg == null) return;
    final f = await _temp('${_fileStem.isEmpty ? 'chart' : _fileStem}_chart_code.svg');
    await f.writeAsString(svg);
    await ParabolaPlatformService.instance.shareFile(f.path, mimeType: 'image/svg+xml', title: 'Chart Code (SVG)');
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Text(_error!, style: TextStyle(color: AppTheme.error)),
      );
    }
    final levels = _levels;
    if (levels == null) return const Center(child: CircularProgressIndicator());
    final bg = switch (_style) {
      ChartCodeStyle.night => const Color(0xFF0B1020),
      ChartCodeStyle.day => const Color(0xFFFBF8F1),
      ChartCodeStyle.sticker => Colors.transparent,
    };
    final fg = _style == ChartCodeStyle.day ? const Color(0xFF00204C) : const Color(0xFFFFE945);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Semantics(
            image: true,
            label: 'Chart Code for ${widget.title}. Anyone can scan it with PARABOLA to open this chart.',
            child: RepaintBoundary(
              key: _boundary,
              child: Container(
                key: const Key('chart_code_card'),
                width: 260,
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(22)),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  SizedBox.square(
                    dimension: 228,
                    child: CustomPaint(key: const Key('chart_code_paint'), painter: ChartCodePainter(levels, _style)),
                  ),
                  const SizedBox(height: 8),
                  ExcludeSemantics(
                    child: Text(widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: fg, fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: 0.3)),
                  ),
                ]),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Center(
          child: SegmentedButton<ChartCodeStyle>(
            key: const Key('chart_code_style'),
            segments: const [
              ButtonSegment(value: ChartCodeStyle.night, label: Text('Night')),
              ButtonSegment(value: ChartCodeStyle.day, label: Text('Day')),
              ButtonSegment(value: ChartCodeStyle.sticker, label: Text('Sticker')),
            ],
            selected: {_style},
            onSelectionChanged: (s) {
              setState(() => _style = s.first);
              _encode();
            },
          ),
        ),
        const SizedBox(height: 12),
        Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 8, children: [
          FilledButton.icon(
            key: const Key('chart_code_share'),
            onPressed: _busy ? null : _shareImage,
            icon: const Icon(PIcons.ios_share_rounded, size: 18),
            label: const Text('Share image'),
          ),
          OutlinedButton.icon(
            key: const Key('chart_code_svg'),
            onPressed: _shareSvg,
            icon: const Icon(PIcons.download_done_rounded, size: 18),
            label: const Text('SVG for print'),
          ),
        ]),
        const SizedBox(height: 8),
        Text(
          'Scan it from the camera or a screenshot in PARABOLA. It holds the birth moment and place, '
          'never a name or notes.',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
        ),
      ],
    );
  }
}
