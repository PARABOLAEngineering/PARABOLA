import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/screens/notifications_screen.dart';

void main() {
  group('Configurable transit watches', () {
    test('sky-to-sky watches need no chart', () {
      final draft = buildTransitWatchDraft(
        bodyA: 5,
        angleDeg: 120,
        orbDeg: 3,
        lookaheadDays: 180,
        enabled: true,
        targetBody: 6,
      );

      expect(draft['title'], 'Jupiter Trine Saturn');
      expect(draft.containsKey('caseId'), isFalse);
      expect(draft.containsKey('chartId'), isFalse);

      final query = draft['query'] as Map<String, dynamic>;
      final clause = (query['clauses'] as List).first as Map<String, dynamic>;
      expect(clause['bodyA'], 5);
      expect(clause['angleDeg'], 120.0);
      expect(clause['orbDeg'], 3.0);

      final target = clause['target'] as Map<String, dynamic>;
      expect(target['kind'], 'skyBody');
      expect(target['bodyB'], 6);
    });

    test('fixed zodiac degree maps to absolute longitude', () {
      final draft = buildTransitWatchDraft(
        bodyA: 4,
        angleDeg: 0,
        orbDeg: 2,
        lookaheadDays: 90,
        enabled: false,
        signIndex: 0,
        degreeInSign: 0.0,
      );

      final query = draft['query'] as Map<String, dynamic>;
      final clause = (query['clauses'] as List).first as Map<String, dynamic>;
      final target = clause['target'] as Map<String, dynamic>;
      expect(target['kind'], 'fixedLongitude');
      expect(target['lonDeg'], 0.0);
      expect(target['label'], '0.0° Aries');
      expect(draft['enabled'], isFalse);
    });

    test('fixed degree in a later sign offsets by 30° steps', () {
      final draft = buildTransitWatchDraft(
        bodyA: 1,
        angleDeg: 0,
        orbDeg: 1,
        lookaheadDays: 30,
        enabled: true,
        signIndex: 11,
        degreeInSign: 29.5,
      );

      final query = draft['query'] as Map<String, dynamic>;
      final clause = (query['clauses'] as List).first as Map<String, dynamic>;
      final target = clause['target'] as Map<String, dynamic>;
      expect(target['lonDeg'], 359.5);
      expect(target['label'], '29.5° Pisces');
    });

    test('a typed title overrides the auto label', () {
      final draft = buildTransitWatchDraft(
        bodyA: 0,
        angleDeg: 90,
        orbDeg: 2,
        lookaheadDays: 365,
        enabled: true,
        targetBody: 1,
        title: '  Sun square Moon  ',
      );
      expect(draft['title'], 'Sun square Moon');
    });

    test('aspect labels cover the standard set', () {
      expect(watchAspectLabel(0), 'Conjunction');
      expect(watchAspectLabel(90), 'Square');
      expect(watchAspectLabel(120), 'Trine');
      expect(watchAspectLabel(150), 'Quincunx');
      expect(watchAspectLabel(180), 'Opposition');
      expect(watchAspectLabel(17.5), '17.5° aspect');
    });
  });
}
