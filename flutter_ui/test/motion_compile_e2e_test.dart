import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/media/motion/motion_player.dart';
import 'package:flutter_ui/media/production_models.dart';
import 'package:flutter_ui/screens/motion_studio_screen.dart';

void main() {
  // The real Rust compiler feeding the Dart player: the starter script must
  // compile, and the player must read the same timeline the video export uses.
  test('starter script compiles through the core into a playable spec', () {
    if (!ParabolaBridge.isAvailable) return;
    final res = ParabolaBridge().compileMotionScript(kMotionStarterScript, jdNow: 2460000.0)!;
    expect(res['error'], isNull, reason: '${res['error']}');
    expect(res['warnings'], isEmpty);
    final spec = MotionSpec.fromJson((res['spec'] as Map).cast<String, dynamic>(), title: '${res['title']}');
    expect(spec.scriptDriven, isTrue);
    expect(spec.durationSec, 12.0);
    expect(spec.overlays.where((o) => o.kind == OverlayKind.tooltip), hasLength(3));
    // Sky holds still, then runs three weeks between 4 s and 9 s.
    expect(spec.jdAt(2), closeTo(spec.jdStartUt, 1e-9));
    expect(spec.jdAt(9) - spec.jdAt(4), closeTo(21, 1e-6));
  });

  test('compile errors come back with their line', () {
    if (!ParabolaBridge.isAvailable) return;
    final res = ParabolaBridge().compileMotionScript('title "x"\n1-2 tip Planet9', jdNow: 2460000.0)!;
    expect('${res['error']}', contains('line 2'));
  });
}
