import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:ffi/ffi.dart';
import 'services/report_diagnostics.dart';
import 'utils/astro_symbols.dart';

export 'utils/astro_symbols.dart';

part 'bridge/bridge_research.dart';

// ─── FFI typedefs ─────────────────────────────────────────────────────────────

typedef GetChartPlanetsBatchC = IntPtr Function(
    Pointer<Double> jdUts, IntPtr nJds,
    Pointer<Double> outLons, Pointer<Double> outLats, Pointer<Double> outDists,
    Pointer<Int32> bodyIds, IntPtr nBodies);
typedef GetChartPlanetsBatchDart = int Function(
    Pointer<Double> jdUts, int nJds,
    Pointer<Double> outLons, Pointer<Double> outLats, Pointer<Double> outDists,
    Pointer<Int32> bodyIds, int nBodies);

typedef GetBodyNameC = Pointer<Utf8> Function(Int32 bodyId);
typedef GetBodyNameDart = Pointer<Utf8> Function(int bodyId);

typedef GetDefaultBodyIdsC = IntPtr Function(Pointer<Int32> outIds, IntPtr maxLen);
typedef GetDefaultBodyIdsDart = int Function(Pointer<Int32> outIds, int maxLen);

typedef GetChartHousesBatchC = IntPtr Function(
    Pointer<Double> jdUts, Pointer<Double> geolats, Pointer<Double> geolons,
    Int32 hsys, IntPtr nJds,
    Pointer<Double> outCusps, Pointer<Double> outAscmc);
typedef GetChartHousesBatchDart = int Function(
    Pointer<Double> jdUts, Pointer<Double> geolats, Pointer<Double> geolons,
    int hsys, int nJds,
    Pointer<Double> outCusps, Pointer<Double> outAscmc);


typedef GetCityCoordinatesC = Int32 Function(
    Pointer<Utf8> cityName, Pointer<Double> outLat, Pointer<Double> outLon);
typedef GetCityCoordinatesDart = int Function(
    Pointer<Utf8> cityName, Pointer<Double> outLat, Pointer<Double> outLon);

typedef InitAstrologyEngineC = Bool Function(Pointer<Utf8> dataDir);
typedef InitAstrologyEngineDart = bool Function(Pointer<Utf8> dataDir);

typedef ResolveLocalDateTimeJsonC = Pointer<Utf8> Function(
    Int32 year, Uint32 month, Uint32 day, Uint32 hour, Uint32 minute, Uint32 second,
    Pointer<Utf8> locationName);
typedef ResolveLocalDateTimeJsonDart = Pointer<Utf8> Function(
    int year, int month, int day, int hour, int minute, int second,
    Pointer<Utf8> locationName);

typedef GetZrPeriodsJsonC = Pointer<Utf8> Function(
    Double jdUt, Double geolat, Double geolon, Int32 hsys, Double spanYears, Int32 useSpirit,
    Pointer<Int32> bodyIds, IntPtr nBodies);
typedef GetZrPeriodsJsonDart = Pointer<Utf8> Function(
    double jdUt, double geolat, double geolon, int hsys, double spanYears, int useSpirit,
    Pointer<Int32> bodyIds, int nBodies);

typedef GetZrSubperiodsJsonC = Pointer<Utf8> Function(
    Double parentStartJd, Double parentEndJd, Pointer<Utf8> parentSign, Int32 level);
typedef GetZrSubperiodsJsonDart = Pointer<Utf8> Function(
    double parentStartJd, double parentEndJd, Pointer<Utf8> parentSign, int level);



typedef DispatchIntentJsonC = Pointer<Utf8> Function(Pointer<Utf8> intentJson);
typedef DispatchIntentJsonDart = Pointer<Utf8> Function(Pointer<Utf8> intentJson);

typedef FreeParabolaStringC = Void Function(Pointer<Utf8> ptr);
typedef FreeParabolaStringDart = void Function(Pointer<Utf8> ptr);

// ─── Snapshot types ───────────────────────────────────────────────────────────

class ChartSnapshot {
  final double jdUt;
  final List<Map<String, dynamic>> planets;
  final List<double> cusps;
  final List<double> ascmc;

  const ChartSnapshot({
    required this.jdUt,
    required this.planets,
    required this.cusps,
    required this.ascmc,
  });
}

// ─── The core's SystemCatalog (house systems, ayanamsas, bodies, lots) ───────
/// Host tests swap this for a captured copy: the core isn't loaded there.
Map<String, dynamic>? Function() systemCatalog =
    () => ParabolaBridge().getSystemCatalog();

/// The core's default tracked body set.
List<int> get kPlanetIds => [
      for (final id in systemCatalog()?['defaultBodyIds'] as List? ?? const [])
        (id as num).toInt(),
    ];

// ─── Default search windows (days) per planet ID or index ─────────────────────

double planetDefaultStepDays(int planetIndex) {
  switch (planetIndex) {
    case 1:
      return 1.0 / 24.0;
    case 0:
    case 2:
    case 3:
      return 1.0;
    case 4:
      return 7.0;
    default:
      return 30.4368;
  }
}

// ─── Vault Security, Notifications & Contacts Typed Models ──────────────────

class ProtectedItemStatus {
  final String scopeKey;
  final String scopeKind;
  final String caseId;
  final String? itemId;
  final String authMode;
  final String? platformKeyAlias;
  final String? labelHint;
  final bool unlocked;

  const ProtectedItemStatus({
    required this.scopeKey,
    required this.scopeKind,
    required this.caseId,
    this.itemId,
    this.authMode = 'passphrase',
    this.platformKeyAlias,
    this.labelHint,
    this.unlocked = false,
  });

  bool get supportsPlatformAuth =>
      authMode == 'platform_lock' ||
      authMode == 'platform_key' ||
      authMode == 'platform_and_passphrase';

  bool get supportsPassphraseAuth =>
      authMode == 'custom_passphrase' ||
      authMode == 'passphrase' ||
      authMode == 'platform_and_passphrase';

  bool matchesScope(String kind, String cid, [String? iid]) =>
      scopeKind == kind &&
      caseId == cid &&
      ((itemId ?? '') == (iid ?? ''));

  factory ProtectedItemStatus.fromJson(Map<String, dynamic> raw) {
    return ProtectedItemStatus(
      scopeKey: (raw['scopeKey'] as String?) ?? '',
      scopeKind: (raw['scopeKind'] as String?) ?? '',
      caseId: (raw['caseId'] as String?) ?? '',
      itemId: raw['itemId'] as String?,
      authMode: (raw['authMode'] as String?) ?? 'passphrase',
      platformKeyAlias: raw['platformKeyAlias'] as String?,
      labelHint: raw['labelHint'] as String?,
      unlocked: raw['unlocked'] == true,
    );
  }
}

class VaultSecurityStatus {
  final String vaultRoot;
  final bool vaultEncrypted;
  final bool unlocked;
  final String authMode;
  final String? platformKeyAlias;
  final bool hasPlatformUnlock;
  final bool hasPassphraseUnlock;
  final int autoLockMinutes;
  final bool encryptBackupsByDefault;
  final List<ProtectedItemStatus> protectedItems;

  const VaultSecurityStatus({
    this.vaultRoot = '',
    this.vaultEncrypted = false,
    this.unlocked = true,
    this.authMode = 'none',
    this.platformKeyAlias,
    this.hasPlatformUnlock = false,
    this.hasPassphraseUnlock = false,
    this.autoLockMinutes = 15,
    this.encryptBackupsByDefault = false,
    this.protectedItems = const [],
  });

  ProtectedItemStatus? findProtectedItem(
    String scopeKind,
    String caseId, [
    String? itemId,
  ]) {
    for (final p in protectedItems) {
      if (p.matchesScope(scopeKind, caseId, itemId)) return p;
    }
    return null;
  }

  factory VaultSecurityStatus.fromJson(Map<String, dynamic> raw) {
    final itemsRaw = (raw['protectedItems'] as List?) ?? const [];
    return VaultSecurityStatus(
      vaultRoot: (raw['vaultRoot'] as String?) ?? '',
      vaultEncrypted: raw['vaultEncrypted'] == true,
      unlocked: raw['unlocked'] != false,
      authMode: (raw['authMode'] as String?) ?? 'none',
      platformKeyAlias: raw['platformKeyAlias'] as String?,
      hasPlatformUnlock: raw['hasPlatformUnlock'] == true,
      hasPassphraseUnlock: raw['hasPassphraseUnlock'] == true,
      autoLockMinutes: (raw['autoLockMinutes'] as num?)?.toInt() ?? 15,
      encryptBackupsByDefault: raw['encryptBackupsByDefault'] == true,
      protectedItems: itemsRaw
          .whereType<Map>()
          .map((e) => ProtectedItemStatus.fromJson(e.cast<String, dynamic>()))
          .toList(),
    );
  }
}

class ChartContactInfo {
  final String? fullName;
  final String? email;
  final String? phone;
  final String? streetAddress;
  final String? city;
  final String? region;
  final String? postalCode;
  final String? country;
  final String? organization;
  final String? websiteOrHandle;
  final String? notes;
  final String? externalContactId;

  const ChartContactInfo({
    this.fullName,
    this.email,
    this.phone,
    this.streetAddress,
    this.city,
    this.region,
    this.postalCode,
    this.country,
    this.organization,
    this.websiteOrHandle,
    this.notes,
    this.externalContactId,
  });

  bool get isEmpty =>
      (fullName ?? '').trim().isEmpty &&
      (email ?? '').trim().isEmpty &&
      (phone ?? '').trim().isEmpty &&
      (streetAddress ?? '').trim().isEmpty &&
      (city ?? '').trim().isEmpty &&
      (region ?? '').trim().isEmpty &&
      (postalCode ?? '').trim().isEmpty &&
      (country ?? '').trim().isEmpty &&
      (organization ?? '').trim().isEmpty &&
      (websiteOrHandle ?? '').trim().isEmpty &&
      (notes ?? '').trim().isEmpty &&
      (externalContactId ?? '').trim().isEmpty;

  String get formattedAddress {
    final parts = [
      streetAddress,
      city,
      region,
      postalCode,
      country,
    ].map((s) => (s ?? '').trim()).where((s) => s.isNotEmpty).toList();
    return parts.join(', ');
  }

  factory ChartContactInfo.fromJson(Map<String, dynamic> raw) {
    String? pick(String key) {
      final v = (raw[key] as String?)?.trim();
      return (v == null || v.isEmpty) ? null : v;
    }

    return ChartContactInfo(
      fullName: pick('fullName'),
      email: pick('email'),
      phone: pick('phone'),
      streetAddress: pick('streetAddress'),
      city: pick('city'),
      region: pick('region'),
      postalCode: pick('postalCode'),
      country: pick('country'),
      organization: pick('organization'),
      websiteOrHandle: pick('websiteOrHandle'),
      notes: pick('notes'),
      externalContactId: pick('externalContactId'),
    );
  }

  Map<String, dynamic> toJson() => {
        if ((fullName ?? '').trim().isNotEmpty) 'fullName': fullName!.trim(),
        if ((email ?? '').trim().isNotEmpty) 'email': email!.trim(),
        if ((phone ?? '').trim().isNotEmpty) 'phone': phone!.trim(),
        if ((streetAddress ?? '').trim().isNotEmpty)
          'streetAddress': streetAddress!.trim(),
        if ((city ?? '').trim().isNotEmpty) 'city': city!.trim(),
        if ((region ?? '').trim().isNotEmpty) 'region': region!.trim(),
        if ((postalCode ?? '').trim().isNotEmpty)
          'postalCode': postalCode!.trim(),
        if ((country ?? '').trim().isNotEmpty) 'country': country!.trim(),
        if ((organization ?? '').trim().isNotEmpty)
          'organization': organization!.trim(),
        if ((websiteOrHandle ?? '').trim().isNotEmpty)
          'websiteOrHandle': websiteOrHandle!.trim(),
        if ((notes ?? '').trim().isNotEmpty) 'notes': notes!.trim(),
        if ((externalContactId ?? '').trim().isNotEmpty)
          'externalContactId': externalContactId!.trim(),
      };
}

class NotificationCategorySettings {
  final bool lunations;
  final bool eclipses;
  final bool majorTransits;
  final bool lifecycleReturns;
  final bool zrShifts;
  final bool dashaShifts;
  final bool stations;
  final bool customWatches;
  final bool elections;
  // Stargazing at the saved place: off until switched on.
  final bool planetParades;
  final bool meteorShowers;
  final bool milkyWay;
  final bool darkWeekends;
  final bool localEclipses;
  /// Divisional transit ingresses (D9 / D10); modern practice, off by default.
  final bool vargaIngresses;

  /// Planting-by-the-signs reminders; off until the user asks for one.
  final bool almanac;

  const NotificationCategorySettings({
    this.lunations = true,
    this.eclipses = true,
    this.majorTransits = true,
    this.lifecycleReturns = true,
    this.zrShifts = true,
    this.dashaShifts = true,
    this.stations = true,
    this.customWatches = true,
    this.elections = true,
    this.almanac = false,
    this.planetParades = false,
    this.meteorShowers = false,
    this.milkyWay = false,
    this.darkWeekends = false,
    this.localEclipses = false,
    this.vargaIngresses = false,
  });

  NotificationCategorySettings copyWith({
    bool? lunations,
    bool? eclipses,
    bool? majorTransits,
    bool? lifecycleReturns,
    bool? zrShifts,
    bool? dashaShifts,
    bool? stations,
    bool? customWatches,
    bool? elections,
    bool? almanac,
    bool? planetParades,
    bool? meteorShowers,
    bool? milkyWay,
    bool? darkWeekends,
    bool? localEclipses,
    bool? vargaIngresses,
  }) {
    return NotificationCategorySettings(
      lunations: lunations ?? this.lunations,
      eclipses: eclipses ?? this.eclipses,
      majorTransits: majorTransits ?? this.majorTransits,
      lifecycleReturns: lifecycleReturns ?? this.lifecycleReturns,
      zrShifts: zrShifts ?? this.zrShifts,
      dashaShifts: dashaShifts ?? this.dashaShifts,
      stations: stations ?? this.stations,
      customWatches: customWatches ?? this.customWatches,
      elections: elections ?? this.elections,
      almanac: almanac ?? this.almanac,
      planetParades: planetParades ?? this.planetParades,
      meteorShowers: meteorShowers ?? this.meteorShowers,
      milkyWay: milkyWay ?? this.milkyWay,
      darkWeekends: darkWeekends ?? this.darkWeekends,
      localEclipses: localEclipses ?? this.localEclipses,
      vargaIngresses: vargaIngresses ?? this.vargaIngresses,
    );
  }

