import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'ad_provider.dart';
import 'ad_slot.dart';

/// Store-edition provider.
///
/// Mobile (Android, iOS, ChromeOS via Android) uses Google AdMob. Desktop
/// (Windows, macOS, Linux) has no supported Flutter ad SDK, so it serves an
/// in-house supporter card. macOS and Windows Store hosts may replace
/// `_house` with their platform placement; see `editions/store/README.md`.
///
/// Fail-safe rules:
/// * Empty `PARABOLA_ADMOB_*_UNIT` → house card, and the SDK is never
///   initialized. A store build with no configured inventory is still safe.
/// * Any load error/timeout → house card. A failed ad never blocks the UI.
final AdProvider adProvider = _StoreAdProvider();

const String _androidUnit = String.fromEnvironment(
  'PARABOLA_ADMOB_ANDROID_UNIT',
  defaultValue: '',
);
const String _iosUnit = String.fromEnvironment(
  'PARABOLA_ADMOB_IOS_UNIT',
  defaultValue: '',
);

class _StoreAdProvider extends AdProvider {
  final Map<String, BannerAd> _banners = {};
  Future<void>? _mobileAdsInit;

  static const AdRender _house = AdRender.house(
    title: 'Support PARABOLA',
    body:
        'Store builds keep the ephemeris open and unencumbered. '
        'Chip in for the next release or star the source.',
    actionLabel: 'Open the support page',
    actionUrl: 'https://ko-fi.com/deptoftheunseen',
  );

  @override
  Future<AdRender> load(AdSlot slot) async {
    if (!(Platform.isAndroid || Platform.isIOS)) return _house;

    final unit = Platform.isAndroid ? _androidUnit : _iosUnit;
    if (unit.isEmpty) return _house;

    if (_banners.containsKey(slot.id)) return AdRender.banner;

    try {
      await _ensureMobileAds();
      final loaded = Completer<bool>();
      final banner = BannerAd(
        adUnitId: unit,
        size: AdSize.banner,
        request: const AdRequest(),
        listener: BannerAdListener(
          onAdLoaded: (_) {
            if (!loaded.isCompleted) loaded.complete(true);
          },
          onAdFailedToLoad: (_, __) {
            if (!loaded.isCompleted) loaded.complete(false);
          },
        ),
      );
      _banners[slot.id] = banner;
      banner.load();
      final ok = await loaded.future.timeout(
        const Duration(seconds: 4),
        onTimeout: () => false,
      );
      if (!ok) {
        _banners.remove(slot.id);
        return _house;
      }
      return AdRender.banner;
    } catch (_) {
      _banners.remove(slot.id);
      return _house;
    }
  }

  Future<void> _ensureMobileAds() {
    return _mobileAdsInit ??= MobileAds.instance
        .initialize()
        .then((_) {})
        .catchError((_) {});
  }

  @override
  Widget? buildBanner(BuildContext context, AdSlot slot) {
    final banner = _banners[slot.id];
    if (banner == null) return null;
    return AdWidget(ad: banner);
  }

  @override
  Future<void> reportClick(AdSlot slot) async {}
}
