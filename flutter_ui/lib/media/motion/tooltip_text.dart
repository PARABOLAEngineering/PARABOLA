import '../../ffi_bridge.dart' show lonToZodiacDms;
import '../../screens/chart_wheel_painter.dart' show kAspectGlyphs;
import '../production_models.dart';

/// Text a tooltip bubble shows: a bold [headline] and a smaller [detail].
class TooltipText {
  final String headline;
  final String detail;
  const TooltipText(this.headline, [this.detail = '']);

  /// One line, glyphs spelled out, for screen-reader announcements.
  String get spoken {
    var s = detail.isEmpty ? headline : '$headline, $detail';
    s = s.replaceAll('℞', 'retrograde').replaceAll(' · ', ', ');
    kAspectGlyphs.forEach((name, g) {
      if (g.length == 1) s = s.replaceAll(' $g ', ' ${name.toLowerCase()} ');
    });
    return s;
  }

  @override
  String toString() => detail.isEmpty ? headline : '$headline · $detail';
}

const _kDefaultBodyFields = ['sign', 'degree', 'rx'];
const _kDefaultPairFields = ['aspect', 'orb'];

double _lon(Map<String, dynamic> p) =>
    ((p['lon'] ?? p['longitude'] ?? 0.0) as num).toDouble();

Map<String, dynamic>? _planet(List<Map<String, dynamic>> planets, String name) {
  final n = name.toLowerCase();
  for (final p in planets) {
    if ((p['name'] ?? '').toString().toLowerCase() == n) return p;
  }
  return null;
}

/// Tightest aspect between [a] and [b] (b null: tightest one involving [a]).
Map<String, dynamic>? _aspect(
  List<Map<String, dynamic>> aspects,
  String a,
  String? b,
) {
  Map<String, dynamic>? best;
  for (final asp in aspects) {
    final x = (asp['bodyA'] ?? '').toString().toLowerCase();
    final y = (asp['bodyB'] ?? '').toString().toLowerCase();
    final la = a.toLowerCase(), lb = b?.toLowerCase();
    final hit = lb == null
        ? (x == la || y == la)
        : ((x == la && y == lb) || (x == lb && y == la));
    if (!hit) continue;
    final orb = ((asp['orbDeg'] ?? 99) as num).abs();
    if (best == null || orb < ((best['orbDeg'] ?? 99) as num).abs()) best = asp;
  }
  return best;
}

String _glyphOf(Map<String, dynamic> asp) {
  final name = (asp['aspectName'] ?? '').toString();
  return kAspectGlyphs[name] ?? name;
}

String _orb(Map<String, dynamic> asp) =>
    'orb ${((asp['orbDeg'] ?? 0) as num).abs().toStringAsFixed(1)}°';

/// Builds what a tooltip says for this frame. Own [MediaOverlaySpec.text]
/// wins; otherwise the requested `fields` are read live from [planets] /
/// [aspects] (AnalyzedPlanet / AnalyzedAspect JSON), so a time-lapse stays true.
TooltipText resolveTooltipText(
  MediaOverlaySpec ov, {
  required List<Map<String, dynamic>> planets,
  required List<Map<String, dynamic>> aspects,
}) {
  if (ov.text.trim().isNotEmpty) return TooltipText(ov.text, ov.subtitle);
  final a = ov.anchor;
  if (a == null) return TooltipText(ov.subtitle);
  final b = ov.anchorB;

  if (b != null) {
    final fields = ov.fields.isEmpty ? _kDefaultPairFields : ov.fields;
    final asp = _aspect(aspects, a, b);
    final pa = _planet(planets, a), pb = _planet(planets, b);
    if (asp == null) {
      if (pa == null || pb == null) return TooltipText('$a – $b');
      var sep = (_lon(pa) - _lon(pb)).abs() % 360.0;
      if (sep > 180) sep = 360 - sep;
      return TooltipText('$a – $b', '${sep.toStringAsFixed(1)}° apart');
    }
    final head = fields.contains('aspect') || !fields.contains('orb')
        ? '$a ${_glyphOf(asp)} $b'
        : '$a – $b';
    return TooltipText(head, fields.contains('orb') ? _orb(asp) : '');
  }

  final p = _planet(planets, a);
  if (p == null) return TooltipText(a);
  final fields = ov.fields.isEmpty ? _kDefaultBodyFields : ov.fields;
  final z = lonToZodiacDms(_lon(p));
  final speed = ((p['speedLon'] ?? 0.0) as num).toDouble();
  final retro = p['isRetrograde'] == true || speed < 0;
  final parts = <String>[];

  final hasDeg = fields.contains('degree'), hasSign = fields.contains('sign');
  if (hasDeg || hasSign) {
    parts.add([if (hasDeg) '${z.deg}°', if (hasSign) z.signName].join(' '));
  }
  if (fields.contains('rx') && retro) {
    if (parts.isEmpty) {
      parts.add('℞');
    } else {
      parts.last = '${parts.last} ℞';
    }
  }
  final house = (p['house'] as num?)?.toInt() ?? 0;
  if (fields.contains('house') && house > 0) parts.add('House $house');
  if (fields.contains('speed')) {
    parts.add('${speed.toStringAsFixed(2)}°/day');
  }
  if (fields.contains('aspect') || fields.contains('orb')) {
    final asp = _aspect(aspects, a, null);
    if (asp != null) {
      final other =
          (asp['bodyA'] ?? '').toString().toLowerCase() == a.toLowerCase()
          ? asp['bodyB']
          : asp['bodyA'];
      if (fields.contains('aspect')) parts.add('${_glyphOf(asp)} $other');
      if (fields.contains('orb')) parts.add(_orb(asp));
    }
  }
  // Script names may be lower-case; show the core's spelling.
  return TooltipText((p['name'] ?? a).toString(), parts.join(' · '));
}
