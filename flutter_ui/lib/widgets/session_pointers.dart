import 'package:flutter/material.dart';

import '../l10n/parabola_l10n.dart';
import '../services/collab_session.dart';
import '../theme.dart';

/// Over the shared wheel: everyone's pointer, and mine sent to them. Pointers
/// are fractions of the wheel's square, so they land on the same spot of the
/// chart whatever each person's window size. Does nothing outside a session.
class SessionPointers extends StatelessWidget {
  final Widget child;
  const SessionPointers({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final session = CollabSession.instance;
    return ListenableBuilder(
      listenable: session,
      child: child,
      builder: (context, child) {
        if (!session.active) return child!;
        return LayoutBuilder(builder: (context, box) {
          void send(Offset local) => session.sendPointer(
              Offset(local.dx / box.maxWidth, local.dy / box.maxHeight));
          final now = DateTime.now();
          final l = l10nOf(context);
          return MouseRegion(
            opaque: false,
            onHover: (e) => send(e.localPosition),
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerMove: (e) => send(e.localPosition),
              child: Stack(children: [
                child!,
                for (final p in session.pointers.values)
                  // Pointers fade after 5 s without moving.
                  if (now.difference(p.seen).inSeconds < 5)
                    Positioned(
                      left: p.at.dx * box.maxWidth - 6,
                      top: p.at.dy * box.maxHeight - 6,
                      child: IgnorePointer(
                        child: _Dot(name: p.name ?? l.sessHost),
                      ),
                    ),
              ]),
            ),
          );
        });
      },
    );
  }
}

class _Dot extends StatelessWidget {
  final String name;
  const _Dot({required this.name});

  @override
  Widget build(BuildContext context) {
    // A steady colour per person, from their name.
    final hue = (name.hashCode % 360).abs().toDouble();
    final c = HSLColor.fromAHSL(1, hue, 0.75, 0.6).toColor();
    return ExcludeSemantics(
      child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 1.5)),
        ),
        const SizedBox(width: 3),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
          decoration: BoxDecoration(color: c.withValues(alpha: 0.9), borderRadius: BorderRadius.circular(6)),
          child: Text(name, style: TextStyle(color: AppTheme.isDark ? Colors.black : Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
        ),
      ]),
    );
  }
}
