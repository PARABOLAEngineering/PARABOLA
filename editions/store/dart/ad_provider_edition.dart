import 'dart:async';
import 'dart:io';

import 'package:app_tracking_transparency/app_tracking_transparency.dart';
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
/// * Empty `PARABOLA_ADMOB_*_UNIT` → house card, and the
///   SDK is never initialized. A store build with no inventory is safe.
/// * Any load error/timeout → house card. A
///   failed ad never blocks the UI.
/// * No consent (UMP) → house card. We never present inventory to a
///   user who has not answered the consent form.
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
  Future<bool>? _consentFuture;

  static final AdRender _house = AdRender.house(
    title: 'Support PARABOLA',
    body:
        'Store builds keep the ephemeris open and unencumbered. '
        'Chip in for the next release or star the source.',
    actionLabel: 'Open the support page',
    actionUrl: 'https://ko-fi.com/departmentoftheunseen',
  );

  bool get _isAndroid => Platform.isAndroid;
  bool get _isMobile => Platform.isAndroid || Platform.isIOS;

  @override
  Future<AdRender> load(AdSlot slot) async {
    if (!_isMobile) return _house;

    final unit = _isAndroid ? _androidUnit : _iosUnit;
    if (unit.isEmpty) return _house;

    if (_banners.containsKey(slot.id)) return AdRender.banner;

    try {
      await _ensureMobileAds();
      // Banners must not be requested before the consent state is known.
      if (!await _ensureConsent()) return _house;
      final loaded = Completer<bool>();
      final banner = BannerAd(
        adUnitId: unit,
        size: AdSize.banner,
        request: const AdRequest(),
        listener: BannerAdListener(
          onAdLoaded: (_) {
            if (!loaded.isCompleted) loaded.complete(true);
          },
          onAdFailedToLoad: (_, _) {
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

  /// Runs Google's UMP flow once per process.
  ///
  /// `loadAndShowConsentFormIfRequired` is a no-op for users outside a
  /// consent-required region and for users who already answered, so this is
  /// safe to call on the first placement only.
  ///
  /// Any failure settles to `false`: an ad may never be presented to someone
  /// whose consent state we could not establish.
  Future<bool> _ensureConsent() => _consentFuture ??= _runConsentFlow();

  Future<bool> _runConsentFlow() async {
    // iOS: the store build declares tracking, so Apple requires the App
    // Tracking Transparency prompt before any ad request. It only runs after
    // the user turned sponsor placements on; "Ask App Not to Track" still
    // gets non-personalised ads, which the SDK handles from the ATT status.
    if (Platform.isIOS) {
      try {
        if (await AppTrackingTransparency.trackingAuthorizationStatus ==
            TrackingStatus.notDetermined) {
          await AppTrackingTransparency.requestTrackingAuthorization();
        }
      } catch (_) {
        // No prompt possible: the SDK treats the status as not authorised.
      }
    }
    final settled = Completer<bool>();
    void finish(bool value) {
      if (!settled.isCompleted) settled.complete(value);
    }

    try {
      ConsentInformation.instance.requestConsentInfoUpdate(
        ConsentRequestParameters(tagForUnderAgeOfConsent: false),
        () async {
          try {
            await ConsentForm.loadAndShowConsentFormIfRequired((_) {});
            finish(await ConsentInformation.instance.canRequestAds());
          } catch (_) {
            finish(false);
          }
        },
        (_) => finish(false),
      );
    } catch (_) {
      finish(false);
    }

    return settled.future.timeout(
      const Duration(seconds: 30),
      onTimeout: () => false,
    );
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