  factory NotificationCategorySettings.fromJson(Map<String, dynamic> raw) {
    return NotificationCategorySettings(
      lunations: raw['lunations'] != false,
      eclipses: raw['eclipses'] != false,
      majorTransits: raw['majorTransits'] != false,
      lifecycleReturns: raw['lifecycleReturns'] != false,
      zrShifts: raw['zrShifts'] != false,
      dashaShifts: raw['dashaShifts'] != false,
      stations: raw['stations'] != false,
      customWatches: raw['customWatches'] != false,
      elections: raw['elections'] != false,
      almanac: raw['almanac'] == true,
      planetParades: raw['planetParades'] == true,
      meteorShowers: raw['meteorShowers'] == true,
      milkyWay: raw['milkyWay'] == true,
      darkWeekends: raw['darkWeekends'] == true,
      localEclipses: raw['localEclipses'] == true,
      vargaIngresses: raw['vargaIngresses'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'lunations': lunations,
        'eclipses': eclipses,
        'majorTransits': majorTransits,
        'lifecycleReturns': lifecycleReturns,
        'zrShifts': zrShifts,
        'dashaShifts': dashaShifts,
        'stations': stations,
        'customWatches': customWatches,
        'elections': elections,
        'almanac': almanac,
        'planetParades': planetParades,
        'meteorShowers': meteorShowers,
        'milkyWay': milkyWay,
        'darkWeekends': darkWeekends,
        'localEclipses': localEclipses,
        'vargaIngresses': vargaIngresses,
      };
}

class ChartNotificationOverride {
  final bool? enabled;
  final int? leadDays;
  final List<String>? categoriesOverride;

  const ChartNotificationOverride({
    this.enabled,
    this.leadDays,
    this.categoriesOverride,
  });

  factory ChartNotificationOverride.fromJson(Map<String, dynamic> raw) {
    final cats = (raw['categoriesOverride'] as List?)
        ?.map((e) => e.toString())
        .toList();
    return ChartNotificationOverride(
      enabled: raw['enabled'] as bool?,
      leadDays: (raw['leadDays'] as num?)?.toInt(),
      categoriesOverride: cats,
    );
  }

  Map<String, dynamic> toJson() => {
        if (enabled != null) 'enabled': enabled,
        if (leadDays != null) 'leadDays': leadDays,
        if (categoriesOverride != null) 'categoriesOverride': categoriesOverride,
      };
}

const Object _keep = Object();

class NotificationPreferences {
  final bool enabled;
  final bool investigatorAlertsEnabled;
  final int defaultLeadDays;
  final int horizonDays;
  final int checkIntervalMinutes;
  final NotificationCategorySettings categories;
  final List<int> zrLots;
  final int zrMinLevel;
  final String dashaSystem;
  final int dashaMinLevel;
  final String dashaYearBasis;
  final bool quietHoursEnabled;
  final int quietStartHour;
  final int quietEndHour;
  final Map<String, ChartNotificationOverride> perChartOverrides;

  /// Natal midpoints (virtual body IDs) that transit alerts also watch.
  final List<int> midpointTargets;

  /// Almanac jobs (e.g. `plant_root`) with an evening-before reminder.
  final List<String> almanacJobs;

  /// Sidereal ayanamsa for the almanac's Moon signs; null is tropical.
  final int? almanacSiderealAyanamsa;

  const NotificationPreferences({
    this.enabled = true,
    this.investigatorAlertsEnabled = true,
    this.defaultLeadDays = 3,
    this.horizonDays = 21,
    this.checkIntervalMinutes = 60,
    this.categories = const NotificationCategorySettings(),
    this.zrLots = const [0, 1],
    this.zrMinLevel = 2,
    this.dashaSystem = 'vimshottari',
    this.dashaMinLevel = 2,
    this.dashaYearBasis = 'tropical_365_2422',
    this.quietHoursEnabled = false,
    this.quietStartHour = 22,
    this.quietEndHour = 7,
    this.perChartOverrides = const {},
    this.midpointTargets = const [],
    this.almanacJobs = const [],
    this.almanacSiderealAyanamsa,
  });

  NotificationPreferences copyWith({
    bool? enabled,
    bool? investigatorAlertsEnabled,
    int? defaultLeadDays,
    int? horizonDays,
    int? checkIntervalMinutes,
    NotificationCategorySettings? categories,
    List<int>? zrLots,
    int? zrMinLevel,
    String? dashaSystem,
    int? dashaMinLevel,
    String? dashaYearBasis,
    bool? quietHoursEnabled,
    int? quietStartHour,
    int? quietEndHour,
    Map<String, ChartNotificationOverride>? perChartOverrides,
    List<int>? midpointTargets,
    List<String>? almanacJobs,
    Object? almanacSiderealAyanamsa = _keep,
  }) {
    return NotificationPreferences(
      enabled: enabled ?? this.enabled,
      investigatorAlertsEnabled:
          investigatorAlertsEnabled ?? this.investigatorAlertsEnabled,
      defaultLeadDays: defaultLeadDays ?? this.defaultLeadDays,
      horizonDays: horizonDays ?? this.horizonDays,
      checkIntervalMinutes: checkIntervalMinutes ?? this.checkIntervalMinutes,
      categories: categories ?? this.categories,
      zrLots: zrLots ?? this.zrLots,
      zrMinLevel: zrMinLevel ?? this.zrMinLevel,
      dashaSystem: dashaSystem ?? this.dashaSystem,
      dashaMinLevel: dashaMinLevel ?? this.dashaMinLevel,
      dashaYearBasis: dashaYearBasis ?? this.dashaYearBasis,
      quietHoursEnabled: quietHoursEnabled ?? this.quietHoursEnabled,
      quietStartHour: quietStartHour ?? this.quietStartHour,
      quietEndHour: quietEndHour ?? this.quietEndHour,
      perChartOverrides: perChartOverrides ?? this.perChartOverrides,
      midpointTargets: midpointTargets ?? this.midpointTargets,
      almanacJobs: almanacJobs ?? this.almanacJobs,
      almanacSiderealAyanamsa: identical(almanacSiderealAyanamsa, _keep)
          ? this.almanacSiderealAyanamsa
          : almanacSiderealAyanamsa as int?,
    );
  }

  factory NotificationPreferences.fromJson(Map<String, dynamic> raw) {
    final catsRaw = (raw['categories'] as Map?)?.cast<String, dynamic>();
    final lotsRaw = (raw['zrLots'] as List?)
            ?.whereType<num>()
            .map((e) => e.toInt())
            .toList() ??
        const [0, 1];
    final overridesRaw = (raw['perChartOverrides'] as Map?) ?? const {};
    final overrides = <String, ChartNotificationOverride>{};
    for (final entry in overridesRaw.entries) {
      if (entry.value is Map) {
        overrides[entry.key.toString()] = ChartNotificationOverride.fromJson(
          (entry.value as Map).cast<String, dynamic>(),
        );
      }
    }
    return NotificationPreferences(
      enabled: raw['enabled'] != false,
      investigatorAlertsEnabled: raw['investigatorAlertsEnabled'] != false,
      defaultLeadDays: (raw['defaultLeadDays'] as num?)?.toInt() ?? 3,
      horizonDays: (raw['horizonDays'] as num?)?.toInt() ?? 21,
      checkIntervalMinutes: (raw['checkIntervalMinutes'] as num?)?.toInt() ?? 60,
      categories: catsRaw != null
          ? NotificationCategorySettings.fromJson(catsRaw)
          : const NotificationCategorySettings(),
      zrLots: lotsRaw,
      zrMinLevel: (raw['zrMinLevel'] as num?)?.toInt() ?? 2,
      dashaSystem: (raw['dashaSystem'] as String?) ?? 'vimshottari',
      dashaMinLevel: (raw['dashaMinLevel'] as num?)?.toInt() ?? 2,
      dashaYearBasis: (raw['dashaYearBasis'] as String?) ?? 'tropical_365_2422',
      quietHoursEnabled: raw['quietHoursEnabled'] == true,
      quietStartHour: (raw['quietStartHour'] as num?)?.toInt() ?? 22,
      quietEndHour: (raw['quietEndHour'] as num?)?.toInt() ?? 7,
      perChartOverrides: overrides,
      midpointTargets: (raw['midpointTargets'] as List?)
              ?.whereType<num>()
              .map((e) => e.toInt())
              .toList() ??
          const [],
      almanacJobs: (raw['almanacJobs'] as List?)?.map((e) => '$e').toList() ??
          const [],
      almanacSiderealAyanamsa: (raw['almanacSiderealAyanamsa'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'investigatorAlertsEnabled': investigatorAlertsEnabled,
        'defaultLeadDays': defaultLeadDays,
        'horizonDays': horizonDays,
        'checkIntervalMinutes': checkIntervalMinutes,
        'categories': categories.toJson(),
        'zrLots': zrLots,
        'zrMinLevel': zrMinLevel,
        'dashaSystem': dashaSystem,
        'dashaMinLevel': dashaMinLevel,
        'dashaYearBasis': dashaYearBasis,
        'quietHoursEnabled': quietHoursEnabled,
        'quietStartHour': quietStartHour,
        'quietEndHour': quietEndHour,
        'perChartOverrides': {
          for (final e in perChartOverrides.entries) e.key: e.value.toJson(),
        },
        'midpointTargets': midpointTargets,
        'almanacJobs': almanacJobs,
        'almanacSiderealAyanamsa': ?almanacSiderealAyanamsa,
      };
}

class AstroAlertItem {
  final String id;
  final String category;
  final String audience; // "personal" | "client"
  final String severity; // "info" | "notable" | "major"
  final String caseId;
  final String chartId;
  final String chartLabel;
  final String title;
  final String body;
  final String eventUtc;
  final double eventJd;
  final String notifyAtUtc;
  final int daysUntil;
  final int? houseNumber;
  final String? signName;
  final String deepLinkUri;
  final bool dismissed;
  final bool delivered;

  /// ARB message keys and raw arguments for [title] and [body], which stay the
  /// core's English fallback (see services/alert_text.dart).
  final String titleKey;
  final String bodyKey;
  final Map<String, String> args;

  const AstroAlertItem({
    required this.id,
    required this.category,
    required this.audience,
    required this.severity,
    required this.caseId,
    required this.chartId,
    required this.chartLabel,
    required this.title,
    required this.body,
    required this.eventUtc,
    required this.eventJd,
    required this.notifyAtUtc,
    required this.daysUntil,
    this.houseNumber,
    this.signName,
    required this.deepLinkUri,
    this.dismissed = false,
    this.delivered = false,
    this.titleKey = '',
    this.bodyKey = '',
    this.args = const {},
  });

  bool get isClientAlert => audience == 'client';

  /// The same alert with its words in the app language.
  AstroAlertItem withText({
    required String title,
    required String body,
    required String chartLabel,
    String? signName,
  }) =>
      AstroAlertItem(
        id: id,
        category: category,
        audience: audience,
        severity: severity,
        caseId: caseId,
        chartId: chartId,
        chartLabel: chartLabel,
        title: title,
        body: body,
        eventUtc: eventUtc,
        eventJd: eventJd,
        notifyAtUtc: notifyAtUtc,
        daysUntil: daysUntil,
        houseNumber: houseNumber,
        signName: signName,
        deepLinkUri: deepLinkUri,
        dismissed: dismissed,
        delivered: delivered,
        titleKey: titleKey,
        bodyKey: bodyKey,
        args: args,
      );

  factory AstroAlertItem.fromJson(Map<String, dynamic> raw) {
    return AstroAlertItem(
      id: (raw['id'] as String?) ?? '',
      category: (raw['category'] as String?) ?? 'lunation',
      audience: (raw['audience'] as String?) ?? 'personal',
      severity: (raw['severity'] as String?) ?? 'info',
      caseId: (raw['caseId'] as String?) ?? '',
      chartId: (raw['chartId'] as String?) ?? '',
      chartLabel: (raw['chartLabel'] as String?) ?? '',
      title: (raw['title'] as String?) ?? '',
      body: (raw['body'] as String?) ?? '',
      eventUtc: (raw['eventUtc'] as String?) ?? '',
      eventJd: (raw['eventJd'] as num?)?.toDouble() ?? 0.0,
      notifyAtUtc: (raw['notifyAtUtc'] as String?) ?? '',
      daysUntil: (raw['daysUntil'] as num?)?.toInt() ?? 0,
      houseNumber: (raw['houseNumber'] as num?)?.toInt(),
      signName: raw['signName'] as String?,
      deepLinkUri: (raw['deepLinkUri'] as String?) ?? '',
      dismissed: raw['dismissed'] == true,
      delivered: raw['delivered'] == true,
      titleKey: (raw['titleKey'] as String?) ?? '',
      bodyKey: (raw['bodyKey'] as String?) ?? '',
      args: {
        for (final e in ((raw['args'] as Map?) ?? const {}).entries)
          '${e.key}': '${e.value}',
      },
    );
  }
}

class MonitoredChartSummary {
  final String caseId;
  final String caseTitle;
  final String chartId;
  final String chartLabel;
  final String subjectDesignation;
  final bool isInvestigator;
  final bool alertsEnabled;
  final bool isLocked;

  const MonitoredChartSummary({
    required this.caseId,
    required this.caseTitle,
    required this.chartId,
    required this.chartLabel,
    required this.subjectDesignation,
    required this.isInvestigator,
    required this.alertsEnabled,
    required this.isLocked,
  });

  factory MonitoredChartSummary.fromJson(Map<String, dynamic> raw) {
    return MonitoredChartSummary(
      caseId: (raw['caseId'] as String?) ?? '',
      caseTitle: (raw['caseTitle'] as String?) ?? '',
      chartId: (raw['chartId'] as String?) ?? '',
      chartLabel: (raw['chartLabel'] as String?) ?? '',
      subjectDesignation: (raw['subjectDesignation'] as String?) ?? 'personal',
      isInvestigator: raw['isInvestigator'] == true,
      alertsEnabled: raw['alertsEnabled'] == true,
      isLocked: raw['isLocked'] == true,
    );
  }
}

class NotificationBusSnapshot {
  final NotificationPreferences preferences;
  final List<MonitoredChartSummary> monitoredCharts;
  final List<AstroAlertItem> alerts;
  final List<AstroAlertItem> dueNow;
  final List<AstroAlertItem> upcomingSchedule;
  final String evaluatedUtc;

  const NotificationBusSnapshot({
    required this.preferences,
    this.monitoredCharts = const [],
    this.alerts = const [],
    this.dueNow = const [],
    this.upcomingSchedule = const [],
    this.evaluatedUtc = '',
  });

  factory NotificationBusSnapshot.fromJson(Map<String, dynamic> raw) {
    List<AstroAlertItem> parseAlerts(String k) {
      final list = (raw[k] as List?) ?? const [];
      return list
          .whereType<Map>()
          .map((e) => AstroAlertItem.fromJson(e.cast<String, dynamic>()))
          .toList();
    }

    final monRaw = (raw['monitoredCharts'] as List?) ?? const [];
    final prefsRaw = (raw['preferences'] as Map?)?.cast<String, dynamic>() ??
        const <String, dynamic>{};
    return NotificationBusSnapshot(
      preferences: NotificationPreferences.fromJson(prefsRaw),
      monitoredCharts: monRaw
          .whereType<Map>()
          .map((e) => MonitoredChartSummary.fromJson(e.cast<String, dynamic>()))
          .toList(),
      alerts: parseAlerts('alerts'),
      dueNow: parseAlerts('dueNow'),
      upcomingSchedule: parseAlerts('upcomingSchedule'),
      evaluatedUtc: (raw['evaluatedUtc'] as String?) ?? '',
    );
  }
}

// ─── Singleton FFI Bridge ─────────────────────────────────────────────────────

DynamicLibrary _openFirstCandidate(List<String> candidates, String libLabel) {
  Object? lastError;
  for (final path in candidates) {
    try {
      return DynamicLibrary.open(path);
    } catch (e) {
      lastError = e;
    }
  }
  throw StateError(
      'Could not locate $libLabel (tried: ${candidates.join(", ")}). '
      'Last error: $lastError');
}

DynamicLibrary _openParabolaDynamicLibrary() {
  if (Platform.isAndroid) {
    return DynamicLibrary.open('libparabola.so');
  } else if (Platform.isIOS) {
    return DynamicLibrary.process();
  } else if (Platform.isLinux) {
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    return _openFirstCandidate([
      '$exeDir/lib/libparabola.so',
      '$exeDir/libparabola.so',
      '../target/release/libparabola.so',
      '../target/debug/libparabola.so',
      'target/release/libparabola.so',
      'target/debug/libparabola.so',
      'libparabola.so',
    ], 'libparabola.so');
  } else if (Platform.isMacOS) {
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    return _openFirstCandidate([
      '$exeDir/../Frameworks/libparabola.dylib',
      '$exeDir/libparabola.dylib',
      '../target/release/libparabola.dylib',
      '../target/debug/libparabola.dylib',
      'target/release/libparabola.dylib',
      'target/debug/libparabola.dylib',
      'libparabola.dylib',
    ], 'libparabola.dylib');
  } else if (Platform.isWindows) {
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    return _openFirstCandidate([
      '$exeDir\\parabola.dll',
      '..\\target\\release\\parabola.dll',
      '..\\target\\debug\\parabola.dll',
      'target\\release\\parabola.dll',
      'target\\debug\\parabola.dll',
      'parabola.dll',
    ], 'parabola.dll');
  }
  throw UnsupportedError('Unsupported platform');
}

dynamic _dispatchIntentPayloadInIsolate(String payloadJson) {
  final lib = _openParabolaDynamicLibrary();
  final dispatchFn = lib
      .lookupFunction<DispatchIntentJsonC, DispatchIntentJsonDart>(
          'dispatch_intent_json');
  final freeFn = lib.lookupFunction<FreeParabolaStringC, FreeParabolaStringDart>(
      'free_parabola_string');
  final ptr = payloadJson.toNativeUtf8();
  try {
    final resPtr = dispatchFn(ptr);
    if (resPtr == nullptr) return null;
    try {
      return jsonDecode(resPtr.toDartString());
    } finally {
      freeFn(resPtr);
    }
  } finally {
    calloc.free(ptr);
  }
}

/// Runs one intent payload on a fresh isolate. Top-level on purpose: a closure
/// built inside a ParabolaBridge method can share a context that holds `this`,
/// and the bridge's DynamicLibrary can't be sent to another isolate (JIT/debug
/// builds then fail every async intent: the Vedic "Computation Notice").
Future<dynamic> dispatchIntentInIsolate(String payload) =>
    Isolate.run(() => _dispatchIntentPayloadInIsolate(payload));

class ParabolaBridge {
  static final ParabolaBridge _instance = ParabolaBridge._internal();
  factory ParabolaBridge() => _instance;

  /// Safe probe for whether the native library can be loaded on this host.
  static bool get isAvailable {
    try {
      ParabolaBridge();
      return true;
    } catch (_) {
      return false;
    }
  }

  late DynamicLibrary _lib;
  late GetChartPlanetsBatchDart _getChartPlanetsBatch;
  late GetBodyNameDart _getBodyName;
  late GetDefaultBodyIdsDart _getDefaultBodyIds;
  late GetChartHousesBatchDart _getChartHousesBatch;
  late GetCityCoordinatesDart _getCityCoordinates;
  late InitAstrologyEngineDart _initAstrologyEngine;
  late ResolveLocalDateTimeJsonDart _resolveLocalDateTimeJson;
  late GetZrPeriodsJsonDart _getZrPeriodsJson;
  late GetZrSubperiodsJsonDart _getZrSubperiodsJson;
  late DispatchIntentJsonDart _dispatchIntentJson;
  late FreeParabolaStringDart _freeParabolaString;

  ParabolaBridge._internal() {
    _init();
  }

  void _init() {
    _lib = _openParabolaDynamicLibrary();

    _getChartPlanetsBatch =
        _lib.lookupFunction<GetChartPlanetsBatchC, GetChartPlanetsBatchDart>(
            'get_chart_planets_batch');
    _getBodyName =
        _lib.lookupFunction<GetBodyNameC, GetBodyNameDart>('get_body_name');
    _getDefaultBodyIds =
        _lib.lookupFunction<GetDefaultBodyIdsC, GetDefaultBodyIdsDart>(
            'get_default_body_ids');
    _getChartHousesBatch =
        _lib.lookupFunction<GetChartHousesBatchC, GetChartHousesBatchDart>(
            'get_chart_houses_batch');
    _getCityCoordinates =
        _lib.lookupFunction<GetCityCoordinatesC, GetCityCoordinatesDart>(
            'get_city_coordinates');
    _initAstrologyEngine =
        _lib.lookupFunction<InitAstrologyEngineC, InitAstrologyEngineDart>(
            'init_astrology_engine');
    _resolveLocalDateTimeJson =
        _lib.lookupFunction<ResolveLocalDateTimeJsonC, ResolveLocalDateTimeJsonDart>(
            'resolve_local_datetime_json');
    _getZrPeriodsJson =
        _lib.lookupFunction<GetZrPeriodsJsonC, GetZrPeriodsJsonDart>(
            'get_zr_periods_json');
    _getZrSubperiodsJson =
        _lib.lookupFunction<GetZrSubperiodsJsonC, GetZrSubperiodsJsonDart>(
            'get_zr_subperiods_json');
    _dispatchIntentJson =
        _lib.lookupFunction<DispatchIntentJsonC, DispatchIntentJsonDart>(
            'dispatch_intent_json');
    _freeParabolaString =
        _lib.lookupFunction<FreeParabolaStringC, FreeParabolaStringDart>(
            'free_parabola_string');

    if (!Platform.isAndroid && !Platform.isIOS) {
      final dataDir = Directory('../data').existsSync() ? '../data' : 'data';
      final dataDirPtr = dataDir.toNativeUtf8();
      try {
        _initAstrologyEngine(dataDirPtr);
      } finally {
        calloc.free(dataDirPtr);
      }
    }
  }

  // ─── Intent Bus Dispatch ────────────────────────────────────────────────────

  /// Dispatches any single-string intent or JSON `Command` map through the
  /// core FFI intent bus (`dispatch_intent_json`) and returns the decoded
  /// `CommandResult` JSON value.
  dynamic dispatchIntent(dynamic commandOrString) {
    ReportDiagnostics.instance.recordIntent(commandOrString);
    final payload = commandOrString is String
        ? commandOrString
        : jsonEncode(commandOrString);
    final ptr = payload.toNativeUtf8();
    try {
      final resPtr = _dispatchIntentJson(ptr);
      return _decodeAndFree(resPtr);
    } finally {
      calloc.free(ptr);
    }
  }

  /// Dispatches heavy intents (such as Argon2id Vault unlock/decryption or large
  /// backup restores) in a background isolate so the Flutter UI thread never stalls.
  Future<dynamic> dispatchIntentAsync(dynamic commandOrString) async {
    ReportDiagnostics.instance.recordIntent(commandOrString);
    final payload = commandOrString is String
        ? commandOrString
        : jsonEncode(commandOrString);
    if (Platform.environment['FLUTTER_TEST'] == 'true') {
      return Future<dynamic>.microtask(() => dispatchIntent(payload));
    }
    return dispatchIntentInIsolate(payload);
  }

  // ─── Body & System Registry ─────────────────────────────────────────────────

  List<int>? _defaultBodyIds;
  Map<String, dynamic>? _cachedCatalog;

  List<int> get defaultBodyIds {
    final cached = _defaultBodyIds;
    if (cached != null) return cached;
    const maxLen = 64;
    final buf = calloc<Int32>(maxLen);
    try {
      final n = _getDefaultBodyIds(buf, maxLen);
      final ids = List.generate(n, (i) => buf[i]);
      _defaultBodyIds = ids;
      return ids;
    } finally {
      calloc.free(buf);
    }
  }

  String bodyName(int bodyId) {
    final ptr = _getBodyName(bodyId);
    if (ptr == nullptr) return 'Body$bodyId';
    final name = ptr.toDartString();
    _freeParabolaString(ptr);
    return name;
  }

  Map<String, dynamic>? getSystemCatalog() {
    if (_cachedCatalog != null) return _cachedCatalog;
    final res = dispatchIntent('GetSystemCatalog');
    if (res is Map && res['SystemCatalog'] is Map) {
      final catalog =
          (res['SystemCatalog']['catalog'] as Map?)?.cast<String, dynamic>();
      _cachedCatalog = catalog;
      return catalog;
    }
    return null;
  }

  (Pointer<Int32>, int) _marshalBodyIds(List<int>? bodyIds) {
    if (bodyIds == null || bodyIds.isEmpty) return (nullptr, 0);
    final ptr = calloc<Int32>(bodyIds.length);
    for (var i = 0; i < bodyIds.length; i++) {
      ptr[i] = bodyIds[i];
    }
    return (ptr, bodyIds.length);
  }

  // ─── City Search & Local DateTime Resolution ────────────────────────────────

  List<Map<String, dynamic>> searchCities(String query, {int limit = 15}) {
    if (query.trim().isEmpty) return const [];
    final res = dispatchIntent({
      'SearchCities': {'query': query, 'limit': limit},
    });
    if (res is Map && res['Cities'] is Map) {
      final raw = res['Cities']['cities'] as List?;
      return raw?.cast<Map<String, dynamic>>() ?? const [];
    }
    return const [];
  }

  ({double lat, double lon})? getCityCoordinates(String cityName) {
    final namePtr = cityName.toNativeUtf8();
    final outLat = calloc<Double>(1);
    final outLon = calloc<Double>(1);
    try {
      final found = _getCityCoordinates(namePtr, outLat, outLon) != 0;
      return found ? (lat: outLat[0], lon: outLon[0]) : null;
    } finally {
      calloc.free(namePtr);
      calloc.free(outLat);
      calloc.free(outLon);
    }
  }

  ({double jdUt, double lat, double lon, String timezone})?
      _parseResolvedDateTime(dynamic decoded) {
    if (decoded is! Map) return null;
    final jd = decoded['jdUt'];
    final la = decoded['lat'];
    final lo = decoded['lon'];
    final tz = decoded['timezone'];
    if (jd is! num || la is! num || lo is! num || tz is! String) return null;
    return (
      jdUt: jd.toDouble(),
      lat: la.toDouble(),
      lon: lo.toDouble(),
      timezone: tz,
    );
  }

  ({double jdUt, double lat, double lon, String timezone})? resolveLocalDateTime({
    required int year,
    required int month,
    required int day,
    required int hour,
    required int minute,
    required int second,
    required String locationName,
  }) {
    final res = dispatchIntent({
      'ResolveLocalDateTime': {
        'year': year,
        'month': month,
        'day': day,
        'hour': hour,
        'minute': minute,
        'second': second,
        'location_name': locationName,
      },
    });
    if (res is Map) {
      final parsed = _parseResolvedDateTime(res['ResolvedDateTime']);
      if (parsed != null) return parsed;
    }
    // Fallback to direct FFI function if needed
    final namePtr = locationName.toNativeUtf8();
    try {
      final result = _resolveLocalDateTimeJson(
          year, month, day, hour, minute, second, namePtr);
      return _parseResolvedDateTime(_decodeAndFree(result));
    } finally {
      calloc.free(namePtr);
    }
  }

  // ─── Full Chart Analysis & Batch Planets / Houses ───────────────────────────

  Map<String, dynamic>? getChartAnalysis({
    required double jdUt,
    required double lat,
    required double lon,
    String hsys = 'W',
    int? siderealAyanamsa,
    Map<String, dynamic>? siderealConfig,
    List<int>? bodyIds,
    Map<String, dynamic>? chartOptions,
  }) =>
      _dispatchMap(
        {
          'GetChartAnalysis': {
            'jd_ut': jdUt,
            'lat': lat,
            'lon': lon,
            'hsys': hsys,
            'sidereal_ayanamsa': siderealAyanamsa,
            'body_ids': bodyIds ?? const <int>[],
            'sidereal_config': ?siderealConfig,
            'options': ?chartOptions,
          },
        },
        'ChartAnalysis',
        'analysis',
        siderealConfig != null,
      );

  Map<String, dynamic>? getVargaChart({
    required double jdUt,
    required double lat,
    required double lon,
    String hsys = 'W',
    int? siderealAyanamsa = 1,
    Map<String, dynamic>? siderealConfig,
    List<int>? bodyIds,
    Map<String, dynamic>? chartOptions,
    String division = 'D9',
    Map<String, dynamic>? conventions,
  }) =>
      _dispatchMap(
        {
          'GetVargaChart': {
            'jd_ut': jdUt,
            'lat': lat,
            'lon': lon,
            'hsys': hsys,
            'sidereal_ayanamsa': siderealAyanamsa,
            'body_ids': bodyIds ?? const <int>[],
            'sidereal_config': ?siderealConfig,
            'options': ?chartOptions,
            'division': division.toUpperCase(),
            if (conventions != null && conventions.isNotEmpty)
              'conventions': conventions,
          },
        },
        'ChartAnalysis',
        'analysis',
        siderealConfig != null,
      );

  /// Transits projected onto a saved chart's divisional (varga) chart:
  /// houses from the varga lagna, conjunctions, and ingress times.
  Map<String, dynamic>? transitVargaOverlay({
    required String caseId,
    required String chartId,
    required String varga,
    required double date,
    double windowDays = 365.0,
  }) =>
      _dispatchMap(
        {
          'TransitVargaOverlay': {
            'case_id': caseId,
            'chart_id': chartId,
            'varga': varga.toUpperCase(),
            'date': date,
            'window_days': windowDays,
          },
        },
        'VargaTransitOverlay',
        'report',
      );

  /// The optional full MPCORB asteroid catalogue: installed?, size, where to download it.
  Map<String, dynamic>? getAsteroidCatalogStatus() =>
      _dispatchMap('GetAsteroidCatalogStatus', 'AsteroidCatalogStatus', 'status', false);

  /// Verifies and installs the shards downloaded into the status's `stagingDir`.
  Future<Map<String, dynamic>> installAsteroidCatalog() async {
    final res = await dispatchIntentAsync('InstallAsteroidCatalog');
    if (res is Map && res['AsteroidCatalogStatus'] is Map) {
      return ((res['AsteroidCatalogStatus'] as Map)['status'] as Map).cast<String, dynamic>();
    }
    throw StateError(_extractErrorReason(res) ?? 'Could not install the asteroid catalogue');
  }

  Map<String, dynamic>? removeAsteroidCatalog() =>
      _dispatchMap('RemoveAsteroidCatalog', 'AsteroidCatalogStatus', 'status', false);

  ({List<Map<String, dynamic>> asteroids, int totalCount}) getAsteroidCatalog({
    String? tier,
    String? query,
    String? orbitClass,
    int? limit,
  }) {
    final m = _dispatchMap(
      {
        'GetAsteroidCatalog': {
          'tier': ?tier,
          if (query != null && query.trim().isNotEmpty) 'query': query.trim(),
          if (orbitClass != null && orbitClass.trim().isNotEmpty)
            'orbit_class': orbitClass.trim(),
          'limit': ?limit,
        },
      },
      'AsteroidCatalogResult',
    );
    final raw = (m?['asteroids'] as List?) ?? const [];
    final list = raw.map((e) => (e as Map).cast<String, dynamic>()).toList();
    final total = ((m?['totalCount'] ?? m?['total_count']) as num?)?.toInt() ?? list.length;
    return (asteroids: list, totalCount: total);
  }

  Map<String, dynamic>? computeAsteroidPositions({
    required double jdUt,
    required double lat,
    required double lon,
    String hsys = 'W',
    int? siderealAyanamsa,
    String? tier,
    List<int>? asteroidIds,
    double? orbDeg,
    bool? conjunctionsOnly,
    List<int>? pinnedIds,
    List<int>? bodyIds,
    bool includeContacts = true,
    Map<String, dynamic>? siderealConfig,
    Map<String, dynamic>? chartOptions,
  }) =>
      _dispatchMap(
        {
          'ComputeAsteroidPositions': {
            'jd_ut': jdUt,
            'lat': lat,
            'lon': lon,
            'hsys': hsys,
            'sidereal_ayanamsa': siderealAyanamsa,
            'tier': ?tier,
            'asteroid_ids': asteroidIds ?? const <int>[],
            'orb_deg': ?orbDeg,
            'conjunctions_only': ?conjunctionsOnly,
            'pinned_ids': pinnedIds ?? const <int>[],
            'body_ids': bodyIds ?? const <int>[],
            'include_contacts': includeContacts,
            'sidereal_config': ?siderealConfig,
            'options': ?chartOptions,
          },
        },
        'AsteroidPositionsResult',
        'result',
      );

  Map<String, dynamic>? getArabicParts({
    required double jdUt,
    required double lat,
    required double lon,
    String hsys = 'W',
    int? siderealAyanamsa,
    String? query,
    String? category,
    bool traditionalOnly = false,
    String? lotPolarityMode,
    List<String>? includeIds,
    List<int>? bodyIds,
    Map<String, dynamic>? siderealConfig,
    Map<String, dynamic>? chartOptions,
  }) =>
      _dispatchMap(
        {
          'GetArabicParts': {
            'jd_ut': jdUt,
            'lat': lat,
            'lon': lon,
            'hsys': hsys,
            'sidereal_ayanamsa': siderealAyanamsa,
            'query': query,
            'category': category,
            'traditional_only': traditionalOnly,
            'lot_polarity_mode': lotPolarityMode,
            'include_ids': includeIds ?? const <String>[],
            'body_ids': bodyIds ?? const <int>[],
            'sidereal_config': ?siderealConfig,
            'options': ?chartOptions,
          },
        },
        'ArabicPartsResult',
        'result',
      );

  Map<String, dynamic>? getFixedStars({
    required double jdUt,
    required double lat,
    required double lon,
    String hsys = 'W',
    int? siderealAyanamsa,
    String? catalog,
    double? orbDeg,
    bool? conjunctionsOnly,
    double? maxMagnitude,
    List<String>? pinnedIds,
    List<int>? bodyIds,
    Map<String, dynamic>? siderealConfig,
    Map<String, dynamic>? chartOptions,
  }) =>
      _dispatchMap(
        {
          'GetFixedStars': {
            'jd_ut': jdUt,
            'lat': lat,
            'lon': lon,
            'hsys': hsys,
            'sidereal_ayanamsa': siderealAyanamsa,
            'catalog': catalog,
            'orb_deg': orbDeg,
            'conjunctions_only': conjunctionsOnly,
            'max_magnitude': maxMagnitude,
            'pinned_ids': pinnedIds ?? const <String>[],
            'body_ids': bodyIds ?? const <int>[],
            'sidereal_config': ?siderealConfig,
            'options': ?chartOptions,
          },
        },
        'FixedStarsResult',
        'result',
      );

  Map<String, List<Map<String, dynamic>>> getChartPlanetsBatch(
      List<double> jdUts, {List<int>? bodyIds}) {
    final int nJds = jdUts.length;
    if (nJds == 0) return {};

    final ids = bodyIds ?? defaultBodyIds;
    final nBodies = ids.length;
    if (nBodies == 0) return {};

    final pJdUts = calloc<Double>(nJds);
    final pBodyIds = calloc<Int32>(nBodies);
    final outLons = calloc<Double>(nBodies * nJds);
    final outLats = calloc<Double>(nBodies * nJds);
    final outDists = calloc<Double>(nBodies * nJds);

    try {
      for (int i = 0; i < nJds; i++) {
        pJdUts[i] = jdUts[i];
      }
      for (int i = 0; i < nBodies; i++) {
        pBodyIds[i] = ids[i];
      }
      final count = _getChartPlanetsBatch(
          pJdUts, nJds, outLons, outLats, outDists, pBodyIds, nBodies);
      final result = <String, List<Map<String, dynamic>>>{};

      for (int i = 0; i < count; i++) {
        final name = bodyName(ids[i]);
        final positions = <Map<String, dynamic>>[];
        for (int j = 0; j < nJds; j++) {
          final idx = i * nJds + j;
          positions.add({
            'lon': outLons[idx],
            'lat': outLats[idx],
            'dist': outDists[idx],
          });
        }
        result[name] = positions;
      }
      return result;
    } finally {
      calloc.free(pJdUts);
      calloc.free(pBodyIds);
      calloc.free(outLons);
      calloc.free(outLats);
      calloc.free(outDists);
    }
  }

  List<Map<String, List<double>>> getChartHousesBatch(
      List<double> jdUts, List<double> lats, List<double> lons, String hsys) {
    final int nJds = jdUts.length;
    if (nJds == 0) return [];
    if (lats.length < nJds || lons.length < nJds) {
      throw ArgumentError(
        'getChartHousesBatch: lats (${lats.length}) and lons (${lons.length}) must be >= jdUts ($nJds)',
      );
    }

    final hsysCode = hsys.isNotEmpty ? hsys.codeUnitAt(0) : 87;
    final pJdUts = calloc<Double>(nJds);
    final pLats = calloc<Double>(nJds);
    final pLons = calloc<Double>(nJds);
    final outCusps = calloc<Double>(13 * nJds);
    final outAscmc = calloc<Double>(10 * nJds);

    try {
      for (int i = 0; i < nJds; i++) {
        pJdUts[i] = jdUts[i];
        pLats[i] = lats[i];
        pLons[i] = lons[i];
      }
      final count = _getChartHousesBatch(
          pJdUts, pLats, pLons, hsysCode, nJds, outCusps, outAscmc);
      final result = <Map<String, List<double>>>[];

      for (int i = 0; i < count; i++) {
        result.add({
          'cusps': List.generate(13, (j) => outCusps[i * 13 + j]),
          'ascmc': List.generate(10, (j) => outAscmc[i * 10 + j]),
        });
      }
      return result;
    } finally {
      calloc.free(pJdUts);
      calloc.free(pLats);
      calloc.free(pLons);
      calloc.free(outCusps);
      calloc.free(outAscmc);
    }
  }

  // ─── ZR / ACG / Lunations / Diagnostics ─────────────────────────────────────

  dynamic _decodeAndFree(Pointer<Utf8> ptr) {
    if (ptr == nullptr) return null;
    try {
      return jsonDecode(ptr.toDartString());
    } finally {
      _freeParabolaString(ptr);
    }
  }

  Map<String, dynamic>? getZrPeriods({
    required double jdUt,
    required double lat,
    required double lon,
    String hsys = 'P',
    double spanYears = 100.0,
    bool useSpirit = false,
    int? lotIndex,
    int? siderealAyanamsa,
    Map<String, dynamic>? siderealConfig,
    List<int>? bodyIds,
  }) {
    if (lotIndex != null || siderealAyanamsa != null || siderealConfig != null) {
      final resolvedLot = lotIndex ?? (useSpirit ? 1 : 0);
      final res = dispatchIntent({
        'GetZrPeriods': {
          'jd_ut': jdUt,
          'lat': lat,
          'lon': lon,
          'hsys': hsys,
          'span_years': spanYears,
          'use_spirit': resolvedLot == 1,
          'lot_index': resolvedLot,
          'body_ids': bodyIds ?? const <int>[],
          'sidereal_ayanamsa': ?siderealAyanamsa,
          'sidereal_config': ?siderealConfig,
        },
      });
      if (res is Map && res['ZrPeriods'] is Map) {
        return (res['ZrPeriods'] as Map).cast<String, dynamic>();
      }
      final err = _extractErrorReason(res);
      if (err != null && siderealConfig != null) {
        throw StateError(err);
      }
      return null;
    }

    final hsysCode = hsys.isNotEmpty ? hsys.codeUnitAt(0) : 80;
    final (bodyIdsPtr, nBodies) = _marshalBodyIds(bodyIds);
    try {
      final result = _getZrPeriodsJson(
          jdUt, lat, lon, hsysCode, spanYears, useSpirit ? 1 : 0, bodyIdsPtr, nBodies);
      return (_decodeAndFree(result) as Map?)?.cast<String, dynamic>();
    } finally {
      if (bodyIdsPtr != nullptr) calloc.free(bodyIdsPtr);
    }
  }

  List<Map<String, dynamic>> getZrSubperiods({
    required double parentStartJd,
    required double parentEndJd,
    required String parentSign,
    required int level,
  }) {
    final signPtr = parentSign.toNativeUtf8();
    try {
      final result = _getZrSubperiodsJson(parentStartJd, parentEndJd, signPtr, level);
      final decoded = _decodeAndFree(result) as List?;
      return decoded?.cast<Map<String, dynamic>>() ?? const [];
    } finally {
      calloc.free(signPtr);
    }
  }

  Map<String, dynamic>? getAcgMapData({
    required double jdUt,
    double maxOrbDeg = 5.0,
    List<int>? bodyIds,
  }) =>
      _dispatchMap(
        {
          'GetAcgMapData': {
            'jd_ut': jdUt,
            'max_orb_deg': maxOrbDeg,
            'body_ids': bodyIds ?? const <int>[],
          },
        },
        'AcgMapData',
        'map',
        false,
      );

  List<Map<String, dynamic>> getAcgParans({
    required double jdUt,
    List<int>? bodyIds,
  }) =>
      _dispatchList(
        {
          'GetAcgParans': {
            'jd_ut': jdUt,
            'body_ids': bodyIds ?? const <int>[],
          },
        },
        'AcgParans',
        'parans',
        throwOnError: false,
      );

  Map<String, dynamic>? explainAcgFeature({
    required String topic,
    String? planetA,
    String? angleA,
    String? planetB,
    String? angleB,
    double? latDeg,
  }) =>
      _dispatchMap(
        {
          'ExplainAcgFeature': {
            'topic': topic,
            'planet_a': ?planetA,
            'angle_a': ?angleA,
            'planet_b': ?planetB,
            'angle_b': ?angleB,
            'lat_deg': ?latDeg,
          },
        },
        'AcgExplanation',
        'explanation',
        false,
      );

  Map<String, dynamic>? getLunationContext({
    required double jdEvent,
    double daysBefore = 60.0,
    double daysAfter = 60.0,
    int? siderealAyanamsa,
    Map<String, dynamic>? siderealConfig,
  }) =>
      _dispatchMap(
        {
          'GetLunationContext': {
            'jd_event': jdEvent,
            'days_before': daysBefore,
            'days_after': daysAfter,
            'sidereal_ayanamsa': ?siderealAyanamsa,
            'sidereal_config': ?siderealConfig,
          },
        },
        'LunationContext',
        'context',
        false,
      );

  // ── Investigative Case Vault Intents ───────────────────────────────────────

  List<Map<String, dynamic>> listCases() =>
      _dispatchList('ListCases', 'CasesList', 'cases', throwOnError: false);

  Map<String, dynamic>? getCase(String caseId) =>
      _dispatchMap({'GetCase': {'case_id': caseId}}, 'CaseDetail', 'case', false);

  /// Finds a saved chart by a name someone says, such as "Noah Kahan".
  Map<String, dynamic>? findCase(String query) =>
      _dispatchMap({'FindCase': {'query': query}}, 'CaseDetail', 'case', false);

  Map<String, dynamic>? createCase({
    required String title,
    String category = 'person',
    String summary = '',
    List<String> tags = const [],
    String? subjectPronouns,
    Map<String, dynamic>? initialChart,
  }) =>
      _dispatchMap(
        {
          'CreateCase': {
            'title': title,
            'category': category,
            'summary': summary,
            'tags': tags,
            'subject_pronouns': ?subjectPronouns,
            'initial_chart': ?initialChart,
          },
        },
        'CaseDetail',
        'case',
        false,
      );

  Map<String, dynamic>? updateCaseMeta({
    required String caseId,
    String? title,
    String? category,
    String? summary,
    List<String>? tags,
    String? primaryChartId,
  }) =>
      _dispatchMap(
        {
          'UpdateCaseMeta': {
            'case_id': caseId,
            'title': ?title,
            'category': ?category,
            'summary': ?summary,
            'tags': ?tags,
            'primary_chart_id': ?primaryChartId,
          },
        },
        'CaseDetail',
        'case',
        false,
      );

  bool deleteCase(String caseId) {
    final res = dispatchIntent({'DeleteCase': {'case_id': caseId}});
    return res is Map && res['Success'] != null;
  }

  Map<String, dynamic>? upsertCaseChart({
    required String caseId,
    required Map<String, dynamic> chart,
  }) =>
      _dispatchMap(
        {'UpsertCaseChart': {'case_id': caseId, 'chart': chart}},
        'CaseDetail',
        'case',
        false,
      );

  Map<String, dynamic>? deleteCaseChart({
    required String caseId,
    required String chartId,
  }) =>
      _dispatchMap(
        {'DeleteCaseChart': {'case_id': caseId, 'chart_id': chartId}},
        'CaseDetail',
        'case',
        false,
      );

  Map<String, dynamic>? upsertCaseNote({
    required String caseId,
    String? noteId,
    required String title,
    required String content,
    String? linkedChartId,
    bool pinned = false,
  }) =>
      _dispatchMap(
        {
          'UpsertCaseNote': {
            'case_id': caseId,
            'note_id': ?noteId,
            'title': title,
            'content': content,
            'linked_chart_id': ?linkedChartId,
            'pinned': pinned,
          },
        },
        'CaseDetail',
        'case',
        false,
      );

  /// Replaces a case's family-tree links; throws the core's validation message
  /// (unknown chart, cycle, third parent, ...) as a [StateError].
  Map<String, dynamic> setCaseFamilyLinks({
    required String caseId,
    required List<Map<String, dynamic>> links,
  }) =>
      _dispatchMapRequired(
        {
          'SetCaseFamilyLinks': {'case_id': caseId, 'links': links},
        },
        'CaseDetail',
        field: 'case',
        fallbackError: 'Could not save the family tree',
      );

  /// Shows a chart of [sourceCaseId] in [caseId] too, without copying it (one
  /// chart, many cases). Throws the core's message as a [StateError].
  Map<String, dynamic> linkChartToCase({
    required String caseId,
    required String sourceCaseId,
    required String chartId,
  }) =>
      _dispatchMapRequired(
        {
          'LinkChartToCase': {'case_id': caseId, 'source_case_id': sourceCaseId, 'chart_id': chartId},
        },
        'CaseDetail',
        field: 'case',
        fallbackError: 'Could not add the chart to this case',
      );

  /// Removes a linked chart from [caseId]; its home case keeps it.
  Map<String, dynamic> unlinkChartFromCase({required String caseId, required String chartId}) =>
      _dispatchMapRequired(
        {
          'UnlinkChartFromCase': {'case_id': caseId, 'chart_id': chartId},
        },
        'CaseDetail',
        field: 'case',
        fallbackError: 'Could not remove the chart from this case',
      );

  /// Every unlocked chart in the vault once, as `{caseId, caseTitle, caseCategory, chart}`.
  List<Map<String, dynamic>> listVaultCharts() =>
      _dispatchList('ListVaultCharts', 'VaultCharts', 'charts', throwOnError: false);

  /// Generations per chart and placements repeating across generations.
  Future<Map<String, dynamic>> getCaseFamilyPatterns(String caseId) async {
    final res = await dispatchIntentAsync({
      'GetCaseFamilyPatterns': {'case_id': caseId},
    });
    if (res is Map && res['CaseFamilyPatterns'] is Map) {
      return (res['CaseFamilyPatterns'] as Map).cast<String, dynamic>();
    }
    throw StateError(_extractErrorReason(res) ?? 'Could not read family patterns');
  }

  /// Creates or replaces a case spreadsheet; throws the core's message on failure.
  Map<String, dynamic> upsertCaseSheet({
    required String caseId,
    String? sheetId,
    required String title,
    required List<String> columns,
    required List<List<String>> rows,
    /// `{url, format, lastFetchedUtc}` when the sheet is connected to a feed.
    Map<String, dynamic>? source,
  }) =>
      _dispatchMapRequired(
        {
          'UpsertCaseSheet': {
            'case_id': caseId,
            'sheet_id': ?sheetId,
            'title': title,
            'columns': columns,
            'rows': rows,
            'source': ?source,
          },
        },
        'CaseDetail',
        field: 'case',
        fallbackError: 'Could not save the sheet',
      );

  Map<String, dynamic>? deleteCaseSheet({required String caseId, required String sheetId}) =>
      _dispatchMap(
        {'DeleteCaseSheet': {'case_id': caseId, 'sheet_id': sheetId}},
        'CaseDetail',
        'case',
        false,
      );

  /// Sun altitude, twilight phase, rise/set, dawn/dusk and lots under both sects.
  Map<String, dynamic>? getTwilightReport({required double jdUt, required double lat, required double lon}) {
    final res = dispatchIntent({
      'GetTwilightReport': {'jd_ut': jdUt, 'lat': lat, 'lon': lon},
    });
    if (res is Map && res['TwilightReport'] is Map) {
      final r = (res['TwilightReport'] as Map)['report'];
      return r is Map ? Map<String, dynamic>.from(r) : null;
    }
    return null;
  }

  /// Stations, ingresses, new / full Moons, eclipses and (with a place) heliacal events and
  /// occultations between two dates; eclipses carry local visibility when a place is given.
  Future<List<Map<String, dynamic>>> getSkyEvents({
    required double jdStart,
    required double jdEnd,
    List<String> kinds = const [],
    double? lat,
    double? lon,
    double? altM,
  }) async {
    final res = await dispatchIntentAsync({
      'GetSkyEvents': {
        'jd_start': jdStart,
        'jd_end': jdEnd,
        'kinds': kinds,
        if (lat != null && lon != null) ...{'lat': lat, 'lon': lon, 'alt_m': ?altM},
      },
    });
    if (res is Map && res['SkyEvents'] is Map) {
      return asMapList((res['SkyEvents'] as Map)['events']);
    }
    throw StateError(_extractErrorReason(res) ?? 'Could not scan sky events');
  }

  /// Planting-by-the-signs pages, one per local day from [start] ("YYYY-MM-DD") in [tz].
  Future<List<Map<String, dynamic>>> getAlmanac({
    required String start,
    required int days,
    required String tz,
    int? siderealAyanamsa,
  }) async {
    final res = await dispatchIntentAsync({
      'GetAlmanac': {'start': start, 'days': days, 'tz': tz, 'sidereal_ayanamsa': ?siderealAyanamsa},
    });
    if (res is Map && res['Almanac'] is Map) return asMapList((res['Almanac'] as Map)['days']);
    throw StateError(_extractErrorReason(res) ?? 'Could not read the almanac');
  }

  /// The almanac's best days for one job, best first.
  Future<List<Map<String, dynamic>>> findAlmanacBestDays({
    required String job,
    required String start,
    required int days,
    required String tz,
    int? siderealAyanamsa,
    int limit = 8,
  }) async {
    final res = await dispatchIntentAsync({
      'FindAlmanacBestDays': {
        'job': job,
        'start': start,
        'days': days,
        'tz': tz,
        'sidereal_ayanamsa': ?siderealAyanamsa,
        'limit': limit,
      },
    });
    if (res is Map && res['AlmanacBestDays'] is Map) return asMapList((res['AlmanacBestDays'] as Map)['days']);
    throw StateError(_extractErrorReason(res) ?? 'Could not find best days');
  }

  /// One night at a place (local noon to local noon around [jdUt]): Sun and Moon times, the
  /// truly dark window, the Milky Way core and the planets that are up.
  Future<Map<String, dynamic>> getNightSky({
    required double jdUt,
    required double lat,
    required double lon,
  }) async {
    final res = await dispatchIntentAsync({
      'GetNightSky': {'jd_ut': jdUt, 'lat': lat, 'lon': lon},
    });
    final r = res is Map && res['NightSky'] is Map ? (res['NightSky'] as Map)['report'] : null;
    if (r is Map) return Map<String, dynamic>.from(r);
    throw StateError(_extractErrorReason(res) ?? 'Could not read the night sky');
  }

  /// Planet parades, meteor showers, Milky Way nights, new-moon weekends, local eclipses,
  /// occultations and lunations between two dates at a place, in date order.
  Future<List<Map<String, dynamic>>> getStargazingOutlook({
    required double jdStart,
    required double jdEnd,
    required double lat,
    required double lon,
    int minPlanets = 4,
    List<String> kinds = const [],
  }) async {
    final res = await dispatchIntentAsync({
      'GetStargazingOutlook': {
        'jd_start': jdStart,
        'jd_end': jdEnd,
        'lat': lat,
        'lon': lon,
        'min_planets': minPlanets,
        'kinds': kinds,
      },
    });
    if (res is Map && res['StargazingOutlook'] is Map) {
      return asMapList((res['StargazingOutlook'] as Map)['events']);
    }
    throw StateError(_extractErrorReason(res) ?? 'Could not scan the coming nights');
  }

  /// `{sampleRate, channels, durationSec, peaks: [[min, max], …]}` of an audio file.
  Future<Map<String, dynamic>> probeAudio(String path, {int buckets = 400}) async {
    final res = await dispatchIntentAsync({
      'ProbeAudio': {'path': path, 'buckets': buckets},
    });
    if (res is Map && res['AudioProbed'] is Map) {
      return ((res['AudioProbed'] as Map)['info'] as Map).cast<String, dynamic>();
    }
    throw StateError(_extractErrorReason(res) ?? 'Could not read the audio file');
  }

  /// Renders an audio project (clips, fades, tones, overlays) to [outputPath];
  /// returns `{path, durationSec, bytes, peakDbfs}`.
  Future<Map<String, dynamic>> renderAudio(
      Map<String, dynamic> project, String outputPath) async {
    final res = await dispatchIntentAsync({
      'RenderAudio': {'project': project, 'output_path': outputPath},
    });
    if (res is Map && res['AudioRendered'] is Map) {
      return ((res['AudioRendered'] as Map)['result'] as Map).cast<String, dynamic>();
    }
    throw StateError(_extractErrorReason(res) ?? 'Could not render the audio');
  }

  /// One row per case chart with the requested fields (see `kChartSheetFields`).
  Future<Map<String, dynamic>> buildCaseChartSheet({
    required String caseId,
    required List<String> fields,
  }) async {
    final res = await dispatchIntentAsync({
      'BuildCaseChartSheet': {'case_id': caseId, 'fields': fields},
    });
    if (res is Map && res['CaseChartSheet'] is Map) {
      return (res['CaseChartSheet'] as Map).cast<String, dynamic>();
    }
    throw StateError(_extractErrorReason(res) ?? 'Could not build the sheet');
  }

  Map<String, dynamic>? deleteCaseNote({
    required String caseId,
    required String noteId,
  }) =>
      _dispatchMap(
        {'DeleteCaseNote': {'case_id': caseId, 'note_id': noteId}},
        'CaseDetail',
        'case',
        false,
      );

  Map<String, dynamic>? saveCaseZrPage({
    required String caseId,
    String? zrId,
    required String title,
    required String chartId,
    required int lotIndex,
    required String lotName,
    double spanYears = 100.0,
    List<String> expandedKeys = const [],
    String notes = '',
  }) =>
      _dispatchMap(
        {
          'SaveCaseZrPage': {
            'case_id': caseId,
            'zr_id': ?zrId,
            'title': title,
            'chart_id': chartId,
            'lot_index': lotIndex,
            'lot_name': lotName,
            'span_years': spanYears,
            'expanded_keys': expandedKeys,
            'notes': notes,
          },
        },
        'CaseDetail',
        'case',
        false,
      );

  Map<String, dynamic>? deleteCaseZrPage({
    required String caseId,
    required String zrId,
  }) =>
      _dispatchMap(
        {'DeleteCaseZrPage': {'case_id': caseId, 'zr_id': zrId}},
        'CaseDetail',
        'case',
        false,
      );

  Map<String, dynamic>? attachCaseMedia({
    required String caseId,
    required String sourcePath,
    String caption = '',
    String? displayName,
  }) =>
      _dispatchMap(
        {
          'AttachCaseMedia': {
            'case_id': caseId,
            'source_path': sourcePath,
            'caption': caption,
            if (displayName != null && displayName.trim().isNotEmpty)
              'display_name': displayName.trim(),
          },
        },
        'CaseDetail',
        'case',
        false,
      );

  Map<String, dynamic>? deleteCaseMedia({
    required String caseId,
    required String mediaId,
  }) =>
      _dispatchMap(
        {'DeleteCaseMedia': {'case_id': caseId, 'media_id': mediaId}},
        'CaseDetail',
        'case',
        false,
      );

  /// Wall-clock time at a zone or place for a UT Julian Day (zone: [timezone],
  /// else the nearest city to [lat]/[lon], else UTC). Keys: timezone,
  /// abbreviation, utcOffsetMinutes, year, month, day, hour, minute, second, weekday.
  Map<String, dynamic>? localTimeAt(double jdUt,
          {String? timezone, double? lat, double? lon}) =>
      _dispatchMap(
        {
          'LocalTimeAt': {
            'jd_ut': jdUt,
            'timezone': ?timezone,
            'lat': ?lat,
            'lon': ?lon,
          },
        },
        'LocalTime',
        'info',
      );

  /// Reads typed date/time text ("Dec 2 2026 6:12 pm", "12/2/98", "JD 2451545",
  /// "tomorrow noon EST"…) as a UT Julian Day. [context] may carry timezone,
  /// locationName, lat, lon, deviceOffsetMinutes and order ('mdy' | 'dmy').
  /// Throws a [StateError] with a readable reason when the text can't be read.
  Map<String, dynamic> parseDateTimeInput(String raw,
      {Map<String, dynamic> context = const {}}) {
    final res = dispatchIntent({
      'ParseDateTimeInput': {'raw': raw, 'context': context},
    });
    if (res is Map && res['DateTimeInputResolved'] is Map) {
      return ((res['DateTimeInputResolved'] as Map)['resolved'] as Map)
          .cast<String, dynamic>();
    }
    final reason = res is Map && res['Error'] is Map
        ? '${(res['Error'] as Map)['reason']}'
        : 'Couldn\'t read that date';
    throw StateError(reason);
  }

  Map<String, dynamic>? compareCharts({
    required Map<String, dynamic> queryA,
    required Map<String, dynamic> queryB,
  }) =>
      _dispatchMap(
        {'CompareCharts': {'query_a': queryA, 'query_b': queryB}},
        'ChartComparisonResult',
        'comparison',
        false,
      );

  /// The full Synastry suite for a pair: overlay synastry, the scored verdict,
  /// sign bonds, the classic checks, and optionally the composite and Davison
  /// charts. Each chart ref is either `{'case_id', 'chart_id'}` for a saved
  /// chart or raw birth data `{'label', 'jd_ut', 'lat', 'lon', 'hsys'}`.
  Future<Map<String, dynamic>?> getSynastrySuite({
    required Map<String, dynamic> chartA,
    required Map<String, dynamic> chartB,
    bool composite = true,
    bool davison = false,
  }) async {
    final res = await dispatchIntentAsync({
      'GetSynastrySuite': {
        'chart_a': chartA,
        'chart_b': chartB,
        'composite': composite,
        'davison': davison,
      },
    });
    if (res is Map && res['Error'] is Map) {
      throw StateError('${(res['Error'] as Map)['reason']}');
    }
    if (res is Map && res['SynastrySuite'] is Map) {
      return ((res['SynastrySuite'] as Map)['suite'] as Map).cast<String, dynamic>();
    }
    return null;
  }

  // ── Sparse-Data Charts & Year Ephemeris ────────────────────────────────────

  Map<String, dynamic>? getSparseChart(Map<String, dynamic> query) =>
      _dispatchMap(
        {'GetSparseChart': {'query': query}},
        'SparseChart',
        'analysis',
      );

  Map<String, dynamic>? getYearEphemeris({
    required int year,
    double? lat,
    double? lon,
    int? siderealAyanamsa,
    Map<String, dynamic>? siderealConfig,
    List<int>? bodyIds,
  }) =>
      _dispatchMap(
        {
          'GetYearEphemeris': {
            'year': year,
            'lat': ?lat,
            'lon': ?lon,
            'sidereal_ayanamsa': ?siderealAyanamsa,
            'sidereal_config': ?siderealConfig,
            'body_ids': bodyIds ?? const <int>[],
          },
        },
        'YearEphemeris',
        'breakdown',
        siderealConfig != null,
      );

  // ── Advanced Sidereal Engine (Laminar One) ───────────────────────────────

  Map<String, dynamic>? getSiderealCatalog({String? ayanamsha}) =>
      _dispatchMap(
        {
          'GetSiderealCatalog': {'ayanamsha': ?ayanamsha},
        },
        'SiderealCatalog',
        null,
        false,
      );

  Map<String, dynamic>? compareSiderealConfigs({
    required double jdUt,
    List<Map<String, dynamic>> configs = const [],
    List<String> specs = const [],
    List<int> bodyIds = const [],
    double? sweepStartYear,
    double? sweepEndYear,
    int? sweepSteps,
  }) =>
      _dispatchMap(
        {
          'CompareSiderealConfigs': {
            'jd_ut': jdUt,
            'configs': configs,
            'specs': specs,
            'body_ids': bodyIds,
            'sweep_start_year': ?sweepStartYear,
            'sweep_end_year': ?sweepEndYear,
            'sweep_steps': ?sweepSteps,
          },
        },
        'SiderealComparison',
      );

  Map<String, dynamic>? getSiderealDiagnostics({
    required double jdUt,
    required Map<String, dynamic> config,
  }) =>
      _dispatchMap(
        {'GetSiderealDiagnostics': {'jd_ut': jdUt, 'config': config}},
        'SiderealDiagnostics',
        'report',
      );

  Map<String, dynamic>? runSiderealBenchmark() => _dispatchMap(
        'RunSiderealBenchmark',
        'SiderealBenchmark',
        'suite',
        false,
      );

  List<Map<String, dynamic>> listSiderealPresets() => _dispatchList(
        'ListSiderealPresets',
        'SiderealPresets',
        'presets',
        throwOnError: false,
      );

  List<Map<String, dynamic>> saveSiderealPreset(Map<String, dynamic> preset) =>
      _dispatchList(
        {'SaveSiderealPreset': {'preset': preset}},
        'SiderealPresets',
        'presets',
      );

  List<Map<String, dynamic>> deleteSiderealPreset(String id) => _dispatchList(
        {'DeleteSiderealPreset': {'id': id}},
        'SiderealPresets',
        'presets',
        throwOnError: false,
      );

  // ── PARABOLA Planetarium ───────────────────────────────────────────────────

  Map<String, dynamic>? getPlanetariumFrame({
    required double jdUt,
    double? lat,
    double? lon,
    String hsys = 'W',
    List<int>? bodyIds,
  }) =>
      _dispatchMap(
        {
          'GetPlanetariumFrame': {
            'jd_ut': jdUt,
            'lat': ?lat,
            'lon': ?lon,
            'hsys': hsys,
            'body_ids': bodyIds ?? const <int>[],
          },
        },
        'PlanetariumFrame',
        'frame',
        false,
      );

  /// Bodies, stars, IAU boundaries, labels and figures in ecliptic-of-date
  /// degrees, for the Actual-Sky band.
  Map<String, dynamic>? getActualSkyFrame({
    required double jdUt,
    double? lat,
    double? lon,
    bool topocentric = false,
    List<int>? bodyIds,
    double? bandDeg,
    bool bodiesOnly = false,
  }) =>
      _dispatchMap(
        {
          'GetActualSkyFrame': {
            'jd_ut': jdUt,
            'lat': ?lat,
            'lon': ?lon,
            'topocentric': topocentric,
            'body_ids': ?bodyIds,
            'band_deg': ?bandDeg,
            'bodies_only': bodiesOnly,
          },
        },
        'ActualSkyFrame',
        'frame',
        false,
      );

  /// Barbault's cyclic index at [jdUt] (`at`: value, span, pairs) and, when a
  /// range is given, the series with its turning points (`series`).
  Future<Map<String, dynamic>> getCyclicIndex({
    required double jdUt,
    double? startJd,
    double? endJd,
    double? stepDays,
  }) async {
    final res = await dispatchIntentAsync({
      'GetCyclicIndex': {
        'jd_ut': jdUt,
        'start_jd': ?startJd,
        'end_jd': ?endJd,
        'step_days': ?stepDays,
      },
    });
    return _unwrapMap(res, 'CyclicIndex', 'report') ??
        (throw StateError('Could not compute the cyclic index'));
  }

  // ── Portable QR Sharing & Decoding ─────────────────────────────────────────

  String? _extractErrorReason(dynamic res) {
    if (res is Map && res['Error'] is Map) {
      return res['Error']['reason'] as String?;
    }
    return null;
  }

  Map<String, dynamic>? _unwrapMap(
    dynamic res,
    String variant, [
    String? field,
    bool throwOnError = true,
  ]) {
    if (res is Map && res[variant] is Map) {
      final raw = field == null ? res[variant] : (res[variant] as Map)[field];
      if (raw is Map) return raw.cast<String, dynamic>();
    }
    if (throwOnError) {
      final err = _extractErrorReason(res);
      if (err != null) throw StateError(err);
    }
    return null;
  }

  Map<String, dynamic>? _dispatchMap(
    dynamic command,
    String variant, [
    String? field,
    bool throwOnError = true,
  ]) =>
      _unwrapMap(dispatchIntent(command), variant, field, throwOnError);

  Map<String, dynamic> _dispatchMapRequired(
    dynamic command,
    String variant, {
    String? field,
    required String fallbackError,
  }) {
    final res = dispatchIntent(command);
    return _unwrapMap(res, variant, field, false) ??
        (throw StateError(_extractErrorReason(res) ?? fallbackError));
  }

  List<Map<String, dynamic>> _dispatchList(
    dynamic command,
    String variant,
    String field, {
    bool throwOnError = true,
  }) {
    final res = dispatchIntent(command);
    if (res is Map && res[variant] is Map) {
      return asMapList((res[variant] as Map)[field]);
    }
    if (throwOnError) {
      final err = _extractErrorReason(res);
      if (err != null) throw StateError(err);
    }
    return const [];
  }

  bool _dispatchBool(
    dynamic command,
    String variant,
    String field, {
    bool throwOnError = true,
  }) {
    final res = dispatchIntent(command);
    if (res is Map && res[variant] is Map) {
      return (res[variant] as Map)[field] == true;
    }
    if (throwOnError) {
      final err = _extractErrorReason(res);
      if (err != null) throw StateError(err);
    }
    return false;
  }

  bool _dispatchSuccess(dynamic command) {
    final res = dispatchIntent(command);
    final err = _extractErrorReason(res);
    if (err != null) throw StateError(err);
    return res is Map && res['Success'] != null;
  }

  ({T? value, String? error}) _dispatchWithError<T>(
    dynamic command,
    String variant,
    T? Function(Map<String, dynamic> data) parse,
    String fallbackError,
  ) {
    final res = dispatchIntent(command);
    if (res is Map && res[variant] is Map) {
      final extracted = parse((res[variant] as Map).cast<String, dynamic>());
      if (extracted != null) return (value: extracted, error: null);
    }
    return (value: null, error: _extractErrorReason(res) ?? fallbackError);
  }

  ({Map<String, dynamic>? bundle, String? error}) _encodeShareQrDetailed(
    dynamic command,
    String fallbackError,
  ) {
    final r = _dispatchWithError<Map<String, dynamic>>(
      command,
      'ShareQr',
      (m) => (m['bundle'] as Map?)?.cast<String, dynamic>(),
      fallbackError,
    );
    return (bundle: r.value, error: r.error);
  }

  ({Map<String, dynamic>? bundle, String? error}) encodeChartShareQrDetailed({
    String? caseId,
    String? chartId,
    Map<String, dynamic>? chart,
  }) =>
      _encodeShareQrDetailed(
        {
          'EncodeChartShareQr': {
            'case_id': ?caseId,
            'chart_id': ?chartId,
            'chart': ?chart,
          },
        },
        'Failed to encode chart QR share',
      );

  Map<String, dynamic>? encodeChartShareQr({
    String? caseId,
    String? chartId,
    Map<String, dynamic>? chart,
  }) =>
      encodeChartShareQrDetailed(
        caseId: caseId,
        chartId: chartId,
        chart: chart,
      ).bundle;

  ({Map<String, dynamic>? bundle, String? error}) encodeCaseShareQrDetailed({
    required String caseId,
    bool includeNotes = true,
    bool includeZr = true,
  }) =>
      _encodeShareQrDetailed(
        {
          'EncodeCaseShareQr': {
            'case_id': caseId,
            'include_notes': includeNotes,
            'include_zr': includeZr,
          },
        },
        'Failed to encode case QR share',
      );

  Map<String, dynamic>? encodeTextQr(String text) =>
      _dispatchMap({'EncodeTextQr': {'text': text}}, 'TextQr', 'frame', false);

  ({List<String> payloads, String? error}) decodeQrImageDetailed(
      String imagePath) {
    final r = _dispatchWithError<List<String>>(
      {'DecodeQrImage': {'image_path': imagePath}},
      'DecodedQrPayloads',
      (m) {
        final raw = m['payloads'];
        return raw is List ? raw.map((e) => e.toString()).toList() : null;
      },
      'No readable QR code found in image',
    );
    return (payloads: r.value ?? const <String>[], error: r.error);
  }

  ({Map<String, dynamic>? inspection, String? error}) inspectSharePayloadDetailed(
      List<String> payloads) {
    final r = _dispatchWithError<Map<String, dynamic>>(
      {'InspectSharePayload': {'payloads': payloads}},
      'ShareInspection',
      (m) => (m['inspection'] as Map?)?.cast<String, dynamic>(),
      'Invalid share payload',
    );
    return (inspection: r.value, error: r.error);
  }

  ({Map<String, dynamic>? caseData, String? error}) importSharePayloadDetailed({
    required List<String> payloads,
    String? targetCaseId,
  }) {
    final r = _dispatchWithError<Map<String, dynamic>>(
      {
        'ImportSharePayload': {
          'payloads': payloads,
          'target_case_id': ?targetCaseId,
        },
      },
      'CaseDetail',
      (m) => (m['case'] as Map?)?.cast<String, dynamic>(),
      'Failed to import share payload',
    );
    return (caseData: r.value, error: r.error);
  }

  List<Map<String, dynamic>> getQrThemes() =>
      _dispatchList('GetQrThemes', 'QrThemes', 'themes', throwOnError: false);

  ({
    String? path,
    String? kind,
    String? title,
    String? hash8,
    int? byteLen,
    String? error,
  }) exportShareBundleFileDetailed({
    String? caseId,
    String? chartId,
    Map<String, dynamic>? chart,
    bool includeNotes = true,
    bool includeZr = true,
    bool includePhotos = true,
    required String outputPath,
  }) {
    final r = _dispatchWithError<Map<String, dynamic>>(
      {
        'ExportShareBundleFile': {
          'include_photos': includePhotos,
          'case_id': ?caseId,
          'chart_id': ?chartId,
          'chart': ?chart,
          'include_notes': includeNotes,
          'include_zr': includeZr,
          'output_path': outputPath,
        },
      },
      'ShareBundleExported',
      (m) => m,
      'Failed to export .parabola bundle',
    );
    if (r.value == null) {
      return (
        path: null,
        kind: null,
        title: null,
        hash8: null,
        byteLen: null,
        error: r.error,
      );
    }
    final out = r.value!;
    final outPath = out['path'] as String?;
    int? len;
    if (outPath != null) {
      try {
        final f = File(outPath);
        if (f.existsSync()) len = f.lengthSync();
      } catch (_) {}
    }
    return (
      path: outPath,
      kind: (caseId != null && chartId == null) ? 'case' : 'chart',
      title: out['title'] as String?,
      hash8: out['hash8'] as String?,
      byteLen: len,
      error: null,
    );
  }

  ({Map<String, dynamic>? inspection, String? error})
      inspectShareBundleFileDetailed(String path) {
    final r = _dispatchWithError<Map<String, dynamic>>(
      {'InspectShareBundleFile': {'file_path': path}},
      'ShareInspection',
      (m) => (m['inspection'] as Map?)?.cast<String, dynamic>(),
      'Failed to inspect .parabola bundle',
    );
    return (inspection: r.value, error: r.error);
  }

  ({Map<String, dynamic>? caseData, String? error})
      importShareBundleFileDetailed({
    required String path,
    String? targetCaseId,
  }) {
    final r = _dispatchWithError<Map<String, dynamic>>(
      {
        'ImportShareBundleFile': {
          'file_path': path,
          'target_case_id': ?targetCaseId,
        },
      },
      'CaseDetail',
      (m) => (m['case'] as Map?)?.cast<String, dynamic>(),
      'Failed to import .parabola bundle',
    );
    return (caseData: r.value, error: r.error);
  }

  Map<String, dynamic>? updateCastStageState(Map<String, dynamic> patch) =>
      _dispatchMap(
        {'UpdateCastStageState': {'patch': patch}},
        'CastStage',
        'state',
        false,
      );

  Map<String, dynamic>? applyCastRemoteAction(
    String action, {
    double? deltaDays,
    double? deltaX,
    double? deltaY,
    double? zoomFactor,
    String? viewMode,
    int? planetIndex,
    Map<String, dynamic>? payload,
  }) {
    final dDays =
        deltaDays ?? (payload?['deltaDays'] ?? payload?['delta_days'] as num?)?.toDouble();
    final dX =
        deltaX ?? (payload?['deltaX'] ?? payload?['delta_x'] as num?)?.toDouble();
    final dY =
        deltaY ?? (payload?['deltaY'] ?? payload?['delta_y'] as num?)?.toDouble();
    final zFactor =
        zoomFactor ?? (payload?['zoomFactor'] ?? payload?['zoom_factor'] as num?)?.toDouble();
    final vMode =
        viewMode ?? (payload?['viewMode'] ?? payload?['view_mode'] ?? payload?['mode']) as String?;
    final pIdx =
        planetIndex ?? (payload?['planetIndex'] ?? payload?['planet_index'] as num?)?.toInt();
    return _dispatchMap(
      {
        'ApplyCastRemoteAction': {
          'action': action,
          'delta_days': ?dDays,
          'delta_x': ?dX,
          'delta_y': ?dY,
          'zoom_factor': ?zFactor,
          'view_mode': ?vMode,
          'planet_index': ?pIdx,
        },
      },
      'CastStage',
      'state',
      false,
    );
  }

  Map<String, dynamic>? getEphemerisStatus() =>
      _dispatchMap('GetEphemerisStatus', 'EphemerisStatus', 'status', false);

  ({Map<String, dynamic>? status, String? error}) mountEphemerisBlob(
      String filePath) {
    final r = _dispatchWithError<Map<String, dynamic>>(
      {'MountEphemerisBlob': {'file_path': filePath}},
      'EphemerisStatus',
      (m) => (m['status'] as Map?)?.cast<String, dynamic>(),
      'Failed to mount ephemeris blob',
    );
    return (status: r.value, error: r.error);
  }

  List<Map<String, dynamic>> getSupportLinks() => _dispatchList(
        'GetSupportLinks',
        'SupportLinks',
        'links',
        throwOnError: false,
      );

  // ── Celestial Pattern Search, Return Push Alerts & Knowledgebase ─────────

  Map<String, dynamic>? findCelestialPatterns(Map<String, dynamic> query) =>
      _dispatchMap(
        {'FindCelestialPatterns': {'query': query}},
        'CelestialPatternSearch',
        'result',
      );

  Map<String, dynamic>? buildPresetPatternQuery({
    required String presetKey,
    String? caseId,
    String? chartId,
    double? referenceJdUt,
    int? siderealAyanamsa,
    Map<String, dynamic>? siderealConfig,
  }) =>
      _dispatchMap(
        {
          'BuildPresetPatternQuery': {
            'preset_key': presetKey,
            'case_id': ?caseId,
            'chart_id': ?chartId,
            'reference_jd_ut': ?referenceJdUt,
            'sidereal_ayanamsa': ?siderealAyanamsa,
            'sidereal_config': ?siderealConfig,
          },
        },
        'PresetPatternQuery',
        'query',
      );

  Map<String, dynamic>? extractChartPattern({
    required double jdUt,
    String mode = 'mundane_sky',
    int maxClauses = 2,
    double orbDeg = 3.0,
    bool includeMoon = false,
    int? siderealAyanamsa,
    Map<String, dynamic>? siderealConfig,
  }) =>
      _dispatchMap(
        {
          'ExtractChartPattern': {
            'jd_ut': jdUt,
            'mode': mode,
            'max_clauses': maxClauses,
            'orb_deg': orbDeg,
            'include_moon': includeMoon,
            'sidereal_ayanamsa': ?siderealAyanamsa,
            'sidereal_config': ?siderealConfig,
          },
        },
        'ExtractedPattern',
        'query',
      );

  Map<String, dynamic>? evaluatePatternAlerts({
    double lookaheadDays = 365.0,
    String? caseId,
    bool includeNatalReturns = true,
    double? referenceJdUt,
  }) =>
      _dispatchMap(
        {
          'EvaluatePatternAlerts': {
            'lookahead_days': lookaheadDays,
            'case_id': ?caseId,
            'include_natal_returns': includeNatalReturns,
            'reference_jd_ut': ?referenceJdUt,
          },
        },
        'PatternAlerts',
        'evaluation',
      );

  List<Map<String, dynamic>> listPatternWatches() => _dispatchList(
        'ListPatternWatches',
        'PatternWatches',
        'watches',
        throwOnError: false,
      );

  List<Map<String, dynamic>> savePatternWatch(Map<String, dynamic> watch) =>
      _dispatchList(
        {'SavePatternWatch': {'watch': watch}},
        'PatternWatches',
        'watches',
      );

  List<Map<String, dynamic>> deletePatternWatch(String id) => _dispatchList(
        {'DeletePatternWatch': {'id': id}},
        'PatternWatches',
        'watches',
      );

  List<Map<String, dynamic>> listKnowledgeArticles({
    String? category,
    String? search,
    List<String>? lenses,
    String? tag,
    String? lang,
  }) =>
      _dispatchList(
        {
          'ListKnowledgeArticles': {
            'category': ?category,
            'search': ?search,
            'lenses': ?lenses,
            'tag': ?tag,
            if (lang != null && lang.isNotEmpty) 'lang': lang,
          },
        },
        'KnowledgeArticles',
        'articles',
        throwOnError: false,
      );

  Map<String, dynamic>? getKnowledgeArticle(String slug, {String? lang}) =>
      _dispatchMap(
        {
          'GetKnowledgeArticle': {
            'slug': slug,
            if (lang != null && lang.isNotEmpty) 'lang': lang,
          },
        },
        'KnowledgeArticleResult',
        'article',
        false,
      );

  /// The one best next step from [focus] (a node such as `body:venus`,
  /// `house:7`, `lot:eros_hermetic` or a `kb://` slug), or null. Keys: node,
  /// title, kbSlug?, wildcard, topic?, score.
  Map<String, dynamic>? suggestNext(String focus) => _dispatchMap(
        {'SuggestNext': {'focus': focus}},
        'SuggestionResult',
        'suggestion',
        false,
      );

  /// [kind] is `focus`, `follow` or `ignore`. Stays in the vault.
  bool recordInterest(String node, String kind) {
    final res = dispatchIntent({
      'RecordInterest': {'node': node, 'kind': kind},
    });
    return res is Map && res['Success'] != null;
  }

  /// What a lot represents, by catalogue id or the name a chart shows
  /// ("Eros"). Keys: id, name, category, meaning, topics, formulaDay,
  /// formulaNight?, kbSlug?, zrLotIndex?.
  Map<String, dynamic>? getLotInfo(String lot) => _dispatchMap(
        {'GetLotInfo': {'lot': lot}},
        'LotInfoResult',
        'lot',
        false,
      );

  Map<String, dynamic>? getYearOfLife(int age) => _dispatchMap(
        {'GetYearOfLife': {'age': age}},
        'KnowledgeArticleResult',
        'article',
        false,
      );

  Map<String, dynamic>? getSabianSymbol({
    double? lonDeg,
    String? sign,
    int? degree,
    int? index,
    String? reference,
  }) =>
      _dispatchMap(
        {
          'GetSabianSymbol': {
            'lon_deg': ?lonDeg,
            'sign': ?sign,
            'degree': ?degree,
            'index': ?index,
            'reference': ?reference,
          },
        },
        'SabianSymbolResult',
        'symbol',
        false,
      );

  List<Map<String, dynamic>> listSabianSymbols({
    String? sign,
    String? query,
  }) =>
      _dispatchList(
        {'ListSabianSymbols': {'sign': ?sign, 'query': ?query}},
        'SabianSymbolsListed',
        'symbols',
        throwOnError: false,
      );

  Map<String, dynamic>? getChartSabianSymbols({
    required double jdUt,
    required double lat,
    required double lon,
    String hsys = 'P',
    String? siderealAyanamsa,
    List<int>? bodyIds,
  }) =>
      _dispatchMap(
        {
          'GetChartSabianSymbols': {
            'jd_ut': jdUt,
            'lat': lat,
            'lon': lon,
            'hsys': hsys,
            'sidereal_ayanamsa': ?siderealAyanamsa,
            'body_ids': ?bodyIds,
          },
        },
        'ChartSabianSymbolsResult',
        null,
        false,
      );

  // ── Vedic Dashas (Vimshottari & Yogini) ───────────────────────────────────

  Map<String, dynamic>? getDashaTimeline({
    required double jdUt,
    double? lat,
    double? lon,
    String hsys = 'W',
    String? system,
    String? yearBasis,
    String? seed,
    int? maxLevel,
    double? spanYears,
    double? referenceJdUt,
    int? siderealAyanamsa,
    Map<String, dynamic>? siderealConfig,
  }) =>
      _dispatchMap(
        {
          'GetDashaTimeline': {
            'jd_ut': jdUt,
            'lat': ?lat,
            'lon': ?lon,
            'hsys': hsys,
            'system': ?system,
            'year_basis': ?yearBasis,
            'seed': ?seed,
            'max_level': ?maxLevel,
            'span_years': ?spanYears,
            'reference_jd_ut': ?referenceJdUt,
            'sidereal_ayanamsa': ?siderealAyanamsa,
            'sidereal_config': ?siderealConfig,
          },
        },
        'DashaTimeline',
        'timeline',
      );

  List<Map<String, dynamic>> getDashaSubperiods({
    String? system,
    String? yearBasis,
    required double birthJdUt,
    required int parentLordIndex,
    required double parentUnclippedStartJd,
    required double parentEndJd,
    required String parentPath,
    required int childLevel,
    double? referenceJdUt,
  }) =>
      _dispatchList(
        {
          'GetDashaSubperiods': {
            'system': ?system,
            'year_basis': ?yearBasis,
            'birth_jd_ut': birthJdUt,
            'parent_lord_index': parentLordIndex,
            'parent_unclipped_start_jd': parentUnclippedStartJd,
            'parent_end_jd': parentEndJd,
            'parent_path': parentPath,
            'child_level': childLevel,
            'reference_jd_ut': ?referenceJdUt,
          },
        },
        'DashaSubperiods',
        'periods',
      );

  Map<String, dynamic>? upsertUserKnowledgeArticle(
      Map<String, dynamic> article) =>
      _dispatchMap(
        {'UpsertUserKnowledgeArticle': {'article': article}},
        'KnowledgeArticleResult',
        'article',
      );

  bool deleteUserKnowledgeArticle(String slug) => _dispatchBool(
        {'DeleteUserKnowledgeArticle': {'slug': slug}},
        'KnowledgeDeleted',
        'deleted',
      );

  Map<String, dynamic>? addKnowledgeFactoid({
    required String slug,
    required Map<String, dynamic> factoid,
  }) =>
      _dispatchMap(
        {'AddKnowledgeFactoid': {'slug': slug, 'factoid': factoid}},
        'KnowledgeArticleResult',
        'article',
      );

  Map<String, dynamic>? deleteKnowledgeFactoid({
    required String slug,
    required String factoidId,
  }) =>
      _dispatchMap(
        {'DeleteKnowledgeFactoid': {'slug': slug, 'factoid_id': factoidId}},
        'KnowledgeArticleResult',
        'article',
      );

  /// Human Design positions, gates, channels and labels for a birth moment
  /// (hidden `human_design` experiment).
  Map<String, dynamic>? getHumanDesignChart(double jdUt) => _dispatchMap(
        {'GetHumanDesignChart': {'jd_ut': jdUt}},
        'HumanDesignChart',
        'chart',
      );

  /// Numerology numbers for a birth date and an optional typed name (hidden
  /// `numerology` lens). Throws with the core's reason, e.g. for a partial date.
  Map<String, dynamic>? computeNumerology({
    required int year,
    int? month,
    int? day,
    required String tradition,
    String? name,
  }) =>
      _dispatchMap(
        {
          'ComputeNumerology': {
            'year': year,
            'month': ?month,
            'day': ?day,
            'tradition': tradition,
            'name': ?name,
          },
        },
        'Numerology',
        'profile',
      );

  /// Saves a chart's numerology (the core recomputes it from the chart's date),
  /// or removes it when [profile] is null. Returns the updated case.
  Map<String, dynamic>? setChartNumerology({
    required String caseId,
    required String chartId,
    Map<String, dynamic>? profile,
  }) =>
      _dispatchMap(
        {
          'SetChartNumerology': {
            'case_id': caseId,
            'chart_id': chartId,
            'profile': profile,
          },
        },
        'CaseDetail',
        'case',
      );

  Map<String, dynamic>? listTraditionLenses() =>
      _dispatchMap('ListTraditionLenses', 'TraditionLensesListed');

  Map<String, dynamic>? _dispatchUiPrefs(dynamic command) =>
      _dispatchMap(command, 'UiPreferences', 'preferences');

  Map<String, dynamic>? setKnowledgeLenses({
    required bool showAllLenses,
    required List<String> enabledLenses,
  }) =>
      _dispatchUiPrefs({
        'SetKnowledgeLenses': {
          'show_all_lenses': showAllLenses,
          'enabled_lenses': enabledLenses,
        },
      });

  Map<String, dynamic>? setExperimentUnlocked(String id, bool unlocked) =>
      _dispatchUiPrefs(
        {'SetExperimentUnlocked': {'id': id, 'unlocked': unlocked}},
      );

  /// Debug builds: every hidden experiment counts as unlocked for this run (not saved).
  Map<String, dynamic>? setDebugUnlockAll(bool on) =>
      _dispatchUiPrefs({'SetDebugUnlockAll': {'on': on}});

  Map<String, dynamic>? setTimelineLenses(List<String> enabledLenses) =>
      _dispatchUiPrefs(
        {'SetTimelineLenses': {'enabled_lenses': enabledLenses}},
      );

  // ── Default Chart Settings & Investigator Profile ──────────────────────

  Map<String, dynamic>? setDefaultChartSettings(
          Map<String, dynamic> settings) =>
      _dispatchUiPrefs({'SetDefaultChartSettings': {'settings': settings}});

  Map<String, dynamic>? applyChartSettingsPreset(String presetId) =>
      _dispatchUiPrefs(
        {'ApplyChartSettingsPreset': {'preset_id': presetId}},
      );

  Map<String, dynamic>? resetDefaultChartSettings() =>
      _dispatchUiPrefs('ResetDefaultChartSettings');

  Map<String, dynamic>? setInvestigatorProfile(Map<String, dynamic> profile) =>
      _dispatchUiPrefs({'SetInvestigatorProfile': {'profile': profile}});

  Map<String, dynamic>? createInvestigatorCase(Map<String, dynamic> payload) =>
      _dispatchMap({'CreateInvestigatorCase': payload}, 'InvestigatorProfileSaved');

  Map<String, dynamic>? dismissInvestigatorPrompt() =>
      _dispatchUiPrefs('DismissInvestigatorPrompt');

  Map<String, dynamic>? setActiveLanguage(String language) =>
      _dispatchUiPrefs({'SetActiveLanguage': {'language': language}});

  Map<String, dynamic>? toggleSecondaryLanguage() =>
      _dispatchUiPrefs('ToggleSecondaryLanguage');

  // ── Themes, Contrast Audit, Screen-Reader Narration & Planetarium Facts ─

  Map<String, dynamic>? getUiPreferences() =>
      _dispatchMap('GetUiPreferences', 'UiPreferences', 'preferences', false);

  Map<String, dynamic>? setActiveTheme(String themeId) =>
      _dispatchUiPrefs({'SetActiveTheme': {'theme_id': themeId}});

  Map<String, dynamic>? saveCustomTheme(
    Map<String, dynamic> theme, {
    bool activate = true,
  }) =>
      _dispatchUiPrefs({
        'SaveCustomTheme': {'theme': theme, 'activate': activate},
      });

  Map<String, dynamic>? deleteCustomTheme(String themeId) =>
      _dispatchUiPrefs({'DeleteCustomTheme': {'theme_id': themeId}});

  Map<String, dynamic>? auditThemeContrast(Map<String, dynamic> theme) =>
      _dispatchMap(
        {'AuditThemeContrast': {'theme': theme}},
        'ThemeContrast',
        'report',
      );

  Map<String, dynamic>? setAccessibilityPreferences(
          Map<String, dynamic> preferences) =>
      _dispatchUiPrefs(
        {'SetAccessibilityPreferences': {'preferences': preferences}},
      );

  Map<String, dynamic>? setDeveloperOptions(bool enabled) =>
      _dispatchUiPrefs({'SetDeveloperOptions': {'enabled': enabled}});

  Map<String, dynamic>? setWorkspacePreferences(
          Map<String, dynamic> preferences) =>
      _dispatchUiPrefs(
        {'SetWorkspacePreferences': {'preferences': preferences}},
      );

  Map<String, dynamic>? toggleMultiTab(bool enabled) =>
      _dispatchUiPrefs({'ToggleMultiTab': {'enabled': enabled}});

  Map<String, dynamic>? toggleMultiWindow(bool enabled) =>
      _dispatchUiPrefs({'ToggleMultiWindow': {'enabled': enabled}});

  Map<String, dynamic>? saveWorkspaceSession(
    List<Map<String, dynamic>> tabs,
    int activeTabIndex,
  ) =>
      _dispatchUiPrefs({
        'SaveWorkspaceSession': {
          'tabs': tabs,
          'active_tab_index': activeTabIndex,
        },
      });

  Map<String, dynamic>? openWorkspaceWindow({
    String? route,
    String? caseId,
    String? chartId,
    String? deepLink,
    String? title,
    String? argsJson,
  }) =>
      _dispatchMap(
        {
          'OpenWorkspaceWindow': {
            'route': ?route,
            'case_id': ?caseId,
            'chart_id': ?chartId,
            'deep_link': ?deepLink,
            'title': ?title,
            'args_json': ?argsJson,
          },
        },
        'GuiLaunched',
        'result',
      );

  Map<String, dynamic>? detectUserLocation({
    double? lat,
    double? lon,
    String? timezoneHint,
    String? source,
    bool persist = true,
  }) =>
      _dispatchMap(
        {
          'DetectUserLocation': {
            'lat': ?lat,
            'lon': ?lon,
            if (timezoneHint != null && timezoneHint.trim().isNotEmpty)
              'timezone_hint': timezoneHint.trim(),
            if (source != null && source.trim().isNotEmpty)
              'source': source.trim(),
            'persist': persist,
          },
        },
        'UserLocationResult',
      );

  Map<String, dynamic>? setUserLocation({
    required double lat,
    required double lon,
    String? locationName,
    String? timezone,
    String? source,
  }) =>
      _dispatchMap(
        {
          'SetUserLocation': {
            'lat': lat,
            'lon': lon,
            if (locationName != null && locationName.trim().isNotEmpty)
              'location_name': locationName.trim(),
            if (timezone != null && timezone.trim().isNotEmpty)
              'timezone': timezone.trim(),
            if (source != null && source.trim().isNotEmpty)
              'source': source.trim(),
          },
        },
        'UserLocationResult',
      );

  Map<String, dynamic>? setChartAppearance(Map<String, dynamic> appearance) =>
      _dispatchUiPrefs({'SetChartAppearance': {'appearance': appearance}});

  Map<String, dynamic>? importGlyphImage({
    required String sourcePath,
    required String body,
    String? label,
  }) =>
      _dispatchUiPrefs({
        'ImportGlyphImage': {
          'source_path': sourcePath,
          'body': body,
          'label': ?label,
        },
      });

  Map<String, dynamic>? importChartWallpaper({
    required String sourcePath,
    String? label,
  }) =>
      _dispatchUiPrefs({
        'ImportChartWallpaper': {
          'source_path': sourcePath,
          'label': ?label,
        },
      });

  Map<String, dynamic>? removeChartWallpaper(String id) =>
      _dispatchUiPrefs({
        'RemoveChartWallpaper': {'id': id},
      });

  Map<String, dynamic>? narrateChart({
    required double jdUt,
    double lat = 51.4779,
    double lon = -0.0015,
    String hsys = 'W',
    String? chartTitle,
    String? verbosity,
    bool? clockFace,
    int? siderealAyanamsa,
    Map<String, dynamic>? siderealConfig,
  }) =>
      _dispatchMap(
        {
          'NarrateChart': {
            'jd_ut': jdUt,
            'lat': lat,
            'lon': lon,
            'hsys': hsys,
            'chart_title': ?chartTitle,
            'verbosity': ?verbosity,
            'clock_face': ?clockFace,
            'sidereal_ayanamsa': ?siderealAyanamsa,
            'sidereal_config': ?siderealConfig,
          },
        },
        'ChartNarration',
        'narration',
      );

  Map<String, dynamic>? getPlanetariumBodyFacts(String name) => _dispatchMap(
        {'GetPlanetariumBodyFacts': {'name': name}},
        'PlanetariumBodyFactsResult',
        'facts',
        false,
      );

  // ── Full-Vault Backup, Manual Archive & Cloud Sync ──────────────────────

  Map<String, dynamic>? getBackupStatus() =>
      _dispatchMap('GetBackupStatus', 'BackupStatusResult', 'status', false);

  Map<String, dynamic>? updateBackupSettings(Map<String, dynamic> settings) =>
      _dispatchMap(
        {'UpdateBackupSettings': {'settings': settings}},
        'BackupStatusResult',
        'status',
      );

  Map<String, dynamic>? createVaultBackup({
    String? outputPath,
    String? label,
    bool? includeMedia,
    String? providerTag,
    bool? encrypt,
    String? passphrase,
    bool? useVaultKey,
    String? platformKeyB64,
    String? keyHint,
    List<String>? caseIds,
    List<String>? chartIds,
    List<String>? noteIds,
    List<String>? zrIds,
    bool? includePreferences,
  }) =>
      _dispatchMap(
        {
          'CreateVaultBackup': {
            'output_path': ?outputPath,
            'label': ?label,
            'include_media': ?includeMedia,
            'provider_tag': ?providerTag,
            'encrypt': ?encrypt,
            'passphrase': ?passphrase,
            'use_vault_key': ?useVaultKey,
            'platform_key_b64': ?platformKeyB64,
            'key_hint': ?keyHint,
            'case_ids': ?caseIds,
            'chart_ids': ?chartIds,
            'note_ids': ?noteIds,
            'zr_ids': ?zrIds,
            'include_preferences': ?includePreferences,
          },
        },
        'BackupArchiveCreated',
        'summary',
      );

  Map<String, dynamic> _inspectBackupCmd(
    String path,
    String? passphrase,
    String? platformKeyB64,
  ) =>
      {
        'InspectVaultBackup': {
          'path': path,
          'passphrase': ?passphrase,
          'platform_key_b64': ?platformKeyB64,
        },
      };

  Map<String, dynamic>? inspectVaultBackup(
    String path, {
    String? passphrase,
    String? platformKeyB64,
  }) =>
      _dispatchMap(
        _inspectBackupCmd(path, passphrase, platformKeyB64),
        'BackupInspectionResult',
        'inspection',
      );

  Future<Map<String, dynamic>?> inspectVaultBackupAsync(
    String path, {
    String? passphrase,
    String? platformKeyB64,
  }) async =>
      _unwrapMap(
        await dispatchIntentAsync(
          _inspectBackupCmd(path, passphrase, platformKeyB64),
        ),
        'BackupInspectionResult',
        'inspection',
      );

  Map<String, dynamic> _restoreBackupCmd(
    String path,
    String mode,
    String? passphrase,
    String? platformKeyB64,
  ) =>
      {
        'RestoreVaultBackup': {
          'path': path,
          'mode': mode,
          'passphrase': ?passphrase,
          'platform_key_b64': ?platformKeyB64,
        },
      };

  Map<String, dynamic>? restoreVaultBackup(
    String path, {
    String mode = 'merge',
    String? passphrase,
    String? platformKeyB64,
  }) =>
      _dispatchMap(
        _restoreBackupCmd(path, mode, passphrase, platformKeyB64),
        'BackupRestored',
        'report',
      );

  Future<Map<String, dynamic>?> restoreVaultBackupAsync(
    String path, {
    String mode = 'merge',
    String? passphrase,
    String? platformKeyB64,
  }) async =>
      _unwrapMap(
        await dispatchIntentAsync(
          _restoreBackupCmd(path, mode, passphrase, platformKeyB64),
        ),
        'BackupRestored',
        'report',
      );

  List<Map<String, dynamic>> listLocalBackups({String? dir}) => _dispatchList(
        {'ListLocalBackups': {'dir': ?dir}},
        'BackupListResult',
        'backups',
        throwOnError: false,
      );

  bool deleteLocalBackup(String path) => _dispatchBool(
        {'DeleteLocalBackup': {'path': path}},
        'BackupDeleted',
        'deleted',
      );

  Map<String, dynamic>? syncCloudFolderBackup({
    String? folderPath,
    String? providerTag,
    bool? includeMedia,
  }) =>
      _dispatchMap(
        {
          'SyncCloudFolderBackup': {
            'folder_path': ?folderPath,
            'provider_tag': ?providerTag,
            'include_media': ?includeMedia,
          },
        },
        'BackupArchiveCreated',
        'summary',
      );

  // ── Recovery Bin / Trash & Revision Restore ─────────────────────────────

  List<Map<String, dynamic>> listTrash() => _dispatchList(
        'ListTrash',
        'TrashListResult',
        'items',
        throwOnError: false,
      );

  Map<String, dynamic>? restoreTrashItem(String trashId) => _dispatchMap(
        {'RestoreTrashItem': {'trash_id': trashId}},
        'TrashRestoredResult',
        'result',
      );

  bool purgeTrashItem(String trashId) =>
      _dispatchMap(
        {'PurgeTrashItem': {'trash_id': trashId}},
        'TrashPurgedResult',
      ) !=
      null;

  int emptyTrash() =>
      (_dispatchMap('EmptyTrash', 'TrashPurgedResult')?['removed_count'] as num?)
          ?.toInt() ??
      0;

  // ── Reusable Interactive Chart Timeline Scrubber ────────────────────────

  Map<String, dynamic>? buildTimelineManifest(Map<String, dynamic> spec) =>
      _dispatchMap(
        {'BuildTimelineManifest': {'spec': spec}},
        'TimelineManifestResult',
        'manifest',
      );

  Map<String, dynamic>? evaluateTimelineFrame(
    Map<String, dynamic> spec,
    double jdUt,
  ) =>
      _dispatchMap(
        {'EvaluateTimelineFrame': {'spec': spec, 'jd_ut': jdUt}},
        'TimelineFrameResult',
        'frame',
      );

  Map<String, dynamic>? generateAutoTimeline(Map<String, dynamic> request) =>
      _dispatchMap(
        {'GenerateAutoTimeline': {'request': request}},
        'TimelineManifestResult',
        'manifest',
      );

  ({double jdUt, String displayUtc})? parseTimelineDate(String raw) {
    final m = _dispatchMap(
      {'ParseTimelineDate': {'raw': raw}},
      'TimelineDateParsed',
    );
    final jd = (m?['jd_ut'] as num?)?.toDouble();
    if (jd == null) return null;
    return (jdUt: jd, displayUtc: (m?['display_utc'] as String?) ?? '');
  }

  // ── Continuous Watch-Hand Chart Winding ──────────────────────────────────

  Map<String, dynamic>? windChartByAngle(Map<String, dynamic> request) =>
      _dispatchMap(
        {'WindChartByAngle': {'request': request}},
        'WoundChart',
        'result',
      );

  Map<String, dynamic>? buildTransitRing(Map<String, dynamic> request) =>
      _dispatchMap(
        {'BuildTransitRing': {'request': request}},
        'TransitRingBuilt',
        'result',
      );

  // ── Messaging Stickers, Sticker Packs & HD Cast Stage PNGs ───────────────

  List<Map<String, dynamic>> listStickerTemplates() =>
      _dispatchList('ListStickerTemplates', 'StickerTemplatesListed', 'templates');

  Map<String, dynamic>? renderAstroSticker(Map<String, dynamic> request) =>
      _dispatchMap(
        {'RenderAstroSticker': {'request': request}},
        'StickerRendered',
        'payload',
      );

  /// Compiles a motion script (see Motion Studio) into `{title, spec, warnings}`;
  /// `spec` is a MediaProductionSpec. Throws-free: errors come back as
  /// `{'error': 'line N: ...'}`.
  Map<String, dynamic>? compileMotionScript(
    String source, {
    required double jdNow,
    double? lat,
    double? lon,
    String? outputPath,
  }) {
    try {
      return _dispatchMap(
        {
          'CompileMotionScript': {
            'source': source,
            'options': {
              'jdNow': jdNow,
              'lat': lat,
              'lon': lon,
              'outputPath': outputPath,
            },
          },
        },
        'MotionScriptCompiled',
        'compiled',
      );
    } on StateError catch (e) {
      return {'error': e.message};
    }
  }

  /// Renders a MediaProductionSpec to a video file (desktop: needs ffmpeg and
  /// the Flutter render worker). Returns the MediaProductionResult.
  Map<String, dynamic>? renderMediaProduction(Map<String, dynamic> spec) =>
      _dispatchMap(
        {'RenderMediaProduction': {'spec': spec}},
        'MediaProduction',
        'result',
      );

  Map<String, dynamic>? stageStickerPack({
    required String outputDir,
    required double jdUt,
    bool hasLocation = true,
    double lat = 51.4779,
    double lon = -0.0015,
    String hsys = 'W',
    String? title,
    List<Map<String, dynamic>> custom = const [],
  }) =>
      _dispatchMap(
        {
          'StageStickerPack': {
            'custom': custom,
            'output_dir': outputDir,
            'jd_ut': jdUt,
            'has_location': hasLocation,
            'lat': lat,
            'lon': lon,
            'hsys': hsys,
            'title': title,
          },
        },
        'StickerPackStaged',
        'manifest',
      );

  Uint8List? renderCastStagePng({
    Map<String, dynamic>? state,
    int width = 1280,
    int height = 720,
  }) {
    final b64 = _dispatchMap(
      {
        'RenderCastStagePng': {
          'state': state,
          'width': width,
          'height': height,
        },
      },
      'CastStagePngRendered',
    )?['png_base64'] as String?;
    return (b64 != null && b64.isNotEmpty) ? base64Decode(b64) : null;
  }

  // ── Planetary Physical Phenomena & Public-Domain Classical Library ───────

  List<Map<String, dynamic>> getPlanetaryPhenomena({
    required double jdUt,
    int? bodyId,
    List<int> bodyIds = const [],
    double? lat,
    double? lon,
  }) =>
      _dispatchList(
        {
          'GetPlanetaryPhenomena': {
            'jd_ut': jdUt,
            'body_id': ?bodyId,
            if (bodyIds.isNotEmpty) 'body_ids': bodyIds,
            'lat': ?lat,
            'lon': ?lon,
          },
        },
        'PlanetaryPhenomenaResult',
        'items',
      );

  List<Map<String, dynamic>> listLibraryBooks() =>
      _dispatchList('ListLibraryBooks', 'LibraryBooksListed', 'books');

  Map<String, dynamic>? readLibraryBook({
    required String bookId,
    int offsetChars = 0,
    int maxChars = 12000,
    String? search,
  }) =>
      _dispatchMap(
        {
          'ReadLibraryBook': {
            'book_id': bookId,
            'offset_chars': offsetChars,
            'max_chars': maxChars,
            if (search != null && search.trim().isNotEmpty)
              'search': search.trim(),
          },
        },
        'LibraryBookExcerpt',
        'excerpt',
      );

  Map<String, dynamic>? exportLibraryBook({
    required String bookId,
    String format = 'epub',
    String? outPath,
  }) =>
      _dispatchMap(
        {
          'ExportLibraryBook': {
            'book_id': bookId,
            'format': format,
            if (outPath != null && outPath.trim().isNotEmpty)
              'out_path': outPath.trim(),
          },
        },
        'LibraryBookExported',
        'export',
      );

  // ── Rival Chart Mass Importer, AI Extraction & Case Tab Sorting ────────

  List<Map<String, dynamic>> listImportFormats() =>
      _dispatchList('ListImportFormats', 'ImportFormatsResult', 'formats');

  Map<String, dynamic>? _chartImportCmd(
    String intent, {
    String? filePath,
    String? rawText,
    String? rawBytesBase64,
    String? fileName,
    String? formatHint,
    Map<String, dynamic> extra = const {},
  }) =>
      {
        intent: {
          if (filePath != null && filePath.isNotEmpty) 'file_path': filePath,
          if (rawText != null && rawText.isNotEmpty) 'raw_text': rawText,
          if (rawBytesBase64 != null && rawBytesBase64.isNotEmpty)
            'raw_bytes_base64': rawBytesBase64,
          if (fileName != null && fileName.isNotEmpty) 'file_name': fileName,
          if (formatHint != null && formatHint.isNotEmpty)
            'format_hint': formatHint,
          ...extra,
        },
      };

  Map<String, dynamic>? previewChartImport({
    String? filePath,
    String? rawText,
    String? rawBytesBase64,
    String? fileName,
    String? formatHint,
  }) =>
      _dispatchMap(
        _chartImportCmd(
          'PreviewChartImport',
          filePath: filePath,
          rawText: rawText,
          rawBytesBase64: rawBytesBase64,
          fileName: fileName,
          formatHint: formatHint,
        ),
        'ImportPreviewResult',
        'batch',
      );

  Map<String, dynamic>? commitChartImport({
    String? filePath,
    String? rawText,
    String? rawBytesBase64,
    String? fileName,
    String? formatHint,
    String mode = 'smart', // 'smart' | 'inbox' | 'existing_case' | 'one_case_per_chart'
    String? targetCaseId,
    String? inboxTitle,
    bool forceSave = false,
  }) =>
      _dispatchMap(
        _chartImportCmd(
          'CommitChartImport',
          filePath: filePath,
          rawText: rawText,
          rawBytesBase64: rawBytesBase64,
          fileName: fileName,
          formatHint: formatHint,
          extra: {
            'mode': mode,
            if (targetCaseId != null && targetCaseId.isNotEmpty)
              'target_case_id': targetCaseId,
            if (inboxTitle != null && inboxTitle.isNotEmpty)
              'inbox_title': inboxTitle,
            'force_save': forceSave,
          },
        ),
        'ImportCommitResult',
        'report',
      );

  Map<String, dynamic>? extractChartsFromText({
    required String text,
    String? sourceHint,
  }) =>
      _dispatchMap(
        {
          'ExtractChartsFromText': {
            'text': text,
            if (sourceHint != null && sourceHint.isNotEmpty)
              'source_hint': sourceHint,
          },
        },
        'ImportPreviewResult',
        'batch',
      );

  Map<String, dynamic>? moveCaseChart({
    required String fromCaseId,
    required String chartId,
    required String toCaseId,
    bool copy = false,
  }) =>
      _dispatchMap(
        {
          'MoveCaseChart': {
            'from_case_id': fromCaseId,
            'chart_id': chartId,
            'to_case_id': toCaseId,
            'copy': copy,
          },
        },
        'CaseChartMoved',
        'result',
      );

  Map<String, dynamic>? attachChartToNewCase({
    String? fromCaseId,
    String? chartId,
    required Map<String, dynamic> chart,
    required String newCaseTitle,
    String category = 'person',
    List<String> tags = const [],
    String summary = '',
    bool removeFromSource = true,
  }) =>
      _dispatchMap(
        {
          'AttachChartToNewCase': {
            if (fromCaseId != null && fromCaseId.isNotEmpty)
              'from_case_id': fromCaseId,
            if (chartId != null && chartId.isNotEmpty) 'chart_id': chartId,
            'chart': chart,
            'new_case_title': newCaseTitle,
            'category': category,
            'tags': tags,
            'summary': summary,
            'remove_from_source': removeFromSource,
          },
        },
        'CaseChartMoved',
        'result',
      );

  // ── Vault & Selective Item Encryption Intents ──────────────────────────────

  VaultSecurityStatus _parseVaultSecurityResult(dynamic res) =>
      VaultSecurityStatus.fromJson(
        _unwrapMap(res, 'VaultSecurityStatus', 'status') ??
            const <String, dynamic>{},
      );

  VaultSecurityStatus _dispatchVault(dynamic command) =>
      _parseVaultSecurityResult(dispatchIntent(command));

  Future<VaultSecurityStatus> _dispatchVaultAsync(dynamic command) async =>
      _parseVaultSecurityResult(await dispatchIntentAsync(command));

  VaultSecurityStatus getVaultSecurityStatus() =>
      _dispatchVault('GetVaultSecurityStatus');

  Map<String, dynamic> _enableVaultCmd(
    String? passphrase,
    String? platformKeyB64,
    String? platformKeyAlias,
    bool? encryptBackupsByDefault,
    int? autoLockMinutes,
  ) =>
      {
        'EnableVaultEncryption': {
          'passphrase': ?passphrase,
          'platform_key_b64': ?platformKeyB64,
          'platform_key_alias': ?platformKeyAlias,
          'encrypt_backups_by_default': ?encryptBackupsByDefault,
          'auto_lock_minutes': ?autoLockMinutes,
        },
      };

  Future<VaultSecurityStatus> enableVaultEncryptionAsync({
    String? passphrase,
    String? platformKeyB64,
    String? platformKeyAlias,
    bool? encryptBackupsByDefault,
    int? autoLockMinutes,
  }) =>
      _dispatchVaultAsync(_enableVaultCmd(passphrase, platformKeyB64,
          platformKeyAlias, encryptBackupsByDefault, autoLockMinutes));

  Future<VaultSecurityStatus> disableVaultEncryptionAsync({
    String? passphrase,
    String? platformKeyB64,
  }) =>
      _dispatchVaultAsync({
        'DisableVaultEncryption': {
          'passphrase': ?passphrase,
          'platform_key_b64': ?platformKeyB64,
        },
      });

  Future<VaultSecurityStatus> unlockVaultAsync({
    String? passphrase,
    String? platformKeyB64,
  }) =>
      _dispatchVaultAsync({
        'UnlockVault': {
          'passphrase': ?passphrase,
          'platform_key_b64': ?platformKeyB64,
        },
      });

  VaultSecurityStatus lockVault() => _dispatchVault('LockVault');

  Map<String, dynamic> _changePassphraseCmd(
    String? currentPassphrase,
    String? currentPlatformKeyB64,
    String? newPassphrase,
    String? newPlatformKeyB64,
    String? newPlatformKeyAlias,
    bool clearPassphrase,
    bool clearPlatformLock,
    int? autoLockMinutes,
    bool? encryptBackupsByDefault,
  ) =>
      {
        'ChangeVaultPassphrase': {
          'current_passphrase': ?currentPassphrase,
          'current_platform_key_b64': ?currentPlatformKeyB64,
          'new_passphrase': ?newPassphrase,
          'new_platform_key_b64': ?newPlatformKeyB64,
          'new_platform_key_alias': ?newPlatformKeyAlias,
          'clear_passphrase': clearPassphrase,
          'clear_platform_lock': clearPlatformLock,
          'auto_lock_minutes': ?autoLockMinutes,
          'encrypt_backups_by_default': ?encryptBackupsByDefault,
        },
      };

  Future<VaultSecurityStatus> changeVaultPassphraseAsync({
    String? currentPassphrase,
    String? currentPlatformKeyB64,
    String? newPassphrase,
    String? newPlatformKeyB64,
    String? newPlatformKeyAlias,
    bool clearPassphrase = false,
    bool clearPlatformLock = false,
    int? autoLockMinutes,
    bool? encryptBackupsByDefault,
  }) =>
      _dispatchVaultAsync(_changePassphraseCmd(
          currentPassphrase,
          currentPlatformKeyB64,
          newPassphrase,
          newPlatformKeyB64,
          newPlatformKeyAlias,
          clearPassphrase,
          clearPlatformLock,
          autoLockMinutes,
          encryptBackupsByDefault));

  Map<String, dynamic> _encryptItemCmd(
    String scopeKind,
    String caseId,
    String? itemId,
    bool useVaultKey,
    String? passphrase,
    String? platformKeyB64,
    String? platformKeyAlias,
    String? labelHint,
  ) =>
      {
        'EncryptVaultItem': {
          'scope_kind': scopeKind,
          'case_id': caseId,
          'item_id': ?itemId,
          'use_vault_key': useVaultKey,
          'passphrase': ?passphrase,
          'platform_key_b64': ?platformKeyB64,
          'platform_key_alias': ?platformKeyAlias,
          'label_hint': ?labelHint,
        },
      };

  VaultSecurityStatus encryptVaultItem({
    required String scopeKind,
    required String caseId,
    String? itemId,
    bool useVaultKey = false,
    String? passphrase,
    String? platformKeyB64,
    String? platformKeyAlias,
    String? labelHint,
  }) =>
      _dispatchVault(_encryptItemCmd(scopeKind, caseId, itemId, useVaultKey,
          passphrase, platformKeyB64, platformKeyAlias, labelHint));

  Future<VaultSecurityStatus> encryptVaultItemAsync({
    required String scopeKind,
    required String caseId,
    String? itemId,
    bool useVaultKey = false,
    String? passphrase,
    String? platformKeyB64,
    String? platformKeyAlias,
    String? labelHint,
  }) =>
      _dispatchVaultAsync(_encryptItemCmd(scopeKind, caseId, itemId,
          useVaultKey, passphrase, platformKeyB64, platformKeyAlias, labelHint));

  Map<String, dynamic> _vaultItemKeyCmd(
    String intent,
    String scopeKind,
    String caseId,
    String? itemId,
    String? passphrase,
    String? platformKeyB64,
  ) =>
      {
        intent: {
          'scope_kind': scopeKind,
          'case_id': caseId,
          'item_id': ?itemId,
          'passphrase': ?passphrase,
          'platform_key_b64': ?platformKeyB64,
        },
      };

  VaultSecurityStatus decryptVaultItem({
    required String scopeKind,
    required String caseId,
    String? itemId,
    String? passphrase,
    String? platformKeyB64,
  }) =>
      _dispatchVault(_vaultItemKeyCmd('DecryptVaultItem', scopeKind, caseId,
          itemId, passphrase, platformKeyB64));

  Future<VaultSecurityStatus> decryptVaultItemAsync({
    required String scopeKind,
    required String caseId,
    String? itemId,
    String? passphrase,
    String? platformKeyB64,
  }) =>
      _dispatchVaultAsync(_vaultItemKeyCmd('DecryptVaultItem', scopeKind,
          caseId, itemId, passphrase, platformKeyB64));

  Future<VaultSecurityStatus> unlockVaultItemAsync({
    required String scopeKind,
    required String caseId,
    String? itemId,
    String? passphrase,
    String? platformKeyB64,
  }) =>
      _dispatchVaultAsync(_vaultItemKeyCmd('UnlockVaultItem', scopeKind,
          caseId, itemId, passphrase, platformKeyB64));

  VaultSecurityStatus lockVaultItem({
    required String scopeKind,
    required String caseId,
    String? itemId,
  }) =>
      _dispatchVault({
        'LockVaultItem': {
          'scope_kind': scopeKind,
          'case_id': caseId,
          'item_id': ?itemId,
        },
      });

  // ── Notification Bus Intents ────────────────────────────────────────────────

  NotificationPreferences _dispatchNotificationPrefs(
    dynamic command, {
    NotificationPreferences fallback = const NotificationPreferences(),
  }) {
    final raw =
        _dispatchMap(command, 'NotificationPreferences', 'preferences');
    return raw != null ? NotificationPreferences.fromJson(raw) : fallback;
  }

  NotificationPreferences getNotificationPreferences() =>
      _dispatchNotificationPrefs('GetNotificationPreferences');

  NotificationPreferences updateNotificationPreferences(
    NotificationPreferences preferences,
  ) =>
      _dispatchNotificationPrefs(
        {'UpdateNotificationPreferences': {'preferences': preferences.toJson()}},
        fallback: preferences,
      );

  NotificationBusSnapshot evaluateNotificationBus({double? referenceJdUt}) {
    final raw = _dispatchMap(
      {'EvaluateNotificationBus': {'reference_jd_ut': ?referenceJdUt}},
      'NotificationBusSnapshot',
      'snapshot',
    );
    return raw != null
        ? NotificationBusSnapshot.fromJson(raw)
        : const NotificationBusSnapshot(preferences: NotificationPreferences());
  }

  bool setChartAlertSubscription({
    required String caseId,
    required String chartId,
    required bool enabled,
    int? leadDays,
  }) =>
      _dispatchSuccess({
        'SetChartAlertSubscription': {
          'case_id': caseId,
          'chart_id': chartId,
          'enabled': enabled,
          'lead_days': ?leadDays,
        },
      });

  /// Per-person alert types; null restores the global defaults.
  bool setChartAlertCategories({
    required String caseId,
    required String chartId,
    List<String>? categories,
  }) =>
      _dispatchSuccess({
        'SetChartAlertCategories': {
          'case_id': caseId,
          'chart_id': chartId,
          'categories': categories,
        },
      });

  NotificationPreferences subscribeChartDashaAlerts({
    required String caseId,
    required String chartId,
    required bool enabled,
    String? system,
    int? minLevel,
    String? yearBasis,
    int? leadDays,
  }) {
    final raw = _dispatchMap(
      {
        'SubscribeChartDashaAlerts': {
          'case_id': caseId,
          'chart_id': chartId,
          'enabled': enabled,
          'system': ?system,
          'min_level': ?minLevel,
          'year_basis': ?yearBasis,
          'lead_days': ?leadDays,
        },
      },
      'NotificationPreferences',
      'preferences',
    );
    return raw != null
        ? NotificationPreferences.fromJson(raw)
        : getNotificationPreferences();
  }

  bool markNotificationsDelivered(List<String> ids) =>
      _dispatchSuccess({'MarkNotificationsDelivered': {'ids': ids}});

  bool dismissNotification(String alertId) =>
      _dispatchSuccess({'DismissNotification': {'alert_id': alertId}});

  bool snoozeNotification(String alertId, {int hours = 24}) =>
      _dispatchSuccess(
        {'SnoozeNotification': {'alert_id': alertId, 'hours': hours}},
      );

  // ── Chart Metadata, Contacts/vCard & Encrypted Media Intents ────────────────

  Map<String, dynamic>? updateChartMetadata({
    required String caseId,
    required String chartId,
    String? subjectDesignation,
    bool? alertsOptIn,
    bool clearAlertsOptIn = false,
    ChartContactInfo? contactInfo,
    bool clearContactInfo = false,
    bool? preferUserDefaults,
  }) =>
      _dispatchMap(
        {
          'UpdateChartMetadata': {
            'case_id': caseId,
            'chart_id': chartId,
            'subject_designation': ?subjectDesignation,
            'alerts_opt_in': ?alertsOptIn,
            'clear_alerts_opt_in': clearAlertsOptIn,
            if (contactInfo != null) 'contact_info': contactInfo.toJson(),
            'clear_contact_info': clearContactInfo,
            'prefer_user_defaults': ?preferUserDefaults,
          },
        },
        'CaseDetail',
        'case',
      );

  Map<String, dynamic>? setChartVarga({
    required String caseId,
    required String chartId,
    required String vargaDivision,
    Map<String, dynamic>? vargaConventions,
  }) =>
      _dispatchMap(
        {
          'SetChartVarga': {
            'case_id': caseId,
            'chart_id': chartId,
            'varga_division': vargaDivision.toUpperCase(),
            'varga_conventions': ?vargaConventions,
          },
        },
        'CaseDetail',
        'case',
      );

  String exportChartVCard({
    required String caseId,
    required String chartId,
  }) =>
      (_dispatchMap(
        {'ExportChartVCard': {'case_id': caseId, 'chart_id': chartId}},
        'VCardData',
      )?['vcard'] as String?) ??
      '';

  List<Map<String, dynamic>> importContactsVcf({
    required String vcfRaw,
    String? defaultDesignation,
    String? attachCaseId,
  }) =>
      _dispatchList(
        {
          'ImportContactsVcf': {
            'vcf_raw': vcfRaw,
            'default_designation': ?defaultDesignation,
            'attach_case_id': ?attachCaseId,
          },
        },
        'ImportedCases',
        'cases',
      );

  ({Map<String, dynamic>? item, Uint8List bytes}) readCaseMediaBytes({
    required String caseId,
    required String mediaId,
  }) {
    final mb = _dispatchMap(
      {'ReadCaseMediaBytes': {'case_id': caseId, 'media_id': mediaId}},
      'MediaBytes',
    );
    if (mb == null) return (item: null, bytes: Uint8List(0));
    final item = (mb['item'] as Map?)?.cast<String, dynamic>();
    final b64 = (mb['data_base64'] as String?) ?? '';
    return (item: item, bytes: b64.isEmpty ? Uint8List(0) : base64Decode(b64));
  }

  /// Sets a chart's photo to an image in the case media; [mediaId] null clears it.
  Map<String, dynamic>? setChartPhoto({
    required String caseId,
    required String chartId,
    String? mediaId,
    String altText = '',
  }) =>
      _dispatchMap(
        {
          'SetChartPhoto': {
            'case_id': caseId,
            'chart_id': chartId,
            'media_id': ?mediaId,
            'alt_text': altText,
          },
        },
        'CaseDetail',
        'case',
      );

  /// Copies an image file into the case media and makes it the chart's photo.
  Map<String, dynamic>? importChartPhoto({
    required String caseId,
    required String chartId,
    required String sourcePath,
    String? displayName,
    String altText = '',
  }) =>
      _dispatchMap(
        {
          'ImportChartPhoto': {
            'case_id': caseId,
            'chart_id': chartId,
            'source_path': sourcePath,
            'display_name': ?displayName,
            'alt_text': altText,
          },
        },
        'CaseDetail',
        'case',
      );

  // ─── PARABOLA PowerGlove (`powerglove-v1`) & `.pcalc.json` Case Artifacts ──────

  Map<String, dynamic> runParabolaScript({
    required String script,
    int? maxSteps,
    int? maxHits,
  }) =>
      _dispatchMapRequired(
        {
          'RunParabolaScript': {
            'script': script,
            'max_steps': ?maxSteps,
            'max_hits': ?maxHits,
          },
        },
        'ParabolaScriptExecuted',
        field: 'result',
        fallbackError: 'Failed to execute PARABOLA PowerGlove.',
      );

  Map<String, dynamic> validateParabolaScript(String script) =>
      _dispatchMapRequired(
        {'ValidateParabolaScript': {'script': script}},
        'ParabolaScriptValidated',
        field: 'report',
        fallbackError: 'Failed to validate PARABOLA PowerGlove.',
      );

  List<Map<String, dynamic>> getScriptCompletions({
    required String prefix,
    String context = 'script',
  }) =>
      _dispatchList(
        {'GetScriptCompletions': {'prefix': prefix, 'context': context}},
        'ScriptCompletions',
        'items',
        throwOnError: false,
      );

  Map<String, dynamic>? getScriptLanguageGuide() => _dispatchMap(
        'GetScriptLanguageGuide',
        'ScriptLanguageGuide',
        'guide',
      );

  Map<String, dynamic> runScriptToCase({
    required String script,
    String? caseId,
    String? caseTitle,
    String? calcTitle,
    String? notes,
    int? maxSteps,
    int? maxHits,
  }) =>
      _dispatchMapRequired(
        {
          'RunScriptToCase': {
            'script': script,
            if (caseId != null && caseId.isNotEmpty) 'case_id': caseId,
            if (caseTitle != null && caseTitle.isNotEmpty)
              'case_title': caseTitle,
            if (calcTitle != null && calcTitle.isNotEmpty)
              'calc_title': calcTitle,
            if (notes != null && notes.isNotEmpty) 'notes': notes,
            'max_steps': ?maxSteps,
            'max_hits': ?maxHits,
          },
        },
        'ScriptSavedToCase',
        fallbackError: 'Failed saving script calculation into Case.',
      );

  Map<String, dynamic>? deleteCaseCalculation({
    required String caseId,
    required String calcId,
  }) =>
      _dispatchMap(
        {'DeleteCaseCalculation': {'case_id': caseId, 'calc_id': calcId}},
        'CaseDetail',
        'case',
      );

  // ─── Unified Multi-Format Document Export ──────────────────────────────

  Map<String, dynamic> exportDocument({
    required String artifactKind,
    required String format,
    String? caseId,
    String? itemId,
    double? jdUt,
    double? lat,
    double? lon,
    String? hsys,
    int? siderealAyanamsa,
    String? title,
    int? year,
    int? lotIndex,
    String? vargaDivision,
    String? outputPath,
  }) =>
      _dispatchMapRequired(
        {
          'ExportDocument': {
            'artifact_kind': artifactKind,
            'format': format,
            'case_id': ?caseId,
            'item_id': ?itemId,
            'jd_ut': ?jdUt,
            'lat': ?lat,
            'lon': ?lon,
            'hsys': ?hsys,
            'sidereal_ayanamsa': ?siderealAyanamsa,
            'title': ?title,
            'year': ?year,
            'lot_index': ?lotIndex,
            'varga_division': ?vargaDivision,
            'output_path': ?outputPath,
          },
        },
        'DocumentExported',
        field: 'document',
        fallbackError: 'Failed exporting document.',
      );

  // ─── LAN WebSocket Pairing & Bidirectional Sync (`parabola-lan-v1`) ───

  Map<String, dynamic>? lanGetStatus() =>
      _dispatchMap('LanGetStatus', 'LanStatus', 'status');

  Map<String, dynamic>? lanSetDeviceConfig({
    String? deviceName,
    int? listenPort,
    bool? autoStartOnDesktop,
  }) =>
      _dispatchMap(
        {
          'LanSetDeviceConfig': {
            'device_name': ?deviceName,
            'listen_port': ?listenPort,
            'auto_start_on_desktop': ?autoStartOnDesktop,
          },
        },
        'LanStatus',
        'status',
      );

  Map<String, dynamic> lanOpenPairingSession({
    String? wsUrl,
    int ttlSecs = 120,
  }) =>
      _dispatchMapRequired(
        {
          'LanOpenPairingSession': {
            if (wsUrl != null && wsUrl.isNotEmpty) 'ws_url': wsUrl,
            'ttl_secs': ttlSecs,
          },
        },
        'LanPairingSessionOpened',
        field: 'offer',
        fallbackError: 'Failed opening LAN pairing session.',
      );

  void lanCancelPairingSession() => dispatchIntent('LanCancelPairingSession');

  Map<String, dynamic> lanBuildPairRequest(String uri) => _dispatchMapRequired(
        {'LanBuildPairRequest': {'uri': uri}},
        'LanPairRequestBuilt',
        fallbackError: 'Failed building LAN pair request.',
      );

  Map<String, dynamic> lanHandlePairRequest(Map<String, dynamic> request) =>
      _dispatchMapRequired(
        {'LanHandlePairRequest': {'request': request}},
        'LanPairAccepted',
        field: 'accepted',
        fallbackError: 'Pairing request rejected.',
      );

  Map<String, dynamic> lanCompleteClientPairing({
    required String uri,
    required Map<String, dynamic> accepted,
  }) =>
      _dispatchMapRequired(
        {'LanCompleteClientPairing': {'uri': uri, 'accepted': accepted}},
        'LanPeerUpdated',
        field: 'peer',
        fallbackError: 'Failed completing client pairing.',
      );

  List<Map<String, dynamic>> lanListPeers() => _dispatchList(
        'LanListPeers',
        'LanPeersList',
        'peers',
        throwOnError: false,
      );

  bool lanRevokePeer(String peerId) => _dispatchBool(
        {'LanRevokePeer': {'peer_id': peerId}},
        'LanPeerRevoked',
        'revoked',
      );

  Map<String, dynamic>? lanUpdatePeerPermissions({
    required String peerId,
    bool? allowOpenRemote,
    bool? allowReceiveDocuments,
    bool? allowVaultSync,
    String? wsUrl,
  }) =>
      _dispatchMap(
        {
          'LanUpdatePeerPermissions': {
            'peer_id': peerId,
            'allow_open_remote': ?allowOpenRemote,
            'allow_receive_documents': ?allowReceiveDocuments,
            'allow_vault_sync': ?allowVaultSync,
            'ws_url': ?wsUrl,
          },
        },
        'LanPeerUpdated',
        'peer',
      );

  String lanCreateAuthChallenge() =>
      (_dispatchMapRequired(
        'LanCreateAuthChallenge',
        'LanChallengeCreated',
        fallbackError: 'Failed creating LAN auth challenge.',
      )['challenge_b64'] as String?) ??
      '';

  Map<String, dynamic> lanComputeClientAuth({
    required String peerId,
    required String serverChallengeB64,
  }) =>
      _dispatchMapRequired(
        {
          'LanComputeClientAuth': {
            'peer_id': peerId,
            'server_challenge_b64': serverChallengeB64,
          },
        },
        'LanClientAuthComputed',
        field: 'hello',
        fallbackError: 'Failed computing client LAN auth.',
      );

  Map<String, dynamic> lanVerifyClientAuth({
    required String peerId,
    required String serverChallengeB64,
    required String clientAuthTag,
    required String clientChallengeB64,
  }) =>
      _dispatchMapRequired(
        {
          'LanVerifyClientAuth': {
            'peer_id': peerId,
            'server_challenge_b64': serverChallengeB64,
            'client_auth_tag': clientAuthTag,
            'client_challenge_b64': clientChallengeB64,
          },
        },
        'LanClientAuthVerified',
        field: 'verified',
        fallbackError: 'LAN peer authentication rejected.',
      );

  bool lanVerifyServerAuth({
    required String peerId,
    required String clientChallengeB64,
    required String serverChallengeB64,
    required String serverAuthTag,
  }) =>
      _dispatchBool(
        {
          'LanVerifyServerAuth': {
            'peer_id': peerId,
            'client_challenge_b64': clientChallengeB64,
            'server_challenge_b64': serverChallengeB64,
            'server_auth_tag': serverAuthTag,
          },
        },
        'LanServerAuthVerified',
        'valid',
        throwOnError: false,
      );

  Map<String, dynamic> lanSealPeerMessage({
    required String peerId,
    required int seq,
    required String msgType,
    required dynamic payload,
  }) =>
      _dispatchMapRequired(
        {
          'LanSealPeerMessage': {
            'peer_id': peerId,
            'seq': seq,
            'msg_type': msgType,
            'payload': payload,
          },
        },
        'LanMessageSealed',
        field: 'envelope',
        fallbackError: 'Failed sealing LAN peer frame.',
      );

  Map<String, dynamic> lanOpenPeerMessage({
    required String peerId,
    required Map<String, dynamic> envelope,
  }) =>
      _dispatchMapRequired(
        {'LanOpenPeerMessage': {'peer_id': peerId, 'envelope': envelope}},
        'LanMessageOpened',
        field: 'frame',
        fallbackError: 'Failed authenticating LAN peer frame.',
      );

  Map<String, dynamic> lanBuildVaultSnapshot({
    List<String> caseIds = const [],
    bool includeMedia = true,
  }) =>
      _dispatchMapRequired(
        {
          'LanBuildVaultSnapshot': {
            'case_ids': caseIds,
            'include_media': includeMedia,
          },
        },
        'LanVaultSnapshotBuilt',
        field: 'snapshot',
        fallbackError: 'Failed building LAN vault snapshot.',
      );

  Map<String, dynamic> lanApplyVaultSnapshot(String archiveB64) =>
      _dispatchMapRequired(
        {'LanApplyVaultSnapshot': {'archive_b64': archiveB64}},
        'BackupRestored',
        field: 'report',
        fallbackError: 'Failed merging LAN vault snapshot.',
      );

  Map<String, dynamic> lanIngestDocumentHandoff(
          Map<String, dynamic> handoff) =>
      _dispatchMapRequired(
        {'LanIngestDocumentHandoff': {'handoff': handoff}},
        'LanHandoffIngested',
        field: 'result',
        fallbackError: 'Failed ingesting LAN document handoff.',
      );

  // ─── Cross-Platform OS Widgets (`widget.*`) ────────────────────────────────
  // Lookups the studio renders directly answer empty on failure; evaluation
  // throws the core's reason (callers catch it and show their error state).

  Map<String, dynamic> listWidgetPresets() =>
      _dispatchMap('ListWidgetPresets', 'WidgetPresets', null, false) ??
      const {};

  List<Map<String, dynamic>> listWidgetConfigs() => _dispatchList(
      'ListWidgetConfigs', 'WidgetConfigs', 'configs',
      throwOnError: false);

  Map<String, dynamic>? saveWidgetConfig(Map<String, dynamic> config) =>
      _dispatchMap(
        {'SaveWidgetConfig': {'config': config}},
        'WidgetConfigSaved',
        'config',
        false,
      );

  bool deleteWidgetConfig(String id) {
    try {
      return _dispatchBool(
        {'DeleteWidgetConfig': {'id': id}},
        'WidgetConfigDeleted',
        'deleted',
      );
    } catch (_) {
      return false;
    }
  }

  Map<String, dynamic> evaluateWidget({
    String? widgetId,
    Map<String, dynamic>? config,
    double? jdUt,
  }) =>
      _dispatchMapRequired(
        {
          'EvaluateWidget': {
            'widget_id': ?widgetId,
            'config': ?config,
            'jd_ut': ?jdUt,
          },
        },
        'WidgetSnapshot',
        field: 'snapshot',
        fallbackError: 'Could not evaluate the widget.',
      );

  Map<String, dynamic> computeWidgetTimeline({
    String? widgetId,
    Map<String, dynamic>? config,
    double? startJdUt,
    int hours = 24,
  }) =>
      _dispatchMapRequired(
        {
          'ComputeWidgetTimeline': {
            'widget_id': ?widgetId,
            'config': ?config,
            'start_jd_ut': ?startJdUt,
            'hours': hours,
          },
        },
        'WidgetTimeline',
        field: 'bundle',
        fallbackError: 'Could not compute the widget timeline.',
      );

  /// The `parabola-watch-v1` snapshot for Wear OS / Apple Watch (src/watch.rs).
  Map<String, dynamic> computeWatchSnapshot({double? startJdUt}) =>
      _dispatchMapRequired(
        {
          'ComputeWatchSnapshot': {'start_jd_ut': ?startJdUt},
        },
        'WatchSnapshot',
        field: 'snapshot',
        fallbackError: 'Could not compute the watch snapshot.',
      );

  /// Applies a command a watch sent (its JSON as received). Returns
  /// `{action: resync|open|ignored, deepLink?, reason?}`.
  Map<String, dynamic> applyWatchCommand(String commandJson) =>
      _dispatchMapRequired(
        {
          'ApplyWatchCommand': {'command': commandJson},
        },
        'WatchCommandOutcome',
        field: 'outcome',
        fallbackError: 'Could not apply the watch command.',
      );

  Map<String, dynamic> exportWidgetAdaptiveCard({
    String? widgetId,
    Map<String, dynamic>? config,
    double? jdUt,
  }) =>
      _dispatchMap(
        {
          'ExportWidgetAdaptiveCard': {
            'widget_id': ?widgetId,
            'config': ?config,
            'jd_ut': ?jdUt,
          },
        },
        'WidgetAdaptiveCard',
        'card',
        false,
      ) ??
      const {};

  Map<String, dynamic>? renderWidgetShareCard({
    String? widgetId,
    Map<String, dynamic>? config,
    String aspect = 'story_9x16',
    double? jdUt,
    String? outputPath,
  }) =>
      _dispatchMap(
        {
          'RenderWidgetShareCard': {
            'widget_id': ?widgetId,
            'config': ?config,
            'aspect': aspect,
            'jd_ut': ?jdUt,
            'output_path': ?outputPath,
          },
        },
        'WidgetCardRendered',
        'card',
        false,
      );

  // ─── Live chart-wheel widget (src/widget_wheel.rs) ─────────────────────────
  /// One frame: `png_base64` (empty with [skipPng]), `summary`, `generated_jd`,
  /// `next_change_jd`, and the positions (`planets`, `cusps`, `transit_planets`,
  /// `cross_aspects` …) for painting with ChartWheelPainter.
  Map<String, dynamic> renderChartWheel(Map<String, dynamic> request) =>
      _dispatchMapRequired(
        {'RenderChartWheelPng': request},
        'ChartWheelRendered',
        field: 'frame',
        fallbackError: 'Could not render the chart wheel.',
      );

  List<Map<String, dynamic>> renderChartWheelTimeline(
          Map<String, dynamic> request,
          {List<double>? jds, int? count, double? stepMinutes}) =>
      _dispatchList(
        {
          'RenderChartWheelTimeline': {
            ...request,
            'jds': ?jds,
            'count': ?count,
            'step_minutes': ?stepMinutes,
          },
        },
        'ChartWheelTimeline',
        'frames',
      );

  List<Map<String, dynamic>> listDesktopChartWidgets() => _dispatchList(
      // JSON form: the core's text parser does not know this name.
      {'ListDesktopChartWidgets': null}, 'DesktopChartWidgets', 'widgets',
      throwOnError: false);

  Map<String, dynamic>? saveDesktopChartWidget(Map<String, dynamic> widget) =>
      _dispatchMap(
        {'SaveDesktopChartWidget': {'widget': widget}},
        'DesktopChartWidgetSaved',
        'widget',
        false,
      );

  bool deleteDesktopChartWidget(String id) {
    try {
      return _dispatchBool(
        {'DeleteDesktopChartWidget': {'id': id}},
        'WidgetConfigDeleted',
        'deleted',
      );
    } catch (_) {
      return false;
    }
  }
}

// ─── Optional Aphelion Daemon Unix Socket Client (with FFI Fallback) ──────────

class DaemonClient {
  final String socketPath;
  DaemonClient({String? socketPath}) : socketPath = socketPath ?? defaultSocketPath;

  /// Mirrors apheliond_socket_path() in src/recon.rs: the user's private
  /// runtime dir, never a shared /tmp path another user could impersonate.
  static String get defaultSocketPath {
    final env = Platform.environment;
    final dir = env['XDG_RUNTIME_DIR'] ?? env['HOME'] ?? Directory.systemTemp.path;
    return '$dir/parabola.sock';
  }

  Future<bool> get socketExists async =>
      FileSystemEntity.typeSync(socketPath) != FileSystemEntityType.notFound;

  Future<dynamic> sendIntent(
    dynamic commandOrString, {
    Duration timeout = const Duration(seconds: 2),
  }) async {
    final socket = await Socket.connect(
      InternetAddress(socketPath, type: InternetAddressType.unix),
      0,
      timeout: timeout,
    );
    try {
      final payload = commandOrString is String
          ? commandOrString.trim()
          : jsonEncode(commandOrString);
      socket.write('$payload\n');
      await socket.flush();

      final chunks = <int>[];
      await for (final data in socket.timeout(timeout)) {
        chunks.addAll(data);
        final text = utf8.decode(chunks, allowMalformed: true);
        if (text.contains('\n')) {
          final firstLine = text.split('\n').first.trim();
          final decoded = jsonDecode(firstLine);
          if (decoded is Map && decoded.containsKey('CommandResult')) {
            return decoded['CommandResult'];
          }
          return decoded;
        }
      }
      if (chunks.isEmpty) {
        throw StateError('Empty response from apheliond');
      }
      final decoded = jsonDecode(utf8.decode(chunks));
      if (decoded is Map && decoded.containsKey('CommandResult')) {
        return decoded['CommandResult'];
      }
      return decoded;
    } finally {
      await socket.close();
    }
  }

  Future<bool> isDaemonAvailable() async {
    try {
      if (!await socketExists) return false;
      final res = await sendIntent('Ping',
          timeout: const Duration(milliseconds: 500));
      return res == 'Pong';
    } catch (_) {
      return false;
    }
  }

  Future<({bool fromDaemon, dynamic result})> dispatchWithFallback(
      dynamic commandOrString) async {
    try {
      if (await socketExists) {
        final res = await sendIntent(commandOrString);
        return (fromDaemon: true, result: res);
      }
    } catch (_) {}
    final local = ParabolaBridge().dispatchIntent(commandOrString);
    return (fromDaemon: false, result: local);
  }
}
