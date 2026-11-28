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

  /// Whether this provider can show an opt-in, user-initiated sponsor message.
  ///
  /// This is not a placement: nothing is injected into the layout, the user
  /// asks for it from the Support sheet, and it never gates any feature.
  bool get supportsSponsorMessage;

  /// Shows the volunteer sponsor message. Only called after the caller has
  /// explained what the user gets (a full-screen sponsor message, no unlock).
  ///
  /// Must not throw.
  Future<SponsorMessageResult> showSponsorMessage(BuildContext context);

  /// Best-effort click reporting for providers that bill on interaction.
  Future<void> reportClick(AdSlot slot) async {}
}

enum SponsorStatus {
  /// The message was presented and the user returned to the app.
  completed,

  /// No inventory, no SDK, no consent, or an unsupported platform.
  unavailable,

  /// Load or presentation failed. Nothing was charged, nothing was lost.
  failed,
}

class SponsorMessageResult {
  final SponsorStatus status;

  const SponsorMessageResult(this.status);

  static const completed = SponsorMessageResult(SponsorStatus.completed);
  static const unavailable = SponsorMessageResult(SponsorStatus.unavailable);
  static const failed = SponsorMessageResult(SponsorStatus.failed);

  bool get presented => status == SponsorStatus.completed;
}
