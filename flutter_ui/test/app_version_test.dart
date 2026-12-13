import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/app_version.dart';

void main() {
  test('unstamped version matches pubspec and reads as a dev build', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final semver = RegExp(r'^version:\s*(\d+\.\d+\.\d+)', multiLine: true)
        .firstMatch(pubspec)!
        .group(1);
    expect(kAppVersion, semver);
    expect(appVersionLabel, '$semver (dev build)');
  });
}
