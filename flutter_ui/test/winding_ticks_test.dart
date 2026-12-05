import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/utils/winding_ticks.dart';

void main() {
  group('Hand-wind degree ticks', () {
    test('wholeDegreeIndex wraps and stays in 0–359', () {
      expect(wholeDegreeIndex(0.0), 0);
      expect(wholeDegreeIndex(17.4), 17);
      expect(wholeDegreeIndex(359.999), 359);
      expect(wholeDegreeIndex(360.0), 0);
      expect(wholeDegreeIndex(-0.5), 359);
      expect(wholeDegreeIndex(-370.0), 350);
    });

    test('first reading is a baseline, later readings tick once per degree', () {
      final tracker = DegreeTickTracker();
      expect(tracker.update(17.4), isFalse);
      expect(tracker.update(17.9), isFalse);
      expect(tracker.update(18.01), isTrue);
      expect(tracker.update(18.5), isFalse);
      expect(tracker.update(18.999), isFalse);
      expect(tracker.update(19.0), isTrue);
      expect(tracker.update(20.2), isTrue);
    });

    test('crossing 29°59′ into the next sign ticks', () {
      final tracker = DegreeTickTracker();
      expect(tracker.update(29.999), isFalse);
      expect(tracker.update(30.0), isTrue);
    });

    test('reset re-establishes the baseline for a new drag', () {
      final tracker = DegreeTickTracker();
      tracker.update(41.0);
      expect(tracker.update(41.8), isFalse);
      tracker.reset();
      expect(tracker.update(44.2), isFalse);
      expect(tracker.update(45.0), isTrue);
    });

    test('a backwards drag across a degree ticks as well', () {
      final tracker = DegreeTickTracker();
      expect(tracker.update(18.2), isFalse);
      expect(tracker.update(17.6), isTrue);
    });
  });
}
