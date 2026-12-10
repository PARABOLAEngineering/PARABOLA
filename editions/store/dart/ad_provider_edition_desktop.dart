import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_ads_sdk/flutter_ads_sdk.dart';

import '../services/platform_service.dart';
import '../theme.dart';
import 'ad_banner.dart';
import 'ad_provider.dart';
import 'ad_slot.dart';

/// Store-edition provider for the Windows and macOS builds
/// (`apply_store_edition.sh --desktop`), backed by Flutter Ads (Voyant Networks).
///
/// Fail-safe rules, matching the mobile provider:
/// * Any `PARABOLA_FLUTTERADS_*` define empty → house card, SDK never started.
/// * The user's "Show sponsor placements" switch is checked by `AdBridge`
///   before this provider is reached, so when it is off nothing here runs and
///   no request leaves the machine.
/// * Init/fetch errors or no inventory → house card. An ad never blocks a chart.
/// * Debug builds show the SDK's offline demo ads (no network).
final AdProvider adProvider = _DesktopAdProvider();

const _accountId = String.fromEnvironment('PARABOLA_FLUTTERADS_ACCOUNT_ID');
const _appId = String.fromEnvironment('PARABOLA_FLUTTERADS_APP_ID');
const _apiKey = String.fromEnvironment('PARABOLA_FLUTTERADS_API_KEY');
const _sdkSecret = String.fromEnvironment('PARABOLA_FLUTTERADS_SDK_SECRET');

final AdRender _house = AdRender.house(
  title: 'Support PARABOLA',
  body:
      'Store builds keep the ephemeris open and unencumbered. '
      'Chip in for the next release or star the source.',
  actionLabel: 'Open the support page',
  actionUrl: 'https://ko-fi.com/departmentoftheunseen',
);

class _DesktopAdProvider extends AdProvider {
  Future<bool>? _init;

  bool get _configured =>
      (Platform.isWindows || Platform.isMacOS) &&
      _accountId.isNotEmpty &&
      _appId.isNotEmpty &&
      _apiKey.isNotEmpty &&
      _sdkSecret.isNotEmpty;

  Future<bool> _ensureInit() => _init ??= () async {
        try {
          await FlutterAds.instance.ensureInitialized(
            accountId: _accountId,
            appId: _appId,
            apiKey: _apiKey,
            sdkSecret: _sdkSecret,
          );
          FlutterAds.instance.audioMuted = true;
          if (kDebugMode) FlutterAdsDummyDataHelper.fillDemoAds();
          return true;
        } catch (_) {
          return false;
        }
      }();

  @override
  Future<AdRender> load(AdSlot slot) async {
    if (!_configured) return _house;
    return await _ensureInit() ? AdRender.banner : _house;
  }

  @override
  double? get bannerHeight => null;

  @override
  Widget? buildBanner(BuildContext context, AdSlot slot) => const _SponsorTile();
}

/// Fetches a mini-native ad on first draw (the SDK needs a context for the
/// device class), then shows it, or the house card when there is no fill.
class _SponsorTile extends StatefulWidget {
  const _SponsorTile();

  @override
  State<_SponsorTile> createState() => _SponsorTileState();
}

class _SponsorTileState extends State<_SponsorTile> {
  bool _fetched = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_fetched) return;
    _fetched = true;
    FlutterAds.instance
        .ensureAdsAvailable(adType: AdType.miniNative, context: context)
        .catchError((_) {})
        .whenComplete(() {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final ad = FlutterAds.instance.maybeGetMiniNativeAdWidget(
      testMode: kDebugMode,
      styling: MiniNativeAdStylingModel(
        elevation: 0,
        logoSize: 30,
        actionButtonColor: AppTheme.secondary,
        actionButtonIconColor: AppTheme.surface,
        logoBackgroundColor: AppTheme.surface,
        loadingColor: AppTheme.secondary,
        tileStyle: AdListTileStyle(
          tileHeight: 56,
          tileColor: AppTheme.surface,
          tileTitleAlignment: MainAxisAlignment.center,
          tileElementsAlignment: CrossAxisAlignment.center,
          titleTextStyle: AppText.caption(context).copyWith(color: AppTheme.text),
          subtitleTextStyle: AppText.micro(context).copyWith(color: AppTheme.textMuted),
        ),
      ),
    );
    if (ad == null) {
      return HouseAdCard(
        render: _house,
        onOpen: () => ParabolaPlatformService.instance.openExternalUrl(_house.actionUrl),
      );
    }
    // The SDK draws no semantics of its own; say what this is before its text.
    return Semantics(container: true, label: 'Sponsored', child: ad);
  }
}
