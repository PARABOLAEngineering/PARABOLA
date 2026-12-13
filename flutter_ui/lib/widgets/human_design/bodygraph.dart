import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../theme.dart';

/// Gates of each Human Design centre (facts of the system).
const Map<String, List<int>> kHdCentreGates = {
  'head': [64, 61, 63],
  'ajna': [47, 24, 4, 17, 43, 11],
  'throat': [62, 23, 56, 35, 12, 45, 33, 8, 31, 20, 16],
  'g': [7, 1, 13, 25, 46, 2, 15, 10],
  'heart': [21, 40, 26, 51],
  'sacral': [5, 14, 29, 59, 9, 3, 42, 27, 34],
  'solar_plexus': [6, 37, 22, 36, 30, 55, 49],
  'spleen': [48, 57, 44, 50, 32, 28, 18],
  'root': [53, 60, 52, 19, 39, 41, 58, 38, 54],
};

const Map<String, String> kHdCentreNames = {
  'head': 'Head',
  'ajna': 'Ajna',
  'throat': 'Throat',
  'g': 'G',
  'heart': 'Heart',
  'sacral': 'Sacral',
  'solar_plexus': 'Solar Plexus',
  'spleen': 'Spleen',
  'root': 'Root',
};

const List<(int, int)> kHdChannels = [
  (1, 8), (2, 14), (3, 60), (4, 63), (5, 15), (6, 59), (7, 31), (9, 52), //
  (10, 20), (10, 34), (10, 57), (11, 56), (12, 22), (13, 33), (16, 48),
  (17, 62), (18, 58), (19, 49), (20, 34), (20, 57), (21, 45), (23, 43),
  (24, 61), (25, 51), (26, 44), (27, 50), (28, 38), (29, 46), (30, 41),
  (32, 54), (34, 57), (35, 36), (37, 40), (39, 55), (42, 53), (47, 64),
];

String hdCentreOf(int gate) =>
    kHdCentreGates.entries.firstWhere((e) => e.value.contains(gate)).key;

/// Centre shape and position on a 1 × 1.3 canvas (classic layout).
enum _Shape { triangleUp, triangleDown, triangleLeft, triangleRight, square, diamond }

const Map<String, (Offset, double, _Shape)> _layout = {
  'head': (Offset(0.5, 0.1), 0.075, _Shape.triangleUp),
  'ajna': (Offset(0.5, 0.24), 0.075, _Shape.triangleDown),
  'throat': (Offset(0.5, 0.42), 0.07, _Shape.square),
  'g': (Offset(0.5, 0.62), 0.08, _Shape.diamond),
  'heart': (Offset(0.7, 0.71), 0.045, _Shape.triangleUp),
  'spleen': (Offset(0.13, 0.86), 0.075, _Shape.triangleRight),
  'solar_plexus': (Offset(0.87, 0.86), 0.075, _Shape.triangleLeft),
  'sacral': (Offset(0.5, 0.92), 0.07, _Shape.square),
  'root': (Offset(0.5, 1.18), 0.07, _Shape.square),
};

const double _aspect = 1.3;

/// Which moment activated a gate.
class HdGateActivation {
  const HdGateActivation({this.personality = false, this.design = false});
  final bool personality;
  final bool design;
  bool get any => personality || design;
}

Map<int, HdGateActivation> hdActivationsOf(Map<String, dynamic> chart) {
  final p = <int>{};
  final d = <int>{};
  for (final a in (chart['personality'] as List? ?? const [])) {
    if (a is Map && a['gate'] is num) p.add((a['gate'] as num).toInt());
  }
  for (final a in (chart['design'] as List? ?? const [])) {
    if (a is Map && a['gate'] is num) d.add((a['gate'] as num).toInt());
  }
  return {
    for (final g in {...p, ...d})
      g: HdGateActivation(personality: p.contains(g), design: d.contains(g)),
  };
}

String _joinGates(List<int> gates) {
  if (gates.length == 1) return '${gates.first}';
  return '${gates.sublist(0, gates.length - 1).join(', ')} and ${gates.last}';
}

/// The nine-centre diagram with one focusable, labelled node per centre and
/// per defined channel so screen readers and keyboards can walk it.
class Bodygraph extends StatelessWidget {
  const Bodygraph({super.key, required this.chart});

  final Map<String, dynamic> chart;

  @override
  Widget build(BuildContext context) {
    final defined = {
      for (final c in (chart['definedCenters'] as List? ?? const [])) c.toString(),
    };
    final acts = hdActivationsOf(chart);
    final channels = <(int, int)>[
      for (final c in (chart['definedChannels'] as List? ?? const []))
        if (c is List && c.length == 2)
          ((c[0] as num).toInt(), (c[1] as num).toInt()),
    ];
    return AspectRatio(
      aspectRatio: 1 / _aspect,
      child: LayoutBuilder(builder: (context, box) {
        final w = box.maxWidth;
        Offset at(String c) => _layout[c]!.$1 * w;
        return FocusTraversalGroup(
          child: Stack(children: [
            Positioned.fill(
              child: ExcludeSemantics(
                child: CustomPaint(
                  painter: _BodygraphPainter(
                    defined: defined,
                    activations: acts,
                    personalityColor: AppTheme.text,
                    designColor: AppTheme.primaryText,
                    idleColor: AppTheme.border,
                    definedFill: AppTheme.primary,
                    openFill: AppTheme.surface,
                    outline: AppTheme.text,
                  ),
                ),
              ),
            ),
            for (final c in _layout.keys)
              _node(
                center: at(c),
                size: _layout[c]!.$2 * w * 2.2,
                label: _centreLabel(c, defined.contains(c), acts),
              ),
            for (final ch in channels)
              _node(
                center: (at(hdCentreOf(ch.$1)) + at(hdCentreOf(ch.$2))) / 2,
                size: 28,
                label: 'Channel ${ch.$1} to ${ch.$2}, '
                    '${kHdCentreNames[hdCentreOf(ch.$1)]} to '
                    '${kHdCentreNames[hdCentreOf(ch.$2)]}, defined',
              ),
          ]),
        );
      }),
    );
  }

