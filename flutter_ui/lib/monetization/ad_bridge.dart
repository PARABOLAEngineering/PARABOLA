import 'dart:async';

import '../theme.dart';
import 'package:flutter/widgets.dart';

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

  static double? get bannerHeight => adProvider.bannerHeight;

  /// Reports a click so the native side can bill/record it.
  static Future<void> reportClick(AdSlot slot) async {
    if (!AdEditionPolicy.adsAllowed) return;
    try {
      await adProvider.reportClick(slot);
    } catch (_) {
      // A click report is best effort.
    }
  }

  @visibleForTesting
  static void clearCache() => _cache.clear();

}

/// One place that answers "may this build show an ad at all?".
class AdEditionPolicy {
  const AdEditionPolicy._();

  /// Store edition only, and never in India: PARABOLA is offered there
  /// ad-free as accessible public-interest software.
  static bool get adsAllowed => AppEdition.isStore && userAllowsSponsorPlacements && !inIndia;

  /// The user's opt-in (first-run question, or "Show sponsor placements" in the
  /// Support sheet). Off until the user says yes, and fails closed: if
  /// preferences can't be read, no placement, no SDK, no request.
  static bool get userAllowsSponsorPlacements {
    try {
      return AppThemeController.instance.workspacePreferences.sponsorOptIn;
    } catch (_) {
      return false;
    }
  }

  /// Whether the first-run opt-in question still needs asking in this build.
  static bool get shouldAskSponsorOptIn {
    if (!AppEdition.isStore || inIndia) return false;
    try {
      return !AppThemeController.instance.workspacePreferences.sponsorPromptAnswered;
    } catch (_) {
      return false;
    }
  }

  static void setUserAllowsSponsorPlacements(bool allowed) {
    final c = AppThemeController.instance;
    c.updateWorkspacePreferences(
        c.workspacePreferences.copyWith(sponsorOptIn: allowed, sponsorPromptAnswered: true));
    if (!allowed) AdBridge.clearCache();
  }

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

}
