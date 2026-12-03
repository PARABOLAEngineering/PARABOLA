import 'dart:async';

import '../theme.dart';
import 'package:flutter/widgets.dart';

import 'ad_provider.dart';
import 'ad_provider_edition.dart';
import 'ad_slot.dart';
import 'edition.dart';

/// The single place the UI asks for a placement.
///
/// * The FOSS edition never reaches a provider: [load] short-circuits before
///   touching any platform code.
/// * Any provider error, timeout or missing unit degrades to [AdRender.none].
///   An ad must never break a chart.
class AdBridge {
  const AdBridge._();

  static final Map<String, AdRender> _cache = {};

  /// Test seam: overrides the provider answer without a platform view.
  @visibleForTesting
  static AdRender? debugRenderOverride;

  /// Resolves the placement for [slot]. Never throws.
  static Future<AdRender> load(AdSlot slot) async {
    if (!AdEditionPolicy.adsAllowed) return AdRender.none;

    final override = debugRenderOverride;
    if (override != null) return override;

    final cached = _cache[slot.id];
    if (cached != null) return cached;

    try {
      final render = await adProvider
          .load(slot)
          .timeout(const Duration(seconds: 20));
      // Never cache a `none`: the consent flow or a slow network may resolve
      // after the first attempt, and a later mount should be able to retry.
      if (!render.isEmpty) _cache[slot.id] = render;
      return render;
    } on TimeoutException {
      return AdRender.none;
    } catch (_) {
      return AdRender.none;
    }
  }

  /// Builds the publisher banner, or `null` when the provider cannot.
  static Widget? buildBanner(BuildContext context, AdSlot slot) {
    if (!AdEditionPolicy.adsAllowed) return null;
    return adProvider.buildBanner(context, slot);
  }

  /// Reports a click so the native side can bill/record it.
  static Future<void> reportClick(AdSlot slot) async {
    if (!AdEditionPolicy.adsAllowed) return;
    try {
      await adProvider.reportClick(slot);
    } catch (_) {
      // A click report is best effort.
    }
  }

  // ---------------------------------------------------------------------
  // Voluntary sponsor message
  // ---------------------------------------------------------------------

  static bool _sponsorInFlight = false;
  static DateTime? _lastSponsorAt;

  /// Test seam: pretends the provider can (or cannot) present a sponsor
  /// message, and returns [result] instead of touching a platform view.
  @visibleForTesting
  static SponsorMessageResult? debugSponsorOverride;

  /// Whether this build and platform can offer the volunteer sponsor message.
  ///
  /// False in every FOSS build, on desktop, and whenever no interstitial unit
  /// is configured — in which case no button should be drawn at all.
  static bool get supportsSponsorMessage =>
      debugSponsorOverride != null ||
      (AdEditionPolicy.adsAllowed && adProvider.supportsSponsorMessage);

  /// True while an earlier volunteer message is still settling.
  static bool get sponsorMessageCooldownActive {
    final last = _lastSponsorAt;
    if (last == null) return false;
    return DateTime.now().difference(last) <
        AdEditionPolicy.sponsorMessageCooldown;
  }

  /// Shows a single, user-initiated sponsor message. Never throws.
  ///
  /// The caller must explain the trade first: a full-screen sponsor message,
  /// no unlock, nothing gated, and dismissal at any time.
  static Future<SponsorMessageResult> showSponsorMessage(
    BuildContext context,
  ) async {
    final forced = debugSponsorOverride;
    if (forced != null) return forced;

    if (!supportsSponsorMessage) return SponsorMessageResult.unavailable;
    if (_sponsorInFlight || sponsorMessageCooldownActive) {
      return SponsorMessageResult.unavailable;
    }

    _sponsorInFlight = true;
    try {
      final result = await adProvider
          .showSponsorMessage(context)
          .timeout(const Duration(minutes: 4));
      if (result.status == SponsorStatus.completed) {
        _lastSponsorAt = DateTime.now();
      }
      return result;
    } catch (_) {
      return SponsorMessageResult.failed;
    } finally {
      _sponsorInFlight = false;
    }
  }

  @visibleForTesting
  static void clearCache() => _cache.clear();

  @visibleForTesting
  static void resetSponsorMessageState() {
    _sponsorInFlight = false;
    _lastSponsorAt = null;
    debugSponsorOverride = null;
  }
}

/// One place that answers "may this build show an ad at all?".
class AdEditionPolicy {
  const AdEditionPolicy._();

  /// Store edition only, and never in India: PARABOLA is offered there
  /// ad-free as accessible public-interest software.
  static bool get adsAllowed => AppEdition.isStore && !inIndia;

  /// Test hook for [inIndia].
  static bool? debugInIndia;

  /// Device region IN, the clock on IST, or an Indian app language. Generous
  /// on purpose: a false positive only means fewer ads.
  static bool get inIndia {
    if (debugInIndia case final v?) return v;
    final locales = WidgetsBinding.instance.platformDispatcher.locales;
    if (locales.any((l) => l.countryCode?.toUpperCase() == 'IN')) return true;
    if (DateTime.now().timeZoneOffset == const Duration(hours: 5, minutes: 30)) return true;
    try {
      return kIndianLanguages.contains(AppThemeController.instance.activeLanguageCode);
    } catch (_) {
      return false;
    }
  }

  static const kIndianLanguages = {'hi', 'mr', 'bn', 'ta'};

  /// Minimum time between two interstitial-style placements.
  static const Duration placementCooldown = Duration(minutes: 10);

  /// Median time between voluntary sponsor messages, matching the ad network's
  /// own interstitial frequency guidance.
  static const Duration sponsorMessageCooldown = Duration(minutes: 3);
}
