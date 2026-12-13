/// Placement model shared by every edition.
///
/// This file must stay free of advertising SDK imports: it is compiled into the
/// FOSS (F-Droid) build as well.
library;

enum AdSlot {
  /// Bottom of the Dashboard case list.
  dashboardFooter('dashboard_footer'),

  /// Below the chart wheel, above the analysis panel.
  chartFooter('chart_footer');

  final String id;

  const AdSlot(this.id);
}

/// How a resolved placement should be presented.
enum AdRenderKind {
  /// Nothing at all. This is the FOSS default.
  none,

  /// House/self-hosted card (supporter, release notes, documentation). Never a
  /// third-party network and never tracking.
  house,

  /// A publisher banner hosted by the store edition's ad plugin.
  banner,
}

class AdRender {
  final AdRenderKind kind;

  /// House copy. Empty for [AdRenderKind.none] and [AdRenderKind.banner].
  final String title;
  final String body;
  final String actionLabel;
  final String actionUrl;

  const AdRender({
    required this.kind,
    this.title = '',
    this.body = '',
    this.actionLabel = '',
    this.actionUrl = '',
  });

  static const none = AdRender(kind: AdRenderKind.none);

  static const banner = AdRender(kind: AdRenderKind.banner);

  factory AdRender.house({
    required String title,
    required String body,
    String actionLabel = '',
    String actionUrl = '',
  }) => AdRender(
    kind: AdRenderKind.house,
    title: title,
    body: body,
    actionLabel: actionLabel,
    actionUrl: actionUrl,
  );

  bool get isEmpty => kind == AdRenderKind.none;
}
