import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/timeline/timeline_models.dart';
import 'package:flutter_ui/utils/astro_symbols.dart';

void main() {
  test('deepTimeJdToDisplayUtc is proleptic Gregorian on both sides of 1582',
      () {
    expect(deepTimeJdToDisplayUtc(2451545.0), '2000-01-01 12:00 UTC');
    // Gregorian 1000-01-01 is Julian 999-12-27 (JD 2086302.5); the old
    // formatter printed the Julian date for anything before 1582-10-15.
    expect(deepTimeJdToDisplayUtc(2086302.5), '1000-01-01 00:00 UTC');
    // Dart's DateTime is proleptic Gregorian too, so the two must agree.
    for (final dt in [
      DateTime.utc(1582, 10, 4, 6, 30),
      DateTime.utc(1, 1, 1),
      DateTime.utc(-499, 3, 15, 18, 5),
      DateTime.utc(-13000, 7, 1, 23, 59),
      DateTime.utc(17000, 12, 31),
    ]) {
      final want = dt.year >= 1
          ? '${dt.year.toString().padLeft(4, '0')}'
          : '${1 - dt.year} BCE';
      final mm = dt.month.toString().padLeft(2, '0');
      final dd = dt.day.toString().padLeft(2, '0');
      final hh = dt.hour.toString().padLeft(2, '0');
      final mi = dt.minute.toString().padLeft(2, '0');
      expect(deepTimeJdToDisplayUtc(utcDateTimeToJd(dt)),
          '$want-$mm-$dd $hh:$mi UTC');
    }
  });
}
