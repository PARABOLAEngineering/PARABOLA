import 'package:flutter/widgets.dart';

import 'ad_provider.dart';
import 'ad_slot.dart';

/// Default (FOSS) provider: there are no placements, and no SDK is reachable.
///
/// `scripts/apply_store_edition.sh` replaces this file with the publisher
/// implementation from `editions/store/dart/ad_provider_edition.dart`.
const AdProvider adProvider = _NoAdProvider();

class _NoAdProvider extends AdProvider {
  const _NoAdProvider();

  @override
  Future<AdRender> load(AdSlot slot) async => AdRender.none;

  @override
  Widget? buildBanner(BuildContext context, AdSlot slot) => null;

  @override
  bool get supportsSponsorMessage => false;

  @override
  Future<SponsorMessageResult> showSponsorMessage(BuildContext context) async =>
      SponsorMessageResult.unavailable;
}
