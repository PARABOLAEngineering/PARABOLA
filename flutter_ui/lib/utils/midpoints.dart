// Midpoint virtual-body IDs, mirroring src/midpoints.rs: the a/b midpoint
// (0 <= a < b < 1000) is MIDPOINT_ID_BASE - (a * 1000 + b).

const int kMidpointIdBase = -1000000;
const int _span = 1000;

int? midpointId(int a, int b) {
  if (a == b || a < 0 || b < 0 || a >= _span || b >= _span) return null;
  final lo = a < b ? a : b, hi = a < b ? b : a;
  return kMidpointIdBase - (lo * _span + hi);
}

(int, int)? midpointPair(int id) {
  final k = kMidpointIdBase - id;
  if (k < 0 || k >= _span * _span) return null;
  final a = k ~/ _span, b = k % _span;
  return a < b ? (a, b) : null;
}

bool isMidpointId(int id) => midpointPair(id) != null;