  static String _centreLabel(
      String c, bool isDefined, Map<int, HdGateActivation> acts) {
    final active = kHdCentreGates[c]!.where((g) => acts[g]?.any ?? false).toList()
      ..sort();
    final gates = active.isEmpty
        ? 'no active gates'
        : active.length == 1
            ? 'gate ${active.first} active'
            : 'gates ${_joinGates(active)} active';
    return '${kHdCentreNames[c]} centre, ${isDefined ? 'defined' : 'open'}, $gates';
  }

  Widget _node({required Offset center, required double size, required String label}) {
    return Positioned(
      left: center.dx - size / 2,
      top: center.dy - size / 2,
      width: size,
      height: size,
      child: _FocusRing(label: label),
    );
  }
}

class _FocusRing extends StatefulWidget {
  const _FocusRing({required this.label});
  final String label;

  @override
  State<_FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<_FocusRing> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      onFocusChange: (f) => setState(() => _focused = f),
      child: Semantics(
        container: true,
        label: widget.label,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: _focused
                ? Border.all(color: AppTheme.primaryText, width: 3)
                : null,
          ),
        ),
      ),
    );
  }
}

class _BodygraphPainter extends CustomPainter {
  _BodygraphPainter({
    required this.defined,
    required this.activations,
    required this.personalityColor,
    required this.designColor,
    required this.idleColor,
    required this.definedFill,
    required this.openFill,
    required this.outline,
  });

  final Set<String> defined;
  final Map<int, HdGateActivation> activations;
  final Color personalityColor, designColor, idleColor, definedFill, openFill, outline;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    Offset at(String c) => _layout[c]!.$1 * w;

    // Channels sharing a pair of centres are fanned out side by side.
    final perPair = <String, List<(int, int)>>{};
    for (final ch in kHdChannels) {
      final key = ([hdCentreOf(ch.$1), hdCentreOf(ch.$2)]..sort()).join('|');
      (perPair[key] ??= []).add(ch);
    }
    final stroke = w * 0.012;
    for (final group in perPair.values) {
      for (var i = 0; i < group.length; i++) {
        final (ga, gb) = group[i];
        final a = at(hdCentreOf(ga));
        final b = at(hdCentreOf(gb));
        final dir = b - a;
        final normal = Offset(-dir.dy, dir.dx) / dir.distance;
        final shift = normal * ((i - (group.length - 1) / 2) * stroke * 2.6);
        final mid = (a + b) / 2 + shift;
        _half(canvas, a + shift, mid, activations[ga], stroke, normal);
        _half(canvas, mid, b + shift, activations[gb], stroke, normal);
      }
    }

    for (final e in _layout.entries) {
      final (pos, r, shape) = e.value;
      final path = _shapePath(shape, pos * w, r * w);
      final isDefined = defined.contains(e.key);
      canvas.drawPath(path, Paint()..color = isDefined ? definedFill : openFill);
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = isDefined ? stroke * 0.9 : stroke * 0.6
          ..color = outline,
      );
    }
  }

  /// Half a channel: personality and design each take one side of the line
  /// when both moments hit the gate.
  void _half(Canvas canvas, Offset from, Offset to, HdGateActivation? act,
      double stroke, Offset normal) {
    final idle = Paint()
      ..color = idleColor
      ..strokeWidth = stroke * 0.45;
    if (act == null || !act.any) {
      canvas.drawLine(from, to, idle);
      return;
    }
    if (act.personality && act.design) {
      final off = normal * stroke * 0.5;
      canvas.drawLine(from + off, to + off,
          Paint()..color = personalityColor..strokeWidth = stroke);
      canvas.drawLine(from - off, to - off,
          Paint()..color = designColor..strokeWidth = stroke);
      return;
    }
    canvas.drawLine(from, to, Paint()
      ..color = act.personality ? personalityColor : designColor
      ..strokeWidth = stroke * 1.4);
  }

  Path _shapePath(_Shape s, Offset c, double r) {
    List<Offset> pts;
    switch (s) {
      case _Shape.square:
        pts = [c + Offset(-r, -r), c + Offset(r, -r), c + Offset(r, r), c + Offset(-r, r)];
      case _Shape.diamond:
        pts = [c + Offset(0, -r), c + Offset(r, 0), c + Offset(0, r), c + Offset(-r, 0)];
      case _Shape.triangleUp:
      case _Shape.triangleDown:
      case _Shape.triangleLeft:
      case _Shape.triangleRight:
        final rot = switch (s) {
          _Shape.triangleUp => -math.pi / 2,
          _Shape.triangleDown => math.pi / 2,
          _Shape.triangleLeft => math.pi,
          _ => 0.0,
        };
        pts = [
          for (var k = 0; k < 3; k++)
            c + Offset.fromDirection(rot + k * 2 * math.pi / 3, r * 1.2),
        ];
    }
    return Path()..addPolygon(pts, true);
  }

  @override
  bool shouldRepaint(_BodygraphPainter old) =>
      old.defined != defined ||
      old.activations != activations ||
      old.personalityColor != personalityColor ||
      old.designColor != designColor ||
      old.definedFill != definedFill ||
      old.openFill != openFill;
}
