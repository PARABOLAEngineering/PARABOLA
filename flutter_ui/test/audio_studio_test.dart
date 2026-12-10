import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/screens/audio_studio_screen.dart';
import 'package:flutter_ui/theme.dart';

/// 16-bit mono PCM WAV of a sine at [hz].
void writeSineWav(File f, {double seconds = 2, double hz = 220, int rate = 48000}) {
  final n = (seconds * rate).round();
  final b = BytesBuilder();
  void u32(int v) => b.add(Uint8List(4)..buffer.asByteData().setUint32(0, v, Endian.little));
  void u16(int v) => b.add(Uint8List(2)..buffer.asByteData().setUint16(0, v, Endian.little));
  b.add('RIFF'.codeUnits);
  u32(36 + n * 2);
  b.add('WAVEfmt '.codeUnits);
  u32(16);
  u16(1); // PCM
  u16(1); // mono
  u32(rate);
  u32(rate * 2);
  u16(2);
  u16(16);
  b.add('data'.codeUnits);
  u32(n * 2);
  final pcm = ByteData(n * 2);
  for (var i = 0; i < n; i++) {
    pcm.setInt16(i * 2, (math.sin(2 * math.pi * hz * i / rate) * 0.5 * 32767).round(), Endian.little);
  }
  b.add(pcm.buffer.asUint8List());
  f.writeAsBytesSync(b.toBytes());
}

AudioClipModel fileClip(String path, double start, double end, {double src = 10, double? overlay}) => AudioClipModel(
    id: newClipId(), label: path, path: path, startSec: start, endSec: end, sourceDurationSec: src, overlayAtSec: overlay);

