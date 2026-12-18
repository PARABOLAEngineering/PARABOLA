import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/services/screen_recorder.dart';

void main() {
  testWidgets('records the app window to an mp4 with ffmpeg', (tester) async {
    final hasFfmpeg = await tester.runAsync(() async {
      try {
        return (await Process.run(ScreenRecorder.ffmpegBin(), ['-version'])).exitCode == 0;
      } catch (_) {
        return false;
      }
    });
    if (hasFfmpeg != true || !ScreenRecorder.supported) return;
    final rec = ScreenRecorder.instance..withMicrophone = false;
    final dir = Directory.systemTemp.createTempSync('parabola_rec_');
    addTearDown(() => dir.deleteSync(recursive: true));

    await tester.pumpWidget(RepaintBoundary(
      key: rec.boundaryKey,
      child: const ColoredBox(color: Color(0xFF203040), child: Center(child: Text('PARABOLA', textDirection: TextDirection.ltr))),
    ));
    final out = await tester.runAsync(() async {
      expect(await rec.startRecording(dir.path, name: 'Test / ../x'), isNull);
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      return rec.stopRecording();
    });
    expect(out, isNotNull, reason: 'frames ${rec.framesWritten}; ffmpeg: ${rec.ffmpegLog}');
    final f = File(out!);
    expect(f.parent.path, dir.path, reason: 'a title cannot steer the file elsewhere');
    expect(f.lengthSync(), greaterThan(1000));
    final probe = await tester.runAsync(() => Process.run('ffprobe', ['-v', 'error', '-show_entries', 'stream=codec_name,width', '-of', 'csv=p=0', out]));
    expect('${probe?.stdout}', contains('h264'));
  });
}
