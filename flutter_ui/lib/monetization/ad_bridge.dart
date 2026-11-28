import 'dart:async';

import 'package:flutter/foundation.dart';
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
          .timeout(const Duration(seconds: 3));
      _cache[slot.id] = render;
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

  @visibleForTesting
  static void clearCache() => _cache.clear();
}

/// One place that answers "may this build show an ad at all?".
class AdEditionPolicy {
  const AdEditionPolicy._();

  /// Compile-time memory of the edition, so a mixin or test can read it.
  static bool get adsAllowed => AppEdition.isStore;

  /// Minimum time between two interstitial-style placements.
  static const Duration placementCooldown = Duration(minutes: 10);
}
