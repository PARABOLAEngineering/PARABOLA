import '../data/zodiac_kb_catalog.dart';

/// Canonical catalog of all 22 Vedic divisional harmonics (D1–D150) and their
/// lineage conventions, from the core's `GetZodiacCatalog`.

class VargaDivisionMeta {
  const VargaDivisionMeta._(this._j);
  final Map<String, dynamic> _j;

  String get code => _j['code'] as String;
  int get divisor => _j['divisor'] as int;
  String get sanskrit => _j['sanskritName'] as String;
  String get english => _j['englishName'] as String;
  String get domain => _j['traditionalDomain'] as String;
  String get group => _j['group'] as String; // 'shodashavarga' | 'sub_varga' | 'research'

  String get displayLabel => '$code • $sanskrit';
  bool get isPrimaryRashi => divisor == 1;
}

final List<VargaDivisionMeta> kVargaDivisions22 = [
  for (final j in zodiacCatalogJson['vargas'] as List) VargaDivisionMeta._(j as Map<String, dynamic>),
];

String normalizeVargaCode(String? raw) {
  final s = (raw ?? '').trim().toUpperCase().replaceAll('-', '');
  if (s.isEmpty) return 'D1';
  final digits = s.startsWith('D') ? s.substring(1) : s;
  final n = int.tryParse(digits);
  if (n != null) {
    for (final m in kVargaDivisions22) {
      if (m.divisor == n) return m.code;
    }
  }
  return 'D1';
}

VargaDivisionMeta vargaMetaForCode(String? raw) {
  final code = normalizeVargaCode(raw);
  return kVargaDivisions22.firstWhere(
    (m) => m.code == code,
    orElse: () => kVargaDivisions22.first,
  );
}

class VargaConventionsConfig {
  final String d2;
  final String d3;
  final String d24;
  final String d30;
  final String d60;
  final String d108;
  final String d150;

  const VargaConventionsConfig({
    this.d2 = 'parashara',
    this.d3 = 'parashara',
    this.d24 = 'parashara_forward',
    this.d30 = 'parashara_unequal',
    this.d60 = 'parashara_from_sign',
    this.d108 = 'd9_of_d12',
    this.d150 = 'equal150',
  });

  static const Map<String, List<(String id, String label)>> kOptionsByDivision = {
    'D2': [
      ('parashara', 'Parashara (Sun/Moon Leo-Cancer)'),
      ('parivrittidvaya', 'Parivrittidvaya (Cyclic)'),
      ('kashinatha', 'Kashinatha (Day/Night Sign)'),
      ('somanatha', 'Somanatha'),
      ('jagannatha', 'Jagannatha'),
    ],
    'D3': [
      ('parashara', 'Parashara (1-5-9 Trikona)'),
      ('jagannatha', 'Jagannatha'),
      ('somanatha', 'Somanatha'),
      ('parivrittitraya', 'Parivrittitraya (Cyclic)'),
    ],
    'D24': [
      ('parashara_forward', 'Parashara Forward (Leo/Cancer)'),
      ('parashara_reverse_even', 'Parashara Reverse Even'),
    ],
    'D30': [
      ('parashara_unequal', 'Parashara Unequal (5-5-8-7-5)'),
      ('parivritti_equal', 'Parivritti Equal (1° each)'),
    ],
    'D60': [
      ('parashara_from_sign', 'Parashara From Sign'),
      ('from_aries_cyclic', 'Cyclic From Aries'),
    ],
    'D108': [
      ('d9_of_d12', 'D9 of D12'),
      ('d12_of_d9', 'D12 of D9'),
      ('cyclic_aries', 'Cyclic From Aries'),
    ],
    'D150': [
      ('equal150', 'Equal 0°12′ (150 Uniform)'),
      ('unequal_shodashavarga150', 'Unequal Shodashavarga 150'),
    ],
  };

  factory VargaConventionsConfig.fromWire(Map<String, dynamic>? j) {
    if (j == null) return const VargaConventionsConfig();
    return VargaConventionsConfig(
      d2: (j['d2'] as String?) ?? 'parashara',
      d3: (j['d3'] as String?) ?? 'parashara',
      d24: (j['d24'] as String?) ?? 'parashara_forward',
      d30: (j['d30'] as String?) ?? 'parashara_unequal',
      d60: (j['d60'] as String?) ?? 'parashara_from_sign',
      d108: (j['d108'] as String?) ?? 'd9_of_d12',
      d150: (j['d150'] as String?) ?? 'equal150',
    );
  }

  Map<String, dynamic> toWire() => {
        'd2': d2,
        'd3': d3,
        'd24': d24,
        'd30': d30,
        'd60': d60,
        'd108': d108,
        'd150': d150,
      };

  VargaConventionsConfig copyWith({
    String? d2,
    String? d3,
    String? d24,
    String? d30,
    String? d60,
    String? d108,
    String? d150,
  }) =>
      VargaConventionsConfig(
        d2: d2 ?? this.d2,
        d3: d3 ?? this.d3,
        d24: d24 ?? this.d24,
        d30: d30 ?? this.d30,
        d60: d60 ?? this.d60,
        d108: d108 ?? this.d108,
        d150: d150 ?? this.d150,
      );

  String valueForDivision(String code) => switch (code) {
        'D2' => d2,
        'D3' => d3,
        'D24' => d24,
        'D30' => d30,
        'D60' => d60,
        'D108' => d108,
        'D150' => d150,
        _ => '',
      };

  VargaConventionsConfig withDivisionValue(String code, String val) =>
      switch (code) {
        'D2' => copyWith(d2: val),
        'D3' => copyWith(d3: val),
        'D24' => copyWith(d24: val),
        'D30' => copyWith(d30: val),
        'D60' => copyWith(d60: val),
        'D108' => copyWith(d108: val),
        'D150' => copyWith(d150: val),
        _ => this,
      };

  @override
  bool operator ==(Object other) =>
      other is VargaConventionsConfig &&
      d2 == other.d2 &&
      d3 == other.d3 &&
      d24 == other.d24 &&
      d30 == other.d30 &&
      d60 == other.d60 &&
      d108 == other.d108 &&
      d150 == other.d150;

  @override
  int get hashCode => Object.hash(d2, d3, d24, d30, d60, d108, d150);
}