void main() {
  group('cosmic octave', () {
    test('Earth solar day: 2^24 / 86400 s = 194.18 Hz', () {
      // Hand: 1/86400 = 1.1574e-5 Hz; ×2^23 = 97.09 (< 125), ×2^24 = 16777216/86400 = 194.1807.
      expect(cosmicOctaves(86400), 24);
      expect(cosmicHz(86400), closeTo(194.1807, 1e-3));
    });

    test('Venus sidereal orbit: 2^32 / (224.701 d) = 221.23 Hz', () {
      // Hand: 224.701 × 86400 = 19414166.4 s; 4294967296 / 19414166.4 = 221.2276.
      final venus = kPlanetaryTones.firstWhere((t) => t.name == 'Venus');
      expect(venus.octaves, 32);
      expect(venus.hz, closeTo(221.2276, 1e-3));
    });

    test('every planetary tone lands in 125–250 Hz', () {
      for (final t in kPlanetaryTones) {
        expect(t.hz, inInclusiveRange(125, 250), reason: t.name);
      }
    });
  });

  group('undo stack', () {
    test('undo, redo, and a new edit clears redo', () {
      final s = UndoStack<int>();
      expect(s.undo(0), isNull);
      s.record(0); // 0 -> 1
      s.record(1); // 1 -> 2
      expect(s.undo(2), 1);
      expect(s.undo(1), 0);
      expect(s.canUndo, isFalse);
      expect(s.redo(0), 1);
      s.record(1); // new edit from 1
      expect(s.canRedo, isFalse);
      expect(s.undo(5), 1);
    });

    test('keeps at most limit snapshots', () {
      final s = UndoStack<int>(limit: 3);
      for (var i = 0; i < 10; i++) {
        s.record(i);
      }
      expect([s.undo(10), s.undo(9), s.undo(8), s.undo(7)], [9, 8, 7, null]);
    });
  });

  group('split and trim', () {
    test('timeline starts follow the core: appended at the end, overlays at their time', () {
      final p = AudioProjectModel(clips: [
        fileClip('a', 0, 10),
        fileClip('bed', 0, 20, src: 30, overlay: 5),
        fileClip('b', 2, 6),
      ]);
      expect(p.starts, [0, 5, 25]);
      expect(p.durationSec, 29);
    });

    test('splitting an appended clip keeps the timeline and source ranges', () {
      final c = fileClip('b', 2, 6).copyWith(fadeInSec: 0.5, fadeOutSec: 1);
      final p = AudioProjectModel(clips: [fileClip('a', 0, 10), c]).splitAt(12);
      expect(p.clips.length, 3);
      expect([p.clips[1].startSec, p.clips[1].endSec, p.clips[1].fadeInSec, p.clips[1].fadeOutSec], [2, 4, 0.5, 0]);
      expect([p.clips[2].startSec, p.clips[2].endSec, p.clips[2].fadeInSec, p.clips[2].fadeOutSec], [4, 6, 0, 1]);
      expect(p.clips[2].id, isNot(p.clips[1].id));
      expect(p.durationSec, 14);
    });

    test('splitting an overlay moves the second half to the cut time', () {
      final p = AudioProjectModel(clips: [fileClip('bed', 0, 20, src: 30, overlay: 5)]).splitAt(8);
      expect(p.clips[1].overlayAtSec, 8);
      expect(p.clips[1].startSec, 3);
      expect(p.durationSec, 25);
    });

    test('split outside any clip is a no-op', () {
      final p = AudioProjectModel(clips: [fileClip('a', 0, 10)]);
      expect(identical(p.splitAt(11), p), isTrue);
    });

    test('trim clamps in/out to the source and a minimum length', () {
      final c = fileClip('a', 1, 5, src: 8).copyWith(fadeInSec: 3);
      expect(c.withIn(-2).startSec, 0);
      expect(c.withIn(9).startSec, closeTo(5 - kMinClipSec, 1e-9));
      expect(c.withIn(4).fadeInSec, closeTo(1, 1e-9));
      expect(c.withOut(20).endSec, 8);
      expect(c.withOut(0).endSec, closeTo(1 + kMinClipSec, 1e-9));
    });

    test('project JSON round-trips', () {
      final p = AudioProjectModel(
          clips: [fileClip('a', 1, 5), AudioClipModel.tone(194.18, label: 'Earth day')], normalize: true, masterGainDb: -3);
      final q = AudioProjectModel.fromJson(p.toJson());
      expect(q.toJson(), p.toJson());
    });
  });

  test('clip semantics label', () {
    final c = fileClip('x', 12, 100).copyWith(label: 'narration.wav', gainDb: -3, fadeInSec: 0.5);
    expect(clipSemanticsLabel(1, 5, c), 'Clip 2 of 5: narration.wav, 0:12 to 1:40, gain −3 dB, fade in 0.5 s');
  });

  testWidgets('planetary tone menu adds a labelled clip; Ctrl+Z / Ctrl+Shift+Z undo and redo it', (tester) async {
    final tmp = Directory.systemTemp.createTempSync('audio_studio_menu');
    addTearDown(() => tmp.deleteSync(recursive: true));
    tester.view.physicalSize = const Size(1400, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final sem = tester.ensureSemantics();
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.darkTheme,
      home: AudioStudioScreen(storageDir: Directory('${tmp.path}/projects')),
    ));
    await tester.tap(find.byKey(const Key('audio_planetary_tone')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Venus · 221.23 Hz · 32 octaves'));
    await tester.pumpAndSettle();
    final label = find.bySemanticsLabel(
        RegExp(r'^Clip 1 of 1: Venus 221\.23 Hz, 0:00 to 0:10, gain −12 dB, fade in 0\.5 s, fade out 0\.5 s'));
    expect(label, findsOneWidget);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pumpAndSettle();
    expect(label, findsNothing);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
    await tester.pumpAndSettle();
    expect(label, findsOneWidget);
    sem.dispose();
  });

  testWidgets('renders a tone + WAV project through the core and labels clips', (tester) async {
    final tmp = Directory.systemTemp.createTempSync('audio_studio_test');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final wav = File('${tmp.path}/beep.wav');
    writeSineWav(wav);
    final project = AudioProjectModel(clips: [
      AudioClipModel.tone(194.18, label: 'Earth day 194.18 Hz', seconds: 1),
      AudioClipModel(
          id: newClipId(), label: 'beep.wav', path: wav.path, startSec: 0.5, endSec: 2, gainDb: -3, fadeInSec: 0.5, sourceDurationSec: 2),
    ]);
    tester.view.physicalSize = const Size(1400, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final sem = tester.ensureSemantics();

    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.darkTheme,
      home: AudioStudioScreen(initialProject: project, storageDir: Directory('${tmp.path}/projects')),
    ));
    await tester.pump();
    expect(find.bySemanticsLabel(RegExp(r'^Clip 2 of 2: beep\.wav, 0:00\.5 to 0:02, gain −3 dB, fade in 0\.5 s')), findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('audio_export')));
      for (var i = 0; i < 100 && !Directory('${tmp.path}/audio_exports').existsSync(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    final out = File('${tmp.path}/audio_exports/Untitled.wav');
    expect(out.existsSync(), isTrue);
    expect(find.byKey(const Key('audio_export_path')), findsOneWidget);
    final info = (await tester.runAsync(() => ParabolaBridge().probeAudio(out.path)))!;
    expect((info['durationSec'] as num).toDouble(), closeTo(2.5, 0.01));
    sem.dispose();
  }, skip: !ParabolaBridge.isAvailable);
}
