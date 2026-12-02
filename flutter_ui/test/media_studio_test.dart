import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/media/studio/slide_renderer.dart';
import 'package:flutter_ui/media/studio/slide_view.dart';
import 'package:flutter_ui/media/studio/studio_subjects.dart';
import 'package:flutter_ui/media/studio/studio_templates.dart';
import 'package:flutter_ui/screens/media_studio_screen.dart';
import 'package:flutter_ui/theme.dart';

StudioSubject subject(String name,
        {String category = 'person', bool self = false, double? asc = 100}) =>
    StudioSubject(
      caseId: 'c',
      chartId: name.toLowerCase(),
      name: name,
      category: category,
      isSelf: self,
      planetLon: const {'Sun': 125, 'Moon': 340, 'Venus': 95, 'Mars': 10},
      ascendant: asc,
      cusps: List<double>.generate(13, (i) => i * 30.0),
      birthDetails: '14 Jul 1998 · 06:12 · Lisbon',
      query: const {},
    );

void main() {
  test('Big Three: signs, possessive, rising needs a birth time', () {
    final s = buildSlides(StudioTemplate.bigThree, [subject('Ana')],
        showBirthDetails: false);
    expect(s.map((x) => x.id), ['cover', 'sun', 'moon', 'rising', 'outro']);
    expect(s.first.headline, "Ana's Big Three");
    expect(s[1].headline, 'Leo Sun');
    expect(s[2].headline, 'Pisces Moon');
    expect(s[3].headline, 'Cancer Rising');
    final noTime = buildSlides(
        StudioTemplate.bigThree, [subject('Ana', asc: null)],
        showBirthDetails: false);
    expect(noTime.any((x) => x.id == 'rising'), isFalse);
    expect(buildSlides(StudioTemplate.bigThree, [subject('Me', self: true)],
            showBirthDetails: false).first.headline,
        'My Big Three');
  });

  test('birth details stay off unless asked, except for celebrities', () {
    expect(subject('Ana').birthDetailsShownByDefault, isFalse);
    expect(subject('Me', self: true).birthDetailsShownByDefault, isFalse);
    expect(subject('Star', category: 'celebrity').birthDetailsShownByDefault, isTrue);
    final hidden = buildSlides(StudioTemplate.bigThree, [subject('Ana')],
        showBirthDetails: false);
    expect(hidden.first.caption, isEmpty);
    final shown = buildSlides(StudioTemplate.bigThree, [subject('Ana')],
        showBirthDetails: true);
    expect(shown.first.caption, '14 Jul 1998 · 06:12 · Lisbon');
    expect(
        buildSlides(StudioTemplate.bigThree, [subject('Star', category: 'celebrity')],
                showBirthDetails: true)
            .first
            .eyebrow,
        'CELEBRITY CHART');
  });

  test('Us picks the tightest personal-planet aspects', () {
    final cmp = {
      'crossAspects': [
        {'bodyA': 'Saturn', 'bodyB': 'Pluto', 'aspectName': 'Trine', 'orbDeg': 0.2, 'certain': true},
        {'bodyA': 'Venus', 'bodyB': 'Moon', 'aspectName': 'Trine', 'orbDeg': 1.5, 'certain': true},
        {'bodyA': 'Sun', 'bodyB': 'Mars', 'aspectName': 'Square', 'orbDeg': 0.9, 'certain': true},
        {'bodyA': 'Mars', 'bodyB': 'Venus', 'aspectName': 'Quincunx', 'orbDeg': 0.1, 'certain': true},
        {'bodyA': 'Moon', 'bodyB': 'Sun', 'aspectName': 'Opposition', 'orbDeg': 0.5, 'certain': false},
      ],
    };
    final picks = topCrossAspects(cmp);
    expect(picks.map((p) => '${p.bodyA}-${p.bodyB}'),
        ['Sun-Mars', 'Venus-Moon', 'Saturn-Pluto']);
    final slides = buildSlides(StudioTemplate.us,
        [subject('Me', self: true), subject('Jo')],
        showBirthDetails: false, comparison: cmp);
    expect(slides.first.headline, 'Me + Jo');
    expect(slides[1].headline, "My Sun\n□\nJo's Mars");
    expect(slides[1].eyebrow, 'SPARKS & FRICTION');
  });

  test('every poster look keeps text readable', () {
    for (final l in StudioLook.values) {
      for (final bg in l.background) {
        expect(ThemeContrastSummary.contrastRatio(l.text, bg), greaterThanOrEqualTo(7),
            reason: '${l.name} text');
        expect(ThemeContrastSummary.contrastRatio(l.muted, bg), greaterThanOrEqualTo(4.5),
            reason: '${l.name} muted');
        for (final e in ['fire', 'earth', 'air', 'water']) {
          expect(ThemeContrastSummary.contrastRatio(l.accent(e), bg),
              greaterThanOrEqualTo(4.5),
              reason: '${l.name} $e accent');
        }
      }
    }
  });

  test('post caption names the placements', () {
    final slides = buildSlides(StudioTemplate.bigThree, [subject('Me', self: true)],
        showBirthDetails: false);
    final c = suggestedPostCaption(StudioTemplate.bigThree, [subject('Me', self: true)], slides);
    expect(c, startsWith('My Big Three: Leo Sun, Pisces Moon, Cancer Rising'));
    expect(c, contains('#bigthree'));
  });

  test('birth details line leaves out what is unknown', () {
    expect(
        birthDetailsLine(const {
          'year': 1998, 'month': 7, 'day': 14, 'timeType': 'EXACT',
          'timeStr': '06:12:00', 'locationKnown': true, 'locationName': 'Lisbon, Portugal',
        }),
        '14 Jul 1998 · 06:12 · Lisbon');
    expect(birthDetailsLine(const {'year': 1998, 'timeType': 'UNKNOWN'}), '1998');
  });

  testWidgets('slides export as real 1080x1920 PNGs', (tester) async {
    final slides = buildSlides(StudioTemplate.bigThree, [subject('Ana')],
        showBirthDetails: false);
    late Uint8List png;
    await tester.runAsync(() async {
      png = await renderWidgetToPng(
        StudioSlideView(slide: slides[1], look: StudioLook.cosmic, index: 1, count: 5),
        kSlideSize,
      );
    });
    expect(png.sublist(1, 4), 'PNG'.codeUnits);
    final bd = ByteData.sublistView(png);
    expect([bd.getUint32(16), bd.getUint32(20)], [1080, 1920]);
  });

  testWidgets('studio fits a 360 dp phone and explains what to do first',
      (tester) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(MaterialApp(theme: AppTheme.themeData, home: const MediaStudioScreen()));
    await tester.pump();
    expect(find.text('Big Three'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(const Key('studio_make_btn'))).onPressed,
        isNull);
    expect(tester.takeException(), isNull);
  });
}
