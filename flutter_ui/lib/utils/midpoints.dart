// Midpoint virtual-body IDs, mirroring src/midpoints.rs: the midpoint of
// component codes a < b (both 0..999) is kMidpointIdBase - (a * 1000 + b).
// Ephemeris bodies 0..899 are their own code; virtual points use 900+.

const int kMidpointIdBase = -1000000;
const int _span = 1000;

// Chart point IDs (src/points.rs).
const int kSouthNodeId = -101;
const int kAscId = -201;
const int kMcId = -202;
const int kDscId = -203;
const int kIcId = -204;
const int kVertexId = -205;
const int kAntiVertexId = -206;
const int kEastPointId = -207;
const int kFortuneId = -301;
const int kSpiritId = -302;

const Map<int, int> _virtualCodes = {
  kSouthNodeId: 950,
  kAscId: 901,
  kMcId: 902,
  kDscId: 903,
  kIcId: 904,
  kVertexId: 905,
  kAntiVertexId: 906,
  kEastPointId: 907,
  kFortuneId: 911,
  kSpiritId: 912,
};

int? _code(int id) => (id >= 0 && id < 900) ? id : _virtualCodes[id];

int? _id(int code) {
  if (code >= 0 && code < 900) return code;
  for (final e in _virtualCodes.entries) {
    if (e.value == code) return e.key;
  }
  return null;
}

int? midpointId(int a, int b) {
  final ca = _code(a), cb = _code(b);
  if (ca == null || cb == null || ca == cb) return null;
  final lo = ca < cb ? ca : cb, hi = ca < cb ? cb : ca;
  return kMidpointIdBase - (lo * _span + hi);
}

(int, int)? midpointPair(int id) {
  final k = kMidpointIdBase - id;
  if (k < 0 || k >= _span * _span) return null;
  final a = k ~/ _span, b = k % _span;
  if (a >= b) return null;
  final ia = _id(a), ib = _id(b);
  return (ia == null || ib == null) ? null : (ia, ib);
}

bool isMidpointId(int id) => midpointPair(id) != null;
