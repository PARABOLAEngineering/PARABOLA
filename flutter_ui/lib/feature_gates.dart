import 'package:flutter/foundation.dart';

/// True in the second copy of the app: the one on the TV, at desktop size, that
/// follows the phone. Set once, before `runApp`, in `externalDisplayMain`.
bool isCastStage = false;

/// Centralized release feature gates for PARABOLA UI.
///
/// Unready surfaces (AR Sky Camera, Messaging Stickers, Direct Cloud
/// OAuth) remain inaccessible in release builds until enabled in a future update.
class ParabolaFeatureGates {
  ParabolaFeatureGates._();

  static const bool _kReleaseCastingEnabled = true;
  static const bool _kReleaseKnowledgeLibraryEnabled = true;
  static const bool _kReleaseArSkyCameraEnabled = false;
  static const bool _kReleaseMessagingStickersEnabled = false;
  static const bool _kReleaseDirectCloudOAuthEnabled = false;
  static const bool _kReleaseMediaProductionEnabled = false;

  static const String _envGDriveClientId =
      String.fromEnvironment('PARABOLA_GDRIVE_CLIENT_ID');

  @visibleForTesting
  static bool? debugOverrideCastingEnabled;

  @visibleForTesting
  static bool? debugOverrideKnowledgeLibraryEnabled;

  @visibleForTesting
  static bool? debugOverrideArSkyCameraEnabled;

  @visibleForTesting
  static bool? debugOverrideMessagingStickersEnabled;

  @visibleForTesting
  static bool? debugOverrideDirectCloudOAuthEnabled;

  @visibleForTesting
  static bool? debugOverrideMediaProductionEnabled;

  /// Off on the TV itself, which must not offer to cast or report back.
  static bool get castingEnabled =>
      !isCastStage && (debugOverrideCastingEnabled ?? _kReleaseCastingEnabled);

  static bool get knowledgeLibraryEnabled =>
      debugOverrideKnowledgeLibraryEnabled ?? _kReleaseKnowledgeLibraryEnabled;

  static bool get arSkyCameraEnabled =>
      debugOverrideArSkyCameraEnabled ?? _kReleaseArSkyCameraEnabled;

  static bool get messagingStickersEnabled =>
      debugOverrideMessagingStickersEnabled ?? _kReleaseMessagingStickersEnabled;

  static bool get directCloudOAuthEnabled =>
      debugOverrideDirectCloudOAuthEnabled ??
      (_envGDriveClientId.trim().isNotEmpty || _kReleaseDirectCloudOAuthEnabled);

  /// The headless media/video production suite. Gated off in release builds,
  /// but let loose on debug builds so the pipeline can be exercised and
  /// hardened in development before a public launch.
  static bool get mediaProductionEnabled =>
      debugOverrideMediaProductionEnabled ??
      (kDebugMode || _kReleaseMediaProductionEnabled);

  @visibleForTesting
  static void resetForTest() {
    debugOverrideCastingEnabled = null;
    debugOverrideKnowledgeLibraryEnabled = null;
    debugOverrideArSkyCameraEnabled = null;
    debugOverrideMessagingStickersEnabled = null;
    debugOverrideDirectCloudOAuthEnabled = null;
    debugOverrideMediaProductionEnabled = null;
  }
}
