import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/timeline/timeline_models.dart';
import 'package:flutter_ui/utils/astro_symbols.dart';
import 'package:flutter_ui/utils/civil_time.dart';

void main() {
  test('chartMomentParts keeps year, day-month and clock separate', () {
    final jd = utcDateTimeToJd(DateTime.utc(-499, 3, 15, 18, 5));
    final parts = chartMomentParts(jd, hasLocation: false, weekday: false);
    expect(parts.yearLabel, '500 BCE');
    expect(parts.dateLabel, 'Mar 15');
    expect(parts.timeLabel, '18:05 UTC');
    expect(parts.full, contains('500 BCE'));
    expect(parts.full, contains('Mar 15'));
  });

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
          ? dt.year.toString().padLeft(4, '0')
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
