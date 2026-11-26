import 'package:flutter/foundation.dart';

/// Centralized release feature gates for PARABOLA UI.
///
/// Unready surfaces (Casting, AR Sky Camera, Messaging Stickers, Direct Cloud
/// OAuth) remain inaccessible in release builds until enabled in a future update.
class ParabolaFeatureGates {
  ParabolaFeatureGates._();

  static const bool _kReleaseCastingEnabled = false;
  static const bool _kReleaseKnowledgeLibraryEnabled = true;
  static const bool _kReleaseArSkyCameraEnabled = false;
  static const bool _kReleaseMessagingStickersEnabled = false;
  static const bool _kReleaseDirectCloudOAuthEnabled = false;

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

  static bool get castingEnabled =>
      debugOverrideCastingEnabled ?? _kReleaseCastingEnabled;

  static bool get knowledgeLibraryEnabled =>
      debugOverrideKnowledgeLibraryEnabled ?? _kReleaseKnowledgeLibraryEnabled;

  static bool get arSkyCameraEnabled =>
      debugOverrideArSkyCameraEnabled ?? _kReleaseArSkyCameraEnabled;

  static bool get messagingStickersEnabled =>
      debugOverrideMessagingStickersEnabled ?? _kReleaseMessagingStickersEnabled;

  static bool get directCloudOAuthEnabled =>
      debugOverrideDirectCloudOAuthEnabled ??
      (_envGDriveClientId.trim().isNotEmpty || _kReleaseDirectCloudOAuthEnabled);

  @visibleForTesting
  static void resetForTest() {
    debugOverrideCastingEnabled = null;
    debugOverrideKnowledgeLibraryEnabled = null;
    debugOverrideArSkyCameraEnabled = null;
    debugOverrideMessagingStickersEnabled = null;
    debugOverrideDirectCloudOAuthEnabled = null;
  }
}
