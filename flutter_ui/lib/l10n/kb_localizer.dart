import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class ParabolaLanguageOption {
  final String code;
  final String nativeName;
  final String englishName;
  final String shortBadge;
  final Locale locale;
  final bool isRtl;

  const ParabolaLanguageOption({
    required this.code,
    required this.nativeName,
    required this.englishName,
    required this.shortBadge,
    required this.locale,
    this.isRtl = false,
  });
}

const List<ParabolaLanguageOption> kParabolaLanguages = [
  ParabolaLanguageOption(
    code: 'en',
    nativeName: 'English',
    englishName: 'English',
    shortBadge: 'EN',
    locale: Locale('en'),
  ),
  ParabolaLanguageOption(
    code: 'es',
    nativeName: 'Español',
    englishName: 'Spanish',
    shortBadge: 'ES',
    locale: Locale('es'),
  ),
  ParabolaLanguageOption(
    code: 'fr',
    nativeName: 'Français',
    englishName: 'French',
    shortBadge: 'FR',
    locale: Locale('fr'),
  ),
  ParabolaLanguageOption(
    code: 'ja',
    nativeName: '日本語',
    englishName: 'Japanese',
    shortBadge: 'JA',
    locale: Locale('ja'),
  ),
  ParabolaLanguageOption(
    code: 'el',
    nativeName: 'Ελληνικά',
    englishName: 'Greek',
    shortBadge: 'EL',
    locale: Locale('el'),
  ),
  ParabolaLanguageOption(
    code: 'ru',
    nativeName: 'Русский',
    englishName: 'Russian',
    shortBadge: 'RU',
    locale: Locale('ru'),
  ),
  ParabolaLanguageOption(
    code: 'ar',
    nativeName: 'العربية',
    englishName: 'Arabic',
    shortBadge: 'AR',
    locale: Locale('ar'),
    isRtl: true,
  ),
  ParabolaLanguageOption(
    code: 'pt_BR',
    nativeName: 'Português (Brasil)',
    englishName: 'Brazilian Portuguese',
    shortBadge: 'PT',
    locale: Locale('pt', 'BR'),
  ),
  ParabolaLanguageOption(
    code: 'hi',
    nativeName: 'हिन्दी',
    englishName: 'Hindi',
    shortBadge: 'HI',
    locale: Locale('hi'),
  ),
  ParabolaLanguageOption(
    code: 'bn',
    nativeName: 'বাংলা',
    englishName: 'Bengali',
    shortBadge: 'BN',
    locale: Locale('bn'),
  ),
  ParabolaLanguageOption(
    code: 'mr',
    nativeName: 'मराठी',
    englishName: 'Marathi',
    shortBadge: 'MR',
    locale: Locale('mr'),
  ),
  ParabolaLanguageOption(
    code: 'ta',
    nativeName: 'தமிழ்',
    englishName: 'Tamil',
    shortBadge: 'TA',
    locale: Locale('ta'),
  ),
  ParabolaLanguageOption(
    code: 'zh_Hans',
    nativeName: '简体中文',
    englishName: 'Chinese (Simplified)',
    shortBadge: '简',
    locale: Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
  ),
  ParabolaLanguageOption(
    code: 'zh_Hant',
    nativeName: '繁體中文',
    englishName: 'Chinese (Traditional)',
    shortBadge: '繁',
    locale: Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
  ),
  ParabolaLanguageOption(
    code: 'ko',
    nativeName: '한국어',
    englishName: 'Korean',
    shortBadge: 'KO',
    locale: Locale('ko'),
  ),
];

List<Locale> get kParabolaSupportedLocales =>
    [for (final o in kParabolaLanguages) o.locale];

String normalizeLanguageCode(String? raw) {
  final cleaned = (raw ?? '').trim().replaceAll('-', '_').toLowerCase();
  switch (cleaned) {
    case '':
    case 'en':
    case 'en_us':
    case 'en_gb':
    case 'english':
      return 'en';
    case 'es':
    case 'es_es':
    case 'es_419':
    case 'spanish':
      return 'es';
    case 'fr':
    case 'fr_fr':
    case 'french':
      return 'fr';
    case 'ja':
    case 'jp':
    case 'ja_jp':
    case 'japanese':
      return 'ja';
    case 'el':
    case 'gr':
    case 'el_gr':
    case 'greek':
      return 'el';
    case 'ru':
    case 'ru_ru':
    case 'russian':
      return 'ru';
    case 'ar':
    case 'ar_sa':
    case 'ar_eg':
    case 'arabic':
      return 'ar';
    case 'pt_br':
    case 'pt':
    case 'pt_pt':
    case 'portuguese':
      return 'pt_BR';
    case 'hi':
    case 'hi_in':
    case 'hindi':
      return 'hi';
    case 'bn':
    case 'bn_in':
    case 'bn_bd':
    case 'bengali':
    case 'bangla':
      return 'bn';
    case 'mr':
    case 'mr_in':
    case 'marathi':
      return 'mr';
    case 'ta':
    case 'ta_in':
    case 'ta_lk':
    case 'ta_sg':
    case 'tamil':
      return 'ta';
    case 'zh_hans':
    case 'zh_cn':
    case 'zh_sg':
    case 'zh':
    case 'zh_chs':
      return 'zh_Hans';
    case 'zh_hant':
    case 'zh_tw':
    case 'zh_hk':
    case 'zh_mo':
    case 'zh_cht':
      return 'zh_Hant';
    case 'ko':
    case 'kr':
    case 'ko_kr':
    case 'korean':
      return 'ko';
    default:
      return 'en';
  }
}

