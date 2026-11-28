import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/services/desktop_notifier.dart';

void main() {
  const nasty = "Mars ☌ Saturn — it's \"exact\" \$HOME `id` \\ 100%\nnext line";

  test('GVariant and shell literals escape quotes, backslashes and newlines', () {
    expect(DesktopNotifier.gvariantString("a'b\\c\nd"), r"'a\'b\\c\nd'");
    expect(DesktopNotifier.shellQuote("it's"), r"'it'\''s'");
  });

  test('Windows toast XML escapes text and uses protocol activation for links', () {
    final xml = DesktopNotifier.windowsToastXml(
        '<Moon> & "Sun"', 'body', 'parabola://v1/cases/a?x=1&y=2');
    expect(xml, contains('&lt;Moon&gt; &amp; &quot;Sun&quot;'));
    expect(xml,
        contains('activationType="protocol" launch="parabola://v1/cases/a?x=1&amp;y=2"'));
    expect(DesktopNotifier.windowsToastXml('t', 'b', null),
        isNot(contains('activationType')));
  });

  test('Linux fire script is valid sh and passes text through verbatim',
      () async {
    if (!Platform.isLinux && !Platform.isMacOS) return;
    final dir = await Directory.systemTemp.createTemp('parabola_fire_');
    addTearDown(() => dir.delete(recursive: true));
    final script = File('${dir.path}/fire.sh')
      ..writeAsStringSync(DesktopNotifier.linuxFireScript(
          title: nasty, body: nasty, deepLink: null));
    final syntax = await Process.run('sh', ['-n', script.path]);
    expect(syntax.exitCode, 0, reason: syntax.stderr.toString());

    // A fake notify-send that records each argument on its own NUL line.
    final bin = Directory('${dir.path}/bin')..createSync();
    final out = File('${dir.path}/args');
    File('${bin.path}/notify-send')
      ..writeAsStringSync(
          '#!/bin/sh\n[ "\$1" = --help ] && exit 0\nfor a in "\$@"; do printf "%s\\0" "\$a"; done > ${out.path}\n');
    await Process.run('chmod', ['+x', '${bin.path}/notify-send']);
    final run = await Process.run('sh', [script.path],
        environment: {'PATH': '${bin.path}:/usr/bin:/bin'});
    expect(run.exitCode, 0, reason: run.stderr.toString());
    final args = out.readAsStringSync().split('\u0000')..removeLast();
    expect(args, ['-a', 'PARABOLA', '-i', 'org.deptoftheunseen.PARABOLA', '--', nasty, nasty]);
  });
}
