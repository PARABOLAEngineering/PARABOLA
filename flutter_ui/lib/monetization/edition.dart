/// Build-time edition switch.
///
/// The repository default is the pure-FOSS edition: no advertising SDK, no
/// tracking library, F-Droid-verifiable. Store editions are assembled by
/// `scripts/apply_store_edition.sh` (see `editions/store/README.md`), which
/// replaces `lib/monetization/ad_provider_edition.dart` and adds the publisher
/// SDK through `flutter_ui/pubspec_overrides.yaml`. No file in the default tree
/// imports an advertising SDK.
library;

class AppEdition {
  const AppEdition._();

  static const String _raw = String.fromEnvironment(
    'PARABOLA_EDITION',
    defaultValue: 'foss',
  );

  /// True only for the explicitly requested store build.
  static bool get isStore => _raw == 'store';

  /// Steam build: no ads and no donation links, because Valve asks apps not to
  /// link to other payment methods.
  static bool get isSteam => _raw == 'steam';

  /// True for every build that did not ask for another edition, including
  /// unset, misspelled and empty values. Fail closed.
  static bool get isFoss => !isStore && !isSteam;

  /// Stable identifier for the daemon/intent bus and for support bundles.
  static String get id => isStore ? 'store' : isSteam ? 'steam' : 'foss';

  /// Human-readable edition label for About / diagnostics surfaces.
  static String get label =>
      isStore ? 'PARABOLA (Store edition)' : isSteam ? 'PARABOLA (Steam edition)' : 'PARABOLA (FOSS edition)';
}