String? normalizeOptionalLanguageCode(String? raw) {
  final trimmed = (raw ?? '').trim();
  if (trimmed.isEmpty) return null;
  final low = trimmed.toLowerCase();
  if (low == 'none' || low == 'off' || low == 'null') return null;
  return normalizeLanguageCode(trimmed);
}

ParabolaLanguageOption languageOptionFor(String? code) {
  final norm = normalizeLanguageCode(code);
  return kParabolaLanguages.firstWhere(
    (o) => o.code == norm,
    orElse: () => kParabolaLanguages.first,
  );
}

class KbLocalizer {
  static final Map<String, Map<String, dynamic>> _packs = {};
  static final Map<String, Future<void>> _inflight = {};
  static VoidCallback? onPackLoaded;

  static void clearCacheForTest() {
    _packs.clear();
    _inflight.clear();
  }

  static Future<void> ensureLoaded(String? langCode) async {
    final norm = normalizeLanguageCode(langCode);
    if (norm == 'en' || _packs.containsKey(norm)) return;
    final pending = _inflight[norm];
    if (pending != null) {
      await pending;
      return;
    }
    final fut = _loadPackAsync(norm);
    _inflight[norm] = fut;
    try {
      await fut;
    } finally {
      _inflight.remove(norm);
    }
  }

