// The core's GetSystemCatalog / GetSiderealCatalog output, captured from the
// Rust core (`parabola intent GetSystemCatalog`), for host tests where the
// native library isn't loaded.
import 'dart:convert';
import 'dart:io';

Map<String, dynamic> _load(String name) => (jsonDecode(
        File('test/support/$name').readAsStringSync()) as Map)
    .cast<String, dynamic>();

final Map<String, dynamic> kTestSystemCatalog = _load('system_catalog.json');
final Map<String, dynamic> kTestSiderealCatalog = _load('sidereal_catalog.json');
