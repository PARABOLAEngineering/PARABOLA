/// Whole-degree index for an ecliptic longitude, always in 0–359.
int wholeDegreeIndex(double lonDeg) {
  var norm = lonDeg % 360.0;
  if (norm < 0) norm += 360.0;
  final index = norm.floor();
  return index >= 360 ? 0 : index;
}

/// Tracks whether hand-winding crossed a whole degree boundary.
///
/// The first reading establishes a baseline (no tick), so a drag that starts
/// at 17°24′ does not buzz immediately. Each later reading reports `true` once
/// when the body enters a new whole degree, including a sign change.
class DegreeTickTracker {
  int? _lastDegree;

  /// Returns `true` when the longitude crossed into a different whole degree.
  bool update(double lonDeg) {
    final degree = wholeDegreeIndex(lonDeg);
    final previous = _lastDegree;
    _lastDegree = degree;
    return previous != null && previous != degree;
  }

  void reset() => _lastDegree = null;
}
