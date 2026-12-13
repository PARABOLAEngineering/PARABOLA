/// Release identity, stamped at build time by scripts/lib/build_common.sh
/// (`--dart-define`s). A plain `flutter run` has no stamp and says so.
const String kAppVersion =
    String.fromEnvironment('PARABOLA_VERSION', defaultValue: '1.0.0');
const String kAppBuildNumber = String.fromEnvironment('PARABOLA_BUILD_NUMBER');
const String kAppGitSha = String.fromEnvironment('PARABOLA_GIT_SHA');

/// e.g. `1.0.0 (build 120 · b95adcfb)`, or `1.0.0 (dev build)`.
String get appVersionLabel => kAppBuildNumber.isEmpty
    ? '$kAppVersion (dev build)'
    : '$kAppVersion (build $kAppBuildNumber${kAppGitSha.isEmpty ? '' : ' · $kAppGitSha'})';
