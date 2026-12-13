import 'package:flutter/widgets.dart';

import 'ad_slot.dart';

/// The only seam between the UI and an advertising provider.
///
/// The default implementation lives in `ad_provider_edition.dart` and returns
/// nothing on every platform. The store edition assembly replaces that file
/// wholesale, so the FOSS tree never links an SDK.
abstract class AdProvider {
  const AdProvider();

  /// Resolves the placement. Must never throw; returning [AdRender.none] is
  /// always a valid answer.
  Future<AdRender> load(AdSlot slot);

  /// Builds the publisher banner for [slot]. Only called when [load] returned
  /// [AdRender.banner]. Return `null` if the provider cannot host a view.
  Widget? buildBanner(BuildContext context, AdSlot slot);

  /// Fixed height for [buildBanner] (platform views need one); `null` lets a
  /// pure-Flutter banner size itself.
  double? get bannerHeight => 64;

  /// Best-effort click reporting for providers that bill on interaction.
  Future<void> reportClick(AdSlot slot) async {}
}
