import 'dart:io';
import 'package:ffi/ffi.dart';
import 'lib/ffi_bridge.dart';

void main() {
  print('Testing FFI...');
  try {
    final planets = ParabolaBridge().getChartPlanetsBatch([2451545.0]);
    print(planets);
  } catch (e, stacktrace) {
    print('FFI Error: $e');
    print(stacktrace);
  }
}