  static Future<void> _loadPackAsync(String norm) async {
    try {
      final raw = await rootBundle.loadString('assets/l10n/kb_$norm.json');
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        _packs[norm] = decoded;
        onPackLoaded?.call();
        return;
      }
    } catch (_) {}
    _tryLoadFromDiskSync(norm);
  }

  static Map<String, dynamic>? _tryLoadFromDiskSync(String norm) {
    if (norm == 'en') return null;
    if (_packs.containsKey(norm)) return _packs[norm];
    for (final p in [
      'assets/l10n/kb_$norm.json',
      'flutter_ui/assets/l10n/kb_$norm.json',
    ]) {
      try {
        final f = File(p);
        if (f.existsSync()) {
          final decoded = jsonDecode(f.readAsStringSync());
          if (decoded is Map<String, dynamic>) {
            _packs[norm] = decoded;
            return decoded;
          }
        }
      } catch (_) {}
    }
    return null;
  }

  static Map<String, dynamic>? getPack(String? langCode) {
    final norm = normalizeLanguageCode(langCode);
    if (norm == 'en') return null;
    return _packs[norm] ?? _tryLoadFromDiskSync(norm);
  }

  static String localizeCategory(String id, String fallback, [String? langCode]) {
    final pack = getPack(langCode);
    final cats = pack?['categories'];
    if (cats is Map && cats[id] is String && (cats[id] as String).trim().isNotEmpty) {
      return cats[id] as String;
    }
    return fallback;
  }

  static Map<String, dynamic> localizeLens(Map<String, dynamic> raw, [String? langCode]) {
    final pack = getPack(langCode);
    if (pack == null) return raw;
    final lenses = pack['lenses'];
    final id = raw['id'] as String?;
    if (lenses is Map && id != null && lenses[id] is Map) {
      final loc = (lenses[id] as Map).cast<String, dynamic>();
      final out = Map<String, dynamic>.from(raw);
      if (loc['label'] is String && (loc['label'] as String).isNotEmpty) {
        out['label'] = loc['label'];
      }
      if (loc['description'] is String && (loc['description'] as String).isNotEmpty) {
        out['description'] = loc['description'];
      }
      return out;
    }
    return raw;
  }

  static Map<String, dynamic> localizeArticle(Map<String, dynamic> raw, [String? langCode]) {
    final pack = getPack(langCode);
    if (pack == null) return raw;
    final slug = (raw['slug'] as String?) ?? '';
    final out = Map<String, dynamic>.from(raw);
    _applyExpansion(out, pack, slug);

    // 1. Static built-in article match
    final articles = pack['articles'];
    if (articles is Map && articles[slug] is Map) {
      final tr = (articles[slug] as Map).cast<String, dynamic>();
      _applyTextMap(out, tr);
      return out;
    }

    // 2. Dynamic zodiac categories fallback
    final zod = pack['zodiac'];
    if (zod is! Map) return out;

    final signs = zod['signs'];
    if (slug.startsWith('kb://signs/') && signs is Map && signs[slug] is Map) {
      final tr = (signs[slug] as Map).cast<String, dynamic>();
      if (tr['name'] is String && (tr['name'] as String).isNotEmpty) {
        out['title'] = '${out['symbol'] ?? ''} ${tr['name']}'.trim();
      }
      if (tr['overview'] is String && (tr['overview'] as String).isNotEmpty) {
        out['astrology'] = tr['overview'];
      }
      if (tr['astronomyNote'] is String && (tr['astronomyNote'] as String).isNotEmpty) {
        out['astronomy'] = tr['astronomyNote'];
      }
      return out;
    }

    final houses = zod['houses'];
    if (slug.startsWith('kb://houses/') && houses is Map && houses[slug] is Map) {
      final tr = (houses[slug] as Map).cast<String, dynamic>();
      if (tr['title'] is String && (tr['title'] as String).isNotEmpty) {
        out['title'] = tr['title'];
      }
      if (tr['overview'] is String && (tr['overview'] as String).isNotEmpty) {
        out['astrology'] = tr['overview'];
      }
      if (tr['diurnalZone'] is String && (tr['diurnalZone'] as String).isNotEmpty) {
        out['astronomy'] = tr['diurnalZone'];
      }
      return out;
    }

    final naks = zod['nakshatras'];
    if (slug.startsWith('kb://nakshatras/') && naks is Map && naks[slug] is Map) {
      final tr = (naks[slug] as Map).cast<String, dynamic>();
      if (tr['name'] is String && (tr['name'] as String).isNotEmpty) {
        out['title'] = tr['name'];
      }
      if (tr['deity'] is String && tr['shakti'] is String) {
        out['subtitle'] = '${tr['deity']} • ${tr['shakti']}';
      }
      if (tr['interpretation'] is String && (tr['interpretation'] as String).isNotEmpty) {
        out['astrology'] = tr['interpretation'];
      }
      return out;
    }

    return out;
  }

  static void _applyExpansion(
    Map<String, dynamic> dst,
    Map<String, dynamic> pack,
    String slug,
  ) {
    final expansions = pack['expansions'];
    if (expansions is! Map) return;
    final tr = expansions[slug];
    if (tr is! Map) return;
    final rawExp = dst['expansion'];
    if (rawExp is! Map) return;
    final exp = Map<String, dynamic>.from(rawExp.cast<String, dynamic>());

    if (tr['disambiguation'] is String &&
        (tr['disambiguation'] as String).trim().isNotEmpty) {
      exp['disambiguation'] = tr['disambiguation'];
    }
    if (tr['inDepth'] is String && (tr['inDepth'] as String).trim().isNotEmpty) {
      exp['inDepth'] = tr['inDepth'];
    }
    final trAmb = tr['ambiguities'];
    final expAmb = exp['ambiguities'];
    if (trAmb is List && expAmb is List) {
      final merged = <Map<String, dynamic>>[];
      for (var i = 0; i < expAmb.length; i++) {
        final dstAmb = Map<String, dynamic>.from(
          (expAmb[i] as Map).cast<String, dynamic>(),
        );
        if (i < trAmb.length && trAmb[i] is Map) {
          final srcAmb = (trAmb[i] as Map).cast<String, dynamic>();
          if (srcAmb['term'] is String &&
              (srcAmb['term'] as String).trim().isNotEmpty) {
            dstAmb['term'] = srcAmb['term'];
          }
          final srcMeanings = srcAmb['meanings'];
          final dstMeanings = dstAmb['meanings'];
          if (srcMeanings is List && dstMeanings is List) {
            final meanings = <Map<String, dynamic>>[];
            for (var j = 0; j < dstMeanings.length; j++) {
              final dstMeaning = Map<String, dynamic>.from(
                (dstMeanings[j] as Map).cast<String, dynamic>(),
              );
              if (j < srcMeanings.length && srcMeanings[j] is Map) {
                final srcMeaning =
                    (srcMeanings[j] as Map).cast<String, dynamic>();
                if (srcMeaning['traditionOrAuthor'] is String &&
                    (srcMeaning['traditionOrAuthor'] as String)
                        .trim()
                        .isNotEmpty) {
                  dstMeaning['traditionOrAuthor'] =
                      srcMeaning['traditionOrAuthor'];
                }
                if (srcMeaning['meaning'] is String &&
                    (srcMeaning['meaning'] as String).trim().isNotEmpty) {
                  dstMeaning['meaning'] = srcMeaning['meaning'];
                }
              }
              meanings.add(dstMeaning);
            }
            dstAmb['meanings'] = meanings;
          }
        }
        merged.add(dstAmb);
      }
      exp['ambiguities'] = merged;
    }
    dst['expansion'] = exp;
  }

  static void _applyTextMap(Map<String, dynamic> dst, Map<String, dynamic> tr) {
    for (final k in const ['title', 'subtitle', 'astronomy', 'astrology', 'preparationNotes']) {
      if (tr[k] is String && (tr[k] as String).trim().isNotEmpty) {
        dst[k] = tr[k];
      }
    }
    if (tr['keywords'] is List && (tr['keywords'] as List).isNotEmpty) {
      dst['keywords'] = (tr['keywords'] as List).map((e) => e.toString()).toList();
    }
  }
}
