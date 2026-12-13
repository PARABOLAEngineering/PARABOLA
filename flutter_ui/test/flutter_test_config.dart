// Loaded by `flutter test` before every test file in this directory.
// Gives each run a throwaway vault so tests never read or write the
// developer's real one (cases, notification state, preferences).
import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter_ui/data/zodiac_kb_catalog.dart';
import 'package:flutter_ui/ffi_bridge.dart';

import 'support/core_catalogs.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  if ((Platform.environment['PARABOLA_VAULT_DIR'] ?? '').isEmpty) {
    final dir = Directory.systemTemp.createTempSync('parabola_test_vault_');
    if (Platform.isWindows) {
      final set = DynamicLibrary.open('kernel32.dll').lookupFunction<
          Int32 Function(Pointer<Utf16>, Pointer<Utf16>),
          int Function(Pointer<Utf16>, Pointer<Utf16>)>('SetEnvironmentVariableW');
      set('PARABOLA_VAULT_DIR'.toNativeUtf16(), dir.path.toNativeUtf16());
      set('PARABOLA_NO_EXAMPLE_CASE'.toNativeUtf16(), '1'.toNativeUtf16());
    } else {
      // The Rust core reads the variable on each call, so setting it before
      // the first test is enough.
      final setenv = DynamicLibrary.process().lookupFunction<
          Int32 Function(Pointer<Utf8>, Pointer<Utf8>, Int32),
          int Function(Pointer<Utf8>, Pointer<Utf8>, int)>('setenv');
      setenv('PARABOLA_VAULT_DIR'.toNativeUtf8(), dir.path.toNativeUtf8(), 1);
      // Tests count cases; keep the fresh-install example case out of them.
      setenv('PARABOLA_NO_EXAMPLE_CASE'.toNativeUtf8(), '1'.toNativeUtf8(), 1);
    }
  }
  // The core's zodiac tables, as the Rust test `zodiac_catalog_fixture_matches_core` keeps them.
  zodiacCatalogJson = jsonDecode(File('test/fixtures/zodiac_catalog.json').readAsStringSync())
      as Map<String, dynamic>;
  systemCatalog = () => kTestSystemCatalog;
  await testMain();
}
