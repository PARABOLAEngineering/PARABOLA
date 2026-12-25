import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'desktop_notifier.dart';

import '../ffi_bridge.dart';
import '../theme.dart';
import 'gamepad/pad_state.dart';

class PickedMediaFile {
  final String path;
  final String name;
  final int sizeBytes;
  final String mimeType;
  final bool isTemporary;

  const PickedMediaFile({
    required this.path,
    required this.name,
    required this.sizeBytes,
    required this.mimeType,
    this.isTemporary = false,
  });

  factory PickedMediaFile.fromChannelMap(Map<dynamic, dynamic> map) {
    final p = (map['path'] as String?) ?? '';
    final n = (map['name'] as String?) ?? p.split(Platform.pathSeparator).last;
    final sz = (map['sizeBytes'] as num?)?.toInt() ?? 0;
    final mime = (map['mimeType'] as String?) ?? inferMimeTypeFromPath(n);
    return PickedMediaFile(
      path: p,
      name: n,
      sizeBytes: sz,
      mimeType: mime,
      isTemporary: true,
    );
  }
}

class QrScanCaptureResult {
  final List<String> payloads;
  final String? fallbackImagePath;
  final String? error;

  const QrScanCaptureResult({
    this.payloads = const [],
    this.fallbackImagePath,
    this.error,
  });

  bool get hasData => payloads.isNotEmpty || fallbackImagePath != null;
}

class StartupWindowSpec {
  final bool isSecondaryWindow;
  final String? route;
  final String? title;
  final Map<String, dynamic>? args;
  final String? windowId;

  const StartupWindowSpec({
    this.isSecondaryWindow = false,
    this.route,
    this.title,
    this.args,
    this.windowId,
  });
}

class IncomingPlatformPayload {
  final String
  type; // 'share_payload' | 'media_file' | 'assistant_text' | 'import_files'
  final String? shareText;
  final PickedMediaFile? mediaFile;
  final List<PickedMediaFile> files;

  const IncomingPlatformPayload({
    required this.type,
    this.shareText,
    this.mediaFile,
    this.files = const [],
  });

  static IncomingPlatformPayload? fromDynamic(dynamic raw) {
    if (raw is! Map) return null;
    final t = raw['type'] as String?;
    if (t == 'share_payload' || t == 'assistant_text') {
      final s = raw['shareText'] as String?;
      if (s == null || s.trim().isEmpty) return null;
      return IncomingPlatformPayload(type: t!, shareText: s.trim());
    }
    if (t == 'media_file') {
      final f = raw['file'];
      if (f is! Map) return null;
      final media = PickedMediaFile.fromChannelMap(f);
      if (media.path.isEmpty) return null;
      return IncomingPlatformPayload(type: t!, mediaFile: media);
    }
    if (t == 'import_files') {
      final rawFiles = raw['files'];
      if (rawFiles is! List) return null;
      final files = rawFiles
          .whereType<Map>()
          .map(PickedMediaFile.fromChannelMap)
          .where((f) => f.path.isNotEmpty)
          .toList();
      if (files.isEmpty) return null;
      return IncomingPlatformPayload(type: t!, files: files);
    }
    return null;
  }
}

String inferMimeTypeFromPath(String path) {
  final lower = path.toLowerCase();
  if (lower.endsWith('.parabola-backup')) {
    return 'application/vnd.parabola.backup+json';
  }
  if (lower.endsWith('.parabola')) return 'application/vnd.parabola+json';
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
  if (lower.endsWith('.webp')) return 'image/webp';
  if (lower.endsWith('.gif')) return 'image/gif';
  if (lower.endsWith('.svg')) return 'image/svg+xml';
  if (lower.endsWith('.pdf')) return 'application/pdf';
  if (lower.endsWith('.epub')) return 'application/epub+zip';
  if (lower.endsWith('.html') || lower.endsWith('.htm')) return 'text/html';
  if (lower.endsWith('.xml') || lower.endsWith('.xsd'))
    return 'application/xml';
  if (lower.endsWith('.json')) return 'application/json';
  if (lower.endsWith('.csv')) return 'text/csv';
  if (lower.endsWith('.tsv')) return 'text/tab-separated-values';
  if (lower.endsWith('.chd') || lower.endsWith('.sfcht')) {
    return 'application/octet-stream';
  }
  if (lower.endsWith('.qck') ||
      lower.endsWith('.aaf') ||
      lower.endsWith('.as') ||
      lower.endsWith('.zbs') ||
      lower.endsWith('.txt') ||
      lower.endsWith('.md') ||
      lower.endsWith('.toml')) {
    return 'text/plain';
  }
  return '*/*';
}

class ExternalDisplayStatus {
  final bool connected;
  final String? routeName;
  final int width;
  final int height;
  final String transport;

  const ExternalDisplayStatus({
    this.connected = false,
    this.routeName,
    this.width = 0,
    this.height = 0,
    this.transport = 'none',
  });

  factory ExternalDisplayStatus.fromDynamic(dynamic raw) {
    if (raw is! Map) return const ExternalDisplayStatus();
    final rn = ((raw['routeName'] as String?) ?? (raw['deviceName'] as String?))
        ?.trim();
    return ExternalDisplayStatus(
      connected: raw['connected'] == true,
      routeName: (rn != null && rn.isNotEmpty) ? rn : null,
      width: (raw['width'] as num?)?.toInt() ?? 0,
      height: (raw['height'] as num?)?.toInt() ?? 0,
      transport: (raw['transport'] as String?) ?? 'none',
    );
  }

  Map<String, dynamic> toJson() => {
    'connected': connected,
    'routeName': routeName,
    'width': width,
    'height': height,
    'transport': transport,
  };
}

class DiscoveredCastDevice {
  final String id;
  final String name;
  final String model;
  final String host;
  final int port;
  final String protocol;

  const DiscoveredCastDevice({
    required this.id,
    required this.name,
    required this.model,
    required this.host,
    required this.port,
    required this.protocol,
  });

  factory DiscoveredCastDevice.fromDynamic(dynamic raw) {
    if (raw is! Map) {
      return const DiscoveredCastDevice(
        id: '',
        name: 'Cast Device',
        model: '',
        host: '',
        port: 0,
        protocol: 'chromecast',
      );
    }
    final name = ((raw['name'] as String?) ?? '').trim();
    final model = ((raw['model'] as String?) ?? '').trim();
    final host = ((raw['host'] as String?) ?? '').trim();
    final port = (raw['port'] as num?)?.toInt() ?? 0;
    final protocol = ((raw['protocol'] as String?) ?? 'chromecast').trim();
    final rawId = ((raw['id'] as String?) ?? '').trim();
    return DiscoveredCastDevice(
      id: rawId.isNotEmpty ? rawId : '$protocol:$host:$port:$name',
      name: name.isNotEmpty ? name : (host.isNotEmpty ? host : 'Cast Device'),
      model: model,
      host: host,
      port: port,
      protocol: protocol,
    );
  }

  bool get isChromecast => protocol.trim().toLowerCase() == 'chromecast';
  bool get isAirPlay => protocol.trim().toLowerCase() == 'airplay';

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'model': model,
    'host': host,
    'port': port,
    'protocol': protocol,
  };
}

class MessagingCapabilities {
  final String platform;
  final bool supportsRichStickers;
  final bool supportsStickerPacks;
  final bool googleMessagesAvailable;
  final bool iMessageExtensionAvailable;
  final String? stickerPackAuthority;
  final String? appGroupIdentifier;
  final String stagingDir;

  const MessagingCapabilities({
    required this.platform,
    this.supportsRichStickers = true,
    this.supportsStickerPacks = true,
    this.googleMessagesAvailable = false,
    this.iMessageExtensionAvailable = false,
    this.stickerPackAuthority,
    this.appGroupIdentifier,
    this.stagingDir = '',
  });

  factory MessagingCapabilities.fromDynamic(
    dynamic raw, {
    required String fallbackPlatform,
    required String fallbackStagingDir,
  }) {
    if (raw is! Map) {
      return MessagingCapabilities(
        platform: fallbackPlatform,
        stagingDir: fallbackStagingDir,
      );
    }
    return MessagingCapabilities(
      platform: ((raw['platform'] as String?) ?? fallbackPlatform).trim(),
      supportsRichStickers: raw['supportsRichStickers'] != false,
      supportsStickerPacks: raw['supportsStickerPacks'] != false,
      googleMessagesAvailable: raw['googleMessagesAvailable'] == true,
      iMessageExtensionAvailable: raw['iMessageExtensionAvailable'] == true,
      stickerPackAuthority: raw['stickerPackAuthority'] as String?,
      appGroupIdentifier: raw['appGroupIdentifier'] as String?,
      stagingDir: ((raw['stagingDir'] as String?) ?? fallbackStagingDir).trim(),
    );
  }
}

class PlatformSecurityCapabilities {
  final bool supported;
  final bool isDeviceSecure;
  final bool biometricAvailable;
  final String method;
  final String label;

  const PlatformSecurityCapabilities({
    this.supported = false,
    this.isDeviceSecure = false,
    this.biometricAvailable = false,
    this.method = 'none',
    this.label = 'Unavailable on this device',
  });

  factory PlatformSecurityCapabilities.fromDynamic(dynamic raw) {
    if (raw is! Map) return const PlatformSecurityCapabilities();
    return PlatformSecurityCapabilities(
      supported: raw['supported'] == true,
      isDeviceSecure: raw['isDeviceSecure'] == true,
      biometricAvailable: raw['biometricAvailable'] == true,
      method: ((raw['method'] as String?) ?? 'none').trim(),
      label: ((raw['label'] as String?) ?? 'Platform Screen Lock').trim(),
    );
  }
}

/// Hardware and OS facts that gate features which cannot work everywhere.
/// Defaults are permissive for mobile so an early build does not flash UI
/// away; a real Android/iOS shell replaces them with measured values.
class PlatformCapabilities {
  final String platform;
  final int? sdkInt;
  final bool hasCamera;
  final bool hasTouchscreen;
  final bool isTelevision;
  final bool isLowRamDevice;
  final bool isVisionPro;
  final List<String> supportedAbis;

  const PlatformCapabilities({
    this.platform = 'unknown',
    this.sdkInt,
    this.hasCamera = true,
    this.hasTouchscreen = true,
    this.isTelevision = false,
    this.isLowRamDevice = false,
    this.isVisionPro = false,
    this.supportedAbis = const <String>[],
  });

  factory PlatformCapabilities.fromDynamic(dynamic raw) {
    if (raw is! Map) return const PlatformCapabilities();
    return PlatformCapabilities(
      platform: ((raw['platform'] as String?) ?? 'unknown').trim(),
      sdkInt: raw['sdkInt'] is num ? (raw['sdkInt'] as num).toInt() : null,
      hasCamera: raw['hasCamera'] != false,
      hasTouchscreen: raw['hasTouchscreen'] != false,
      isTelevision: raw['isTelevision'] == true,
      isLowRamDevice: raw['isLowRamDevice'] == true,
      isVisionPro: raw['isVisionPro'] == true,
      supportedAbis:
          (raw['supportedAbis'] as List?)
              ?.map((e) => e.toString())
              .where((s) => s.isNotEmpty)
              .toList() ??
          const <String>[],
    );
  }
}

class ContactsCapabilities {
  final bool supported;
  final bool canImport;
  final bool canExport;
  final bool hasReadPermission;
  final bool hasWritePermission;
  final bool supportsVCardFallback;

  const ContactsCapabilities({
    this.supported = false,
    this.canImport = false,
    this.canExport = false,
    this.hasReadPermission = false,
    this.hasWritePermission = false,
    this.supportsVCardFallback = true,
  });

  factory ContactsCapabilities.fromDynamic(dynamic raw) {
    if (raw is! Map) return const ContactsCapabilities();
    return ContactsCapabilities(
      supported: raw['supported'] == true,
      canImport: raw['canImport'] == true,
      canExport: raw['canExport'] == true,
      hasReadPermission: raw['hasReadPermission'] == true,
      hasWritePermission: raw['hasWritePermission'] == true,
      supportsVCardFallback: raw['supportsVCardFallback'] != false,
    );
  }
}

class WidgetPlatformCapabilities {
  final bool supported;
  final bool canPinWidgets;
  final String platformKind;
  final bool supportsLockScreen;
  final String setupSummary;

  const WidgetPlatformCapabilities({
    this.supported = false,
    this.canPinWidgets = false,
    this.platformKind = 'unknown',
    this.supportsLockScreen = false,
    this.setupSummary = '',
  });

  factory WidgetPlatformCapabilities.fromDynamic(dynamic raw) {
    if (raw is! Map) return const WidgetPlatformCapabilities();
    return WidgetPlatformCapabilities(
      supported: raw['supported'] == true,
      canPinWidgets: raw['canPinWidgets'] == true,
      platformKind: (raw['platformKind'] ?? 'unknown').toString(),
      supportsLockScreen: raw['supportsLockScreen'] == true,
      setupSummary: (raw['setupSummary'] ?? '').toString(),
    );
  }
}

/// What happened to a document sent to print.
enum PrintOutcome {
  /// The system print dialog opened.
  dialog,

  /// The PDF opened in a viewer; printing continues there.
  viewer,

  /// Neither was possible.
  unavailable,
}

/// Platform integration service wrapping native Android/iOS/macOS/Windows
/// intents (Quick Share / AirDrop `.parabola` sharing, external TV/Cast
/// secondary display & remote control, SAF/OpenPanel file picker, QR scanner,
/// and deep links) with desktop fallbacks and injectable test hooks.
class ParabolaPlatformService {
  static final ParabolaPlatformService instance =
      ParabolaPlatformService._internal();

  static const MethodChannel _channel = MethodChannel(
    'science.deptoftheunseen.parabola/platform',
  );
  static const MethodChannel _externalStageChannel = MethodChannel(
    'science.deptoftheunseen.parabola/external_stage',
  );

  final StreamController<IncomingPlatformPayload> _incomingController =
      StreamController<IncomingPlatformPayload>.broadcast();
  final StreamController<ExternalDisplayStatus> _externalDisplayController =
      StreamController<ExternalDisplayStatus>.broadcast();
  final StreamController<Map<String, dynamic>> _externalStageStateController =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<Map<String, dynamic>> _stageInputController =
      StreamController<Map<String, dynamic>>.broadcast();

  /// The live TV stream ended by itself (the TV went away or was switched off).
  VoidCallback? onCastStreamStopped;

  bool _channelInitialized = false;
  bool _externalStageChannelInitialized = false;
  IncomingPlatformPayload? _queuedStartupPayload;
  StartupWindowSpec? _startupWindowSpec;

  StartupWindowSpec? get startupWindowSpec => _startupWindowSpec;

  // Test overrides
  Future<List<PickedMediaFile>> Function({
    bool allowMultiple,
    List<String>? mimeTypes,
  })?
  pickFilesOverride;
  Future<QrScanCaptureResult?> Function()? scanQrOverride;
  Future<bool> Function(String text, String subject)? shareTextOverride;
  Future<bool> Function(
    String path, {
    String? mimeType,
    String? title,
    String? text,
  })?
  shareFileOverride;
  Future<bool> Function(
    String path, {
    String? mimeType,
    String? title,
    String? text,
  })?
  shareNearbyOverride;
  Future<bool> Function(String path, {String? mimeType})? openFileOverride;
  Future<bool> Function()? hasConfiguredEpubReaderOverride;
  Future<IncomingPlatformPayload?> Function()? consumeInitialIncomingOverride;
  Future<bool> Function()? openCastPickerOverride;
  Future<List<DiscoveredCastDevice>> Function({int timeoutMs})?
  discoverCastDevicesOverride;
  Future<ExternalDisplayStatus> Function()? externalDisplayStatusOverride;
  Future<bool> Function(Map<String, dynamic> state)?
  pushExternalStageStateOverride;
  Future<bool> Function()? disconnectExternalDisplayOverride;
  void Function(Map<String, Object?> input)? stageInputOverride;
  Future<bool> Function(Map<String, Object?> args)? startCastStreamOverride;
  Future<bool> Function(String url)? openExternalUrlOverride;
  Future<bool> Function({
    required String title,
    required String body,
    String? deepLinkUri,
  })?
  dispatchNotificationOverride;
  Future<String?> Function({
    required String sourcePath,
    required String suggestedName,
  })?
  saveDocumentOverride;
  Future<String?> Function()? pickDirectoryOverride;
  Future<Map<String, dynamic>> Function()? icloudStatusOverride;
  Future<Map<String, dynamic>> Function({
    required String sourcePath,
    required String fileName,
  })?
  icloudSaveOverride;
  Future<List<Map<String, dynamic>>> Function()? icloudListOverride;
  Future<String?> Function(String identifier)? icloudDownloadOverride;
  Future<bool> Function(String identifier)? icloudDeleteOverride;
  Future<MessagingCapabilities> Function()? getMessagingCapabilitiesOverride;
  Future<bool> Function({
    required String filePath,
    required String title,
    required String altText,
    required String deepLinkUri,
    bool preferGoogleMessages,
  })?
  shareRichStickerOverride;
  Future<Map<String, dynamic>?> Function({
    required double jdUt,
    bool hasLocation,
    double lat,
    double lon,
    String hsys,
    String? title,
  })?
  stageNativeStickerPackOverride;

  ParabolaPlatformService._internal() {
    _ensureChannelHandler();
    // Clicked Linux notifications arrive like any other incoming deep link.
    DesktopNotifier.instance.onDeepLinkActivated = (link) => _incomingController
        .add(IncomingPlatformPayload(type: 'share_payload', shareText: link));
    DesktopNotifier.instance.resolveWindowsAumid = () async {
      try {
        return await _channel.invokeMethod<String>('getNotificationIdentity');
      } catch (_) {
        return null;
      }
    };
  }

  void _ensureChannelHandler() {
    if (_channelInitialized) return;
    _channelInitialized = true;
    try {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'onIncomingIntent') {
          final parsed = IncomingPlatformPayload.fromDynamic(call.arguments);
          if (parsed != null) {
            _incomingController.add(parsed);
          }
        } else if (call.method == 'onWatchCommands') {
          // A paired watch queued commands natively; the handler drains them.
          await onWatchCommands?.call();
        } else if (call.method == 'onGamepad' && call.arguments is List) {
          final v = [for (final n in call.arguments as List) (n as num).toDouble()];
          if (v.length == 7) {
            onGamepad?.call(PadState.raw(v[0].toInt(), v[1], v[2], v[3], v[4], v[5], v[6]));
          }
        } else if (call.method == 'onExternalDisplayChanged') {
          _externalDisplayController.add(
            ExternalDisplayStatus.fromDynamic(call.arguments),
          );
        } else if (call.method == 'onCastStreamStopped') {
          onCastStreamStopped?.call();
        }
      });
    } catch (_) {}
  }

  void _ensureExternalStageChannelHandler() {
    if (_externalStageChannelInitialized) return;
    _externalStageChannelInitialized = true;
    try {
      _externalStageChannel.setMethodCallHandler((call) async {
        if (call.method == 'onStageStateUpdated' ||
            call.method == 'onStageState') {
          final parsed = _decodeStagePayload(call.arguments);
          if (parsed != null) {
            _externalStageStateController.add(parsed);
          }
        } else if (call.method == 'onStageInput' && call.arguments is Map) {
          _stageInputController.add((call.arguments as Map).cast<String, dynamic>());
        }
      });
    } catch (_) {}
  }

  static Map<String, dynamic>? _decodeStagePayload(dynamic raw) {
    if (raw is Map) {
      return raw.cast<String, dynamic>();
    }
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          return decoded.cast<String, dynamic>();
        }
      } catch (_) {}
    }
    return null;
  }

  @visibleForTesting
  bool? mobileNativeOverrideForTest;

  @visibleForTesting
  bool? supportsMultiWindowOverrideForTest;

  @visibleForTesting
  Future<bool> Function({
    String? route,
    String? title,
    Map<String, dynamic>? args,
    String? caseId,
    String? chartId,
    String? deepLink,
  })?
  openNewWindowOverride;

  @visibleForTesting
  String? nearbyShareLabelOverrideForTest;

  final Map<int, Timer> _desktopScheduledNotifications = <int, Timer>{};

  @visibleForTesting
  Future<Map<String, dynamic>?> Function({bool promptPermission})?
  detectCurrentLocationOverrideForTest;

  @visibleForTesting
  Future<PlatformSecurityCapabilities> Function()?
  platformSecurityCapabilitiesOverrideForTest;

  @visibleForTesting
  Future<PlatformCapabilities> Function()? platformCapabilitiesOverrideForTest;

  PlatformCapabilities? _platformCapabilities;

  @visibleForTesting
  Future<String?> Function({required String keyId, required String reason})?
  authenticatePlatformKeyOverrideForTest;

  bool get hasPlatformKeyTestOverride =>
      authenticatePlatformKeyOverrideForTest != null;

  @visibleForTesting
  Future<bool> Function({required String keyId})?
  deletePlatformKeyOverrideForTest;

  @visibleForTesting
  Future<bool> Function({
    required int notificationId,
    required String title,
    required String body,
    required DateTime triggerAtUtc,
    String? deepLinkUri,
  })?
  scheduleNotificationOverrideForTest;

  @visibleForTesting
  Future<bool> Function({required int notificationId})?
  cancelScheduledNotificationOverrideForTest;

  @visibleForTesting
  Future<bool> Function()? cancelAllScheduledNotificationsOverrideForTest;

  @visibleForTesting
  Future<bool> Function()? ensureNotificationPermissionOverrideForTest;

  @visibleForTesting
  Future<List<String>> Function()? consumeFiredScheduledAlertIdsOverrideForTest;

  @visibleForTesting
  Future<ContactsCapabilities> Function()? contactsCapabilitiesOverrideForTest;

  @visibleForTesting
  Future<Map<String, dynamic>?> Function()? pickSystemContactOverrideForTest;

  @visibleForTesting
  Future<bool> Function(Map<String, dynamic> contact)?
  exportSystemContactOverrideForTest;

  @visibleForTesting
  Future<WidgetPlatformCapabilities> Function()?
  widgetCapabilitiesOverrideForTest;

  @visibleForTesting
  Future<bool> Function(Map<String, dynamic> payload)?
  syncWidgetTimelineOverrideForTest;

  @visibleForTesting
  Future<bool> Function({required String sizeFamily, required String widgetId})?
  requestPinAndroidWidgetOverrideForTest;

  bool get hasDetectLocationOverride =>
      detectCurrentLocationOverrideForTest != null;

  @visibleForTesting
  void resetTestOverrides() {
    pickFilesOverride = null;
    scanQrOverride = null;
    shareTextOverride = null;
    shareFileOverride = null;
    shareFilesOverride = null;
    shareNearbyOverride = null;
    openFileOverride = null;
    hasConfiguredEpubReaderOverride = null;
    consumeInitialIncomingOverride = null;
    openCastPickerOverride = null;
    discoverCastDevicesOverride = null;
    externalDisplayStatusOverride = null;
    pushExternalStageStateOverride = null;
    disconnectExternalDisplayOverride = null;
    stageInputOverride = null;
    startCastStreamOverride = null;
    openExternalUrlOverride = null;
    dispatchNotificationOverride = null;
    saveDocumentOverride = null;
    printPdfOverride = null;
    pickDirectoryOverride = null;
    icloudStatusOverride = null;
    icloudSaveOverride = null;
    icloudListOverride = null;
    icloudDownloadOverride = null;
    icloudDeleteOverride = null;
    getMessagingCapabilitiesOverride = null;
    shareRichStickerOverride = null;
    stageNativeStickerPackOverride = null;
    mobileNativeOverrideForTest = null;
    supportsMultiWindowOverrideForTest = null;
    openNewWindowOverride = null;
    nearbyShareLabelOverrideForTest = null;
    detectCurrentLocationOverrideForTest = null;
    platformSecurityCapabilitiesOverrideForTest = null;
    platformCapabilitiesOverrideForTest = null;
    _platformCapabilities = null;
    authenticatePlatformKeyOverrideForTest = null;
    deletePlatformKeyOverrideForTest = null;
    scheduleNotificationOverrideForTest = null;
    cancelScheduledNotificationOverrideForTest = null;
    cancelAllScheduledNotificationsOverrideForTest = null;
    ensureNotificationPermissionOverrideForTest = null;
    consumeFiredScheduledAlertIdsOverrideForTest = null;
    contactsCapabilitiesOverrideForTest = null;
    pickSystemContactOverrideForTest = null;
    exportSystemContactOverrideForTest = null;
    widgetCapabilitiesOverrideForTest = null;
    syncWidgetTimelineOverrideForTest = null;
    requestPinAndroidWidgetOverrideForTest = null;
    for (final timer in _desktopScheduledNotifications.values) {
      timer.cancel();
    }
    _desktopScheduledNotifications.clear();
    _queuedStartupPayload = null;
    _startupWindowSpec = null;
  }

  static Map<String, dynamic>? _decodeWindowArgsB64(String raw) {
    final cleaned = raw.trim().replaceAll('-', '+').replaceAll('_', '/');
    if (cleaned.isEmpty) return null;
    final rem = cleaned.length % 4;
    final padded = rem == 0 ? cleaned : '$cleaned${'=' * (4 - rem)}';
    try {
      final decoded = jsonDecode(utf8.decode(base64Decode(padded)));
      if (decoded is Map) {
        return decoded.cast<String, dynamic>();
      }
    } catch (_) {}
    return null;
  }

  /// Parses desktop launcher CLI arguments (`--open-case <id>`, `--open-chart <id>`,
  /// `--deep-link <uri>`, `--new-window`, `--window-route`, `--window-title`,
  /// `--window-args`, or a positional `parabola://...` URI) into a queued startup
  /// payload and optional [StartupWindowSpec].
  void ingestStartupCliArgs(List<String> args) {
    String? openCaseId;
    String? openChartId;
    String? directDeepLink;
    bool isSecondaryWindow = false;
    String? windowRoute;
    String? windowTitle;
    Map<String, dynamic>? windowArgs;
    String? windowId;

    String? takeValue(int idx, String flag) {
      final cur = args[idx].trim();
      if (cur.startsWith('$flag=')) {
        final v = cur.substring(flag.length + 1).trim();
        return v.isEmpty ? null : v;
      }
      return null;
    }

    for (var i = 0; i < args.length; i++) {
      final arg = args[i].trim();
      if (arg.isEmpty) continue;
      if (arg == '--new-window') {
        isSecondaryWindow = true;
      } else if (takeValue(i, '--window-route') != null) {
        windowRoute = takeValue(i, '--window-route');
      } else if (arg == '--window-route' && i + 1 < args.length) {
        final v = args[++i].trim();
        if (v.isNotEmpty) windowRoute = v;
      } else if (takeValue(i, '--window-title') != null) {
        windowTitle = takeValue(i, '--window-title');
      } else if (arg == '--window-title' && i + 1 < args.length) {
        final v = args[++i].trim();
        if (v.isNotEmpty) windowTitle = v;
      } else if (takeValue(i, '--window-id') != null) {
        windowId = takeValue(i, '--window-id');
      } else if (arg == '--window-id' && i + 1 < args.length) {
        final v = args[++i].trim();
        if (v.isNotEmpty) windowId = v;
      } else if (takeValue(i, '--window-args') != null) {
        windowArgs = _decodeWindowArgsB64(takeValue(i, '--window-args')!);
      } else if (arg == '--window-args' && i + 1 < args.length) {
        windowArgs = _decodeWindowArgsB64(args[++i]);
      } else if (arg.startsWith('--open-case=')) {
        final v = arg.substring('--open-case='.length).trim();
        if (v.isNotEmpty) openCaseId = v;
      } else if (arg == '--open-case' && i + 1 < args.length) {
        final v = args[++i].trim();
        if (v.isNotEmpty) openCaseId = v;
      } else if (arg.startsWith('--open-chart=')) {
        final v = arg.substring('--open-chart='.length).trim();
        if (v.isNotEmpty) openChartId = v;
      } else if (arg == '--open-chart' && i + 1 < args.length) {
        final v = args[++i].trim();
        if (v.isNotEmpty) openChartId = v;
      } else if (arg.startsWith('--deep-link=')) {
        final v = arg.substring('--deep-link='.length).trim();
        if (v.startsWith('parabola://')) directDeepLink = v;
      } else if (arg == '--deep-link' && i + 1 < args.length) {
        final v = args[++i].trim();
        if (v.startsWith('parabola://')) directDeepLink = v;
      } else if (arg.startsWith('parabola://')) {
        directDeepLink = arg;
      }
    }

    if (isSecondaryWindow ||
        windowRoute != null ||
        windowTitle != null ||
        windowArgs != null ||
        windowId != null) {
      _startupWindowSpec = StartupWindowSpec(
        isSecondaryWindow: isSecondaryWindow,
        route: windowRoute,
        title: windowTitle,
        args: windowArgs,
        windowId: windowId,
      );
    }

    if (openCaseId != null && openCaseId.isNotEmpty) {
      final chartSuffix = (openChartId != null && openChartId.isNotEmpty)
          ? '?chart=${Uri.encodeQueryComponent(openChartId)}'
          : '';
      _queuedStartupPayload = IncomingPlatformPayload(
        type: 'share_payload',
        shareText:
            'parabola://v1/case/${Uri.encodeComponent(openCaseId)}$chartSuffix',
      );
    } else if (directDeepLink != null && directDeepLink.isNotEmpty) {
      _queuedStartupPayload = IncomingPlatformPayload(
        type: 'share_payload',
        shareText: directDeepLink,
      );
    }
  }

  @visibleForTesting
  void debugEmitExternalDisplay(ExternalDisplayStatus status) {
    _externalDisplayController.add(status);
  }

  bool get isAndroid => !kIsWeb && Platform.isAndroid;

  bool get isIOS => !kIsWeb && Platform.isIOS;

  bool get isApple => !kIsWeb && (Platform.isIOS || Platform.isMacOS);

  bool get isMobileNative =>
      mobileNativeOverrideForTest ?? (isAndroid || isIOS);

  bool get _supportsNativeChannel =>
      isMobileNative || (!kIsWeb && (Platform.isMacOS || Platform.isWindows));

  bool get supportsLiveCameraScanner =>
      scanQrOverride != null ||
      (isMobileNative && (_platformCapabilities?.hasCamera ?? true));

  /// TV / set-top boxes have no touchscreen and often no camera; feature entry
  /// points can hide themselves instead of opening an unusable surface.
  bool get isTelevision => _platformCapabilities?.isTelevision ?? false;
  bool get hasTouchscreen => _platformCapabilities?.hasTouchscreen ?? true;
  bool get isLowRamDevice => _platformCapabilities?.isLowRamDevice ?? false;
  bool get isVisionPro => _platformCapabilities?.isVisionPro ?? false;
  PlatformCapabilities? get platformCapabilities => _platformCapabilities;

  bool get supportsNativeFilePicker =>
      isMobileNative ||
      (!kIsWeb &&
          (Platform.isLinux || Platform.isMacOS || Platform.isWindows)) ||
      pickFilesOverride != null;

  bool get supportsMultiWindow =>
      supportsMultiWindowOverrideForTest ??
      (!kIsWeb && (Platform.isLinux || Platform.isMacOS || Platform.isWindows));

  Future<bool> openNewDesktopWindow({
    String? route,
    String? title,
    Map<String, dynamic>? args,
    String? caseId,
    String? chartId,
    String? deepLink,
  }) async {
    if (openNewWindowOverride != null) {
      return openNewWindowOverride!(
        route: route,
        title: title,
        args: args,
        caseId: caseId,
        chartId: chartId,
        deepLink: deepLink,
      );
    }
    if (!supportsMultiWindow) return false;
    if (Platform.environment.containsKey('FLUTTER_TEST')) return false;

    final cliArgs = <String>['--new-window'];
    if (route != null && route.trim().isNotEmpty) {
      cliArgs.addAll(['--window-route', route.trim()]);
    }
    if (title != null && title.trim().isNotEmpty) {
      cliArgs.addAll(['--window-title', title.trim()]);
    }
    final argsJsonStr = args != null ? jsonEncode(args) : null;
    if (argsJsonStr != null && argsJsonStr.isNotEmpty) {
      final encoded = base64UrlEncode(
        utf8.encode(argsJsonStr),
      ).replaceAll('=', '');
      cliArgs.addAll(['--window-args', encoded]);
    }
    if (caseId != null && caseId.trim().isNotEmpty) {
      cliArgs.addAll(['--open-case', caseId.trim()]);
    }
    if (chartId != null && chartId.trim().isNotEmpty) {
      cliArgs.addAll(['--open-chart', chartId.trim()]);
    }
    if (deepLink != null && deepLink.trim().isNotEmpty) {
      cliArgs.addAll(['--deep-link', deepLink.trim()]);
    }

    if (Platform.isMacOS) {
      try {
        final ok = await _channel.invokeMethod<bool>('openNewWindow', {
          'args': cliArgs,
        });
        if (ok == true) return true;
      } catch (_) {}
      try {
        final exe = File(Platform.resolvedExecutable);
        Directory? cur = exe.parent;
        Directory? appBundle;
        while (cur != null) {
          if (cur.path.endsWith('.app')) {
            appBundle = cur;
            break;
          }
          if (cur.parent.path == cur.path) break;
          cur = cur.parent;
        }
        if (appBundle != null) {
          await Process.start('open', [
            '-n',
            appBundle.path,
            '--args',
            ...cliArgs,
          ], mode: ProcessStartMode.detached);
          return true;
        }
      } catch (_) {}
    }

    try {
      await Process.start(
        Platform.resolvedExecutable,
        cliArgs,
        mode: ProcessStartMode.detached,
      );
      return true;
    } catch (_) {}

    if (ParabolaBridge.isAvailable) {
      try {
        final res = ParabolaBridge().openWorkspaceWindow(
          route: route,
          caseId: caseId,
          chartId: chartId,
          deepLink: deepLink,
          title: title,
          argsJson: argsJsonStr,
        );
        return res?['launched'] == true;
      } catch (_) {}
    }
    return false;
  }

  Future<Map<String, dynamic>?> detectCurrentLocation({
    bool promptPermission = true,
  }) async {
    if (detectCurrentLocationOverrideForTest != null) {
      return detectCurrentLocationOverrideForTest!(
        promptPermission: promptPermission,
      );
    }
    if (Platform.environment.containsKey('FLUTTER_TEST') || kIsWeb) {
      return null;
    }
    if (Platform.isIOS ||
        Platform.isMacOS ||
        Platform.isAndroid ||
        Platform.isWindows) {
      try {
        final raw = await _channel
            .invokeMethod<dynamic>('detectCurrentLocation', {
              'promptPermission': promptPermission,
            })
            .timeout(const Duration(seconds: 10));
        if (raw is Map) {
          return raw.cast<String, dynamic>();
        }
      } catch (_) {}
      return null;
    }
    if (Platform.isLinux) {
      return _detectLinuxLocation();
    }
    return null;
  }

  static String? _readLinuxIanaTimezone() {
    final envTz = Platform.environment['TZ']?.trim();
    if (envTz != null && envTz.isNotEmpty) {
      final clean = envTz.startsWith(':') ? envTz.substring(1).trim() : envTz;
      if (clean.contains('/')) return clean;
    }
    try {
      final link = Link('/etc/localtime');
      if (link.existsSync()) {
        final target = link.resolveSymbolicLinksSync();
        const marker = 'zoneinfo/';
        final idx = target.indexOf(marker);
        if (idx >= 0) {
          final tz = target.substring(idx + marker.length).trim();
          if (tz.isNotEmpty) return tz;
        }
      }
    } catch (_) {}
    try {
      final f = File('/etc/timezone');
      if (f.existsSync()) {
        final tz = f.readAsStringSync().trim();
        if (tz.isNotEmpty) return tz;
      }
    } catch (_) {}
    return null;
  }

  Future<Map<String, dynamic>?> _detectLinuxLocation() async {
    final tz = _readLinuxIanaTimezone();
    double? lat;
    double? lon;
    String source = 'timezone';

    try {
      final proc = await Process.run('where-am-i', [
        '-t',
        '2',
      ]).timeout(const Duration(seconds: 3));
      final out = '${proc.stdout}\n${proc.stderr}';
      final latMatch = RegExp(r'Latitude:\s*(-?\d+(?:\.\d+)?)').firstMatch(out);
      final lonMatch = RegExp(
        r'Longitude:\s*(-?\d+(?:\.\d+)?)',
      ).firstMatch(out);
      if (latMatch != null && lonMatch != null) {
        final parsedLat = double.tryParse(latMatch.group(1)!);
        final parsedLon = double.tryParse(lonMatch.group(1)!);
        if (parsedLat != null &&
            parsedLon != null &&
            parsedLat.abs() <= 90.0 &&
            parsedLon.abs() <= 180.0) {
          lat = parsedLat;
          lon = parsedLon;
          source = 'geoclue2';
        }
      }
    } catch (_) {}

    if (lat == null && lon == null && tz == null) {
      return null;
    }
    return {'lat': ?lat, 'lon': ?lon, 'timezone': ?tz, 'source': source};
  }

  String get nearbyShareLabel {
    if (nearbyShareLabelOverrideForTest != null) {
      return nearbyShareLabelOverrideForTest!;
    }
    if (!kIsWeb && (Platform.isIOS || Platform.isMacOS)) {
      return 'AirDrop';
    }
    if (!kIsWeb && (Platform.isAndroid || Platform.isWindows)) {
      return 'Quick Share';
    }
    return 'Share .parabola Bundle';
  }

  Stream<IncomingPlatformPayload> get incomingStream {
    _ensureChannelHandler();
    return _incomingController.stream;
  }

  Stream<ExternalDisplayStatus> get externalDisplayStream {
    _ensureChannelHandler();
    return _externalDisplayController.stream;
  }

  Stream<Map<String, dynamic>> get externalStageStream {
    _ensureExternalStageChannelHandler();
    return _externalStageStateController.stream;
  }

  Future<IncomingPlatformPayload?> consumeInitialIncoming() async {
    if (consumeInitialIncomingOverride != null) {
      return consumeInitialIncomingOverride!();
    }
    if (_queuedStartupPayload != null) {
      final pending = _queuedStartupPayload;
      _queuedStartupPayload = null;
      return pending;
    }
    if (!_supportsNativeChannel) return null;
    try {
      _ensureChannelHandler();
      final raw = await _channel.invokeMethod<dynamic>(
        'consumeInitialIncomingIntent',
      );
      return IncomingPlatformPayload.fromDynamic(raw);
    } catch (_) {
      return null;
    }
  }

  Future<List<PickedMediaFile>> pickChartFiles({bool allowMultiple = true}) =>
      pickMediaFiles(allowMultiple: allowMultiple, mimeTypes: null);

  Future<List<PickedMediaFile>> pickMediaFiles({
    bool allowMultiple = true,
    List<String>? mimeTypes,
  }) async {
    if (pickFilesOverride != null) {
      return pickFilesOverride!(
        allowMultiple: allowMultiple,
        mimeTypes: mimeTypes,
      );
    }
    if (_supportsNativeChannel) {
      try {
        final raw = await _channel.invokeMethod<List<dynamic>>('pickFiles', {
          'allowMultiple': allowMultiple,
          if (mimeTypes != null && mimeTypes.isNotEmpty) 'mimeTypes': mimeTypes,
        });
        if (raw != null) {
          return raw
              .whereType<Map>()
              .map(PickedMediaFile.fromChannelMap)
              .where((f) => f.path.isNotEmpty)
              .toList();
        }
        return const [];
      } on MissingPluginException {
        // Fall through to desktop OS fallback
      } catch (_) {
        return const [];
      }
    }
    if (Platform.isLinux) {
      return _pickLinuxZenity(
        allowMultiple: allowMultiple,
        mimeTypes: mimeTypes,
      );
    }
    if (Platform.isMacOS) {
      return _pickMacOsPanel(
        allowMultiple: allowMultiple,
        mimeTypes: mimeTypes,
      );
    }
    if (Platform.isWindows) {
      return _pickWindowsDialog(allowMultiple: allowMultiple, mimeTypes: mimeTypes);
    }
    return const [];
  }

  /// Windows: the stock WinForms OpenFileDialog via PowerShell (ships with
  /// Windows), so no picker plugin is needed.
  Future<List<PickedMediaFile>> _pickWindowsDialog({
    required bool allowMultiple,
    List<String>? mimeTypes,
  }) async {
    try {
      final res = await Process.run('powershell', [
        '-NoProfile',
        '-STA',
        '-Command',
        windowsPickerScript(allowMultiple: allowMultiple, mimeTypes: mimeTypes),
      ]);
      if (res.exitCode != 0) return const [];
      final files = <PickedMediaFile>[];
      for (final raw in (res.stdout as String).split('\n')) {
        final p = raw.trim();
        if (p.isEmpty) continue;
        final f = File(p);
        if (!f.existsSync()) continue;
        final name = p.split(RegExp(r'[\\/]')).last;
        files.add(PickedMediaFile(
          path: p,
          name: name,
          sizeBytes: f.lengthSync(),
          mimeType: inferMimeTypeFromPath(name),
          isTemporary: false,
        ));
      }
      return files;
    } catch (_) {
      return const [];
    }
  }

  Future<List<PickedMediaFile>> _pickMacOsPanel({
    required bool allowMultiple,
    List<String>? mimeTypes,
  }) async {
    try {
      final onlyImages = mimeTypes != null && mimeTypes.contains('image/*');
      final typeClause = onlyImages ? ' of type {"public.image"}' : '';
      final multiClause = allowMultiple
          ? ' with multiple selections allowed'
          : '';
      final script =
          '''
set chosen to choose file$typeClause with prompt "Select Case File"$multiClause
if class of chosen is list then
  set out to ""
  repeat with f in chosen
    set out to out & POSIX path of f & linefeed
  end repeat
  return out
else
  return POSIX path of chosen
end if
''';
      final res = await Process.run('osascript', ['-e', script]);
      if (res.exitCode != 0) return const [];
      final out = (res.stdout as String).trim();
      if (out.isEmpty) return const [];
      final files = <PickedMediaFile>[];
      for (final rawPath in out.split('\n')) {
        final p = rawPath.trim();
        if (p.isEmpty) continue;
        final f = File(p);
        if (!f.existsSync()) continue;
        final name = p.split(Platform.pathSeparator).last;
        files.add(
          PickedMediaFile(
            path: p,
            name: name,
            sizeBytes: f.lengthSync(),
            mimeType: inferMimeTypeFromPath(name),
            isTemporary: false,
          ),
        );
      }
      return files;
    } catch (_) {
      return const [];
    }
  }

  Future<List<PickedMediaFile>> _pickLinuxZenity({
    required bool allowMultiple,
    List<String>? mimeTypes,
  }) async {
    try {
      final which = await Process.run('which', ['zenity']);
      if (which.exitCode != 0) return const [];
      final args = <String>[
        '--file-selection',
        '--title=Select Case File',
        if (allowMultiple) '--multiple',
        if (allowMultiple) '--separator=\n',
        if (mimeTypes != null && mimeTypes.contains('image/*'))
          '--file-filter=Images | *.png *.jpg *.jpeg *.webp',
      ];
      final res = await Process.run('zenity', args);
      if (res.exitCode != 0) return const [];
      final out = (res.stdout as String).trim();
      if (out.isEmpty) return const [];
      final files = <PickedMediaFile>[];
      for (final rawPath in out.split('\n')) {
        final p = rawPath.trim();
        if (p.isEmpty) continue;
        final f = File(p);
        if (!f.existsSync()) continue;
        final name = p.split(Platform.pathSeparator).last;
        files.add(
          PickedMediaFile(
            path: p,
            name: name,
            sizeBytes: f.lengthSync(),
            mimeType: inferMimeTypeFromPath(name),
            isTemporary: false,
          ),
        );
      }
      return files;
    } catch (_) {
      return const [];
    }
  }

  Future<QrScanCaptureResult?> scanQrCode() async {
    if (scanQrOverride != null) {
      return scanQrOverride!();
    }
    if (!isMobileNative) return null;
    try {
      final raw = await _channel.invokeMethod<dynamic>('scanQrCode');
      if (raw == null) return null;
      if (raw is Map) {
        final list =
            (raw['payloads'] as List?)
                ?.map((e) => e.toString())
                .where((s) => s.isNotEmpty)
                .toList() ??
            const <String>[];
        final fallbackPath = raw['fallbackImagePath'] as String?;
        if (list.isEmpty &&
            fallbackPath != null &&
            fallbackPath.isNotEmpty &&
            ParabolaBridge.isAvailable) {
          final decoded = ParabolaBridge().decodeQrImageDetailed(fallbackPath);
          try {
            final f = File(fallbackPath);
            if (f.existsSync()) f.deleteSync();
          } catch (_) {}
          return QrScanCaptureResult(
            payloads: decoded.payloads,
            error: decoded.error,
          );
        }
        return QrScanCaptureResult(
          payloads: list,
          fallbackImagePath: fallbackPath,
        );
      }
      return null;
    } catch (e) {
      return QrScanCaptureResult(error: e.toString());
    }
  }

  Future<({List<String> payloads, String? error, String? filename})>
  pickAndDecodeQrImage() async {
    final picked = await pickMediaFiles(
      allowMultiple: false,
      mimeTypes: const ['image/*'],
    );
    if (picked.isEmpty) {
      return (payloads: const <String>[], error: null, filename: null);
    }
    final file = picked.first;
    try {
      if (!ParabolaBridge.isAvailable) {
        return (
          payloads: const <String>[],
          error: 'PARABOLA native library not loaded',
          filename: file.name,
        );
      }
      final res = ParabolaBridge().decodeQrImageDetailed(file.path);
      return (payloads: res.payloads, error: res.error, filename: file.name);
    } finally {
      await safeDeleteTempFile(file);
    }
  }

  Future<bool> shareText(
    String text, {
    String subject = 'PARABOLA Chart Share',
  }) async {
    if (shareTextOverride != null) {
      return shareTextOverride!(text, subject);
    }
    if (isMobileNative) {
      try {
        final ok = await _channel.invokeMethod<bool>('shareText', {
          'text': text,
          'subject': subject,
        });
        return ok ?? false;
      } catch (_) {
        return false;
      }
    }
    await Clipboard.setData(ClipboardData(text: text));
    return true;
  }

  Future<bool> shareFile(
    String path, {
    String? mimeType,
    String? title,
    String? text,
  }) async {
    if (shareFileOverride != null) {
      return shareFileOverride!(
        path,
        mimeType: mimeType,
        title: title,
        text: text,
      );
    }
    if (isMobileNative) {
      try {
        final ok = await _channel.invokeMethod<bool>('shareFile', {
          'path': path,
          'mimeType': mimeType ?? inferMimeTypeFromPath(path),
          'title': title ?? 'Share File',
          'text': ?text,
        });
        return ok ?? false;
      } catch (_) {
        return false;
      }
    }
    return openFile(path, mimeType: mimeType);
  }

  @visibleForTesting
  Future<bool> Function(
    List<String> paths, {
    String? mimeType,
    String? title,
    String? text,
  })?
  shareFilesOverride;

  /// Shares several files in one go (e.g. an image carousel). Phones get one
  /// share sheet with every file; desktop opens the folder holding them.
  Future<bool> shareFiles(
    List<String> paths, {
    String? mimeType,
    String? title,
    String? text,
  }) async {
    if (shareFilesOverride != null) {
      return shareFilesOverride!(
        paths,
        mimeType: mimeType,
        title: title,
        text: text,
      );
    }
    if (paths.isEmpty) return false;
    if (paths.length == 1) {
      return shareFile(
        paths.single,
        mimeType: mimeType,
        title: title,
        text: text,
      );
    }
    if (isMobileNative) {
      try {
        final ok = await _channel.invokeMethod<bool>('shareFile', {
          'path': paths.first,
          'paths': paths,
          'mimeType': mimeType ?? inferMimeTypeFromPath(paths.first),
          'title': title ?? 'Share',
          'text': ?text,
        });
        return ok ?? false;
      } catch (_) {
        return false;
      }
    }
    return openFile(File(paths.first).parent.path);
  }

  /// Sends a file (typically a `.parabola` case/chart bundle) via Quick Share
  /// (Android / Windows), AirDrop / Share Sheet (iOS / macOS), or desktop
  /// share sheet fallback.
  Future<bool> shareNearby(
    String path, {
    String? mimeType,
    String? title,
    String? text,
  }) async {
    if (shareNearbyOverride != null) {
      return shareNearbyOverride!(
        path,
        mimeType: mimeType,
        title: title,
        text: text,
      );
    }
    final resolvedMime = mimeType ?? inferMimeTypeFromPath(path);
    if (_supportsNativeChannel) {
      try {
        final ok = await _channel.invokeMethod<bool>('shareNearby', {
          'path': path,
          'mimeType': resolvedMime,
          'title': title ?? 'Share via $nearbyShareLabel',
          'text': ?text,
        });
        if (ok == true) return true;
      } on MissingPluginException {
        // Fall through to shareFile/openFile fallback
      } catch (_) {
        return false;
      }
    }
    return shareFile(path, mimeType: resolvedMime, title: title, text: text);
  }

  Future<bool> _invokeBool(
    String method, [
    Map<String, dynamic>? args,
    MethodChannel? channel,
  ]) async {
    try {
      final ok = await (channel ?? _channel).invokeMethod<bool>(method, args);
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, dynamic>?> _invokeMap(
    String method, [
    Map<String, dynamic>? args,
  ]) async {
    try {
      final raw = await _channel.invokeMethod<dynamic>(method, args);
      if (raw is Map) return raw.cast<String, dynamic>();
    } catch (_) {}
    return null;
  }

  Future<List<Map<String, dynamic>>> _invokeMapList(String method) async {
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>(method);
      if (raw != null) {
        return raw
            .whereType<Map>()
            .map((e) => e.cast<String, dynamic>())
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  Future<bool> _launchDesktopTarget(String target) async {
    final spec = Platform.isLinux
        ? ('xdg-open', [target])
        : Platform.isMacOS
        ? ('open', [target])
        : Platform.isWindows
        ? ('cmd', ['/c', 'start', '', target])
        : null;
    if (spec == null) return false;
    try {
      final res = await Process.run(spec.$1, spec.$2);
      return res.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  Future<bool> openCastPicker() async {
    if (openCastPickerOverride != null) {
      return openCastPickerOverride!();
    }
    if (!_supportsNativeChannel) return false;
    _ensureChannelHandler();
    return _invokeBool('openCastPicker');
  }

  Future<List<DiscoveredCastDevice>> discoverNativeCastDevices({
    int timeoutMs = 2200,
  }) async {
    if (discoverCastDevicesOverride != null) {
      return discoverCastDevicesOverride!(timeoutMs: timeoutMs);
    }
    if (!isAndroid && !isIOS) return const [];
    try {
      _ensureChannelHandler();
      final raw = await _channel.invokeMethod<dynamic>('discoverCastDevices', {
        'timeoutMs': timeoutMs,
      });
      if (raw is List) {
        return raw
            .whereType<Map>()
            .map(DiscoveredCastDevice.fromDynamic)
            .toList();
      }
      return const [];
    } catch (_) {
      return const [];
    }
  }

  Future<ExternalDisplayStatus> getExternalDisplayStatus() async {
    if (externalDisplayStatusOverride != null) {
      return externalDisplayStatusOverride!();
    }
    if (!_supportsNativeChannel) return const ExternalDisplayStatus();
    _ensureChannelHandler();
    return ExternalDisplayStatus.fromDynamic(
      await _invokeMap('getExternalDisplayStatus'),
    );
  }

  Future<bool> pushExternalStageState(Map<String, dynamic> state) async {
    if (pushExternalStageStateOverride != null) {
      return pushExternalStageStateOverride!(state);
    }
    if (!_supportsNativeChannel) return false;
    return _invokeBool('pushExternalStageState', {
      'stateJson': jsonEncode(state),
    });
  }

  Stream<Map<String, dynamic>> get stageInputStream {
    _ensureExternalStageChannelHandler();
    return _stageInputController.stream;
  }

  /// Sends a pointer move, click or typed text to the app on the TV.
  Future<void> sendStageInput(Map<String, Object?> input) async {
    if (stageInputOverride != null) return stageInputOverride!(input);
    await _invokeBool('stageInput', input);
  }

  /// Shows the app at desktop size on a hidden screen and streams it (Android).
  Future<bool> startCastStream(Map<String, Object?> args) async {
    if (startCastStreamOverride != null) return startCastStreamOverride!(args);
    _ensureChannelHandler();
    return _invokeBool('startCastStream', args);
  }

  Future<void> stopCastStream() async {
    if (startCastStreamOverride != null || !_supportsNativeChannel) return;
    await _invokeBool('stopCastStream');
  }

  Future<Map<String, dynamic>?> getInitialExternalStageState() async {
    if (!_supportsNativeChannel) return null;
    try {
      _ensureExternalStageChannelHandler();
      final raw = await _externalStageChannel.invokeMethod<dynamic>(
        'getInitialStageState',
      );
      return _decodeStagePayload(raw);
    } catch (_) {
      return null;
    }
  }

  Future<bool> disconnectExternalDisplay() async {
    if (disconnectExternalDisplayOverride != null) {
      return disconnectExternalDisplayOverride!();
    }
    if (!_supportsNativeChannel) return false;
    return _invokeBool('disconnectExternalDisplay');
  }

  Future<bool> openExternalUrl(String url) async {
    final trimmed = url.trim();
    final uri = Uri.tryParse(trimmed);
    final scheme = uri?.scheme.toLowerCase() ?? '';
    // parabola-sky: the immersive companion app on Vision Pro.
    if (uri == null || !const {'https', 'http', 'parabola-sky'}.contains(scheme)) {
      return false;
    }
    if (openExternalUrlOverride != null) {
      return openExternalUrlOverride!(trimmed);
    }
    if (_supportsNativeChannel) {
      try {
        final ok = await _channel.invokeMethod<bool>('openExternalUrl', {
          'url': trimmed,
        });
        if (ok == true) return true;
      } on MissingPluginException {
        // Fall through to desktop launcher
      } catch (_) {}
    }
    if (kIsWeb) return false;
    return _launchDesktopTarget(trimmed);
  }

  /// Test hook: receives what would be spoken.
  void Function(String text)? speakOverride;

  /// Reads [text] aloud with the platform's own voice (answers to voice
  /// assistant requests). Returns false where no voice is available.
  /// Speaks [text] in the voice for [lang] (BCP-47), or for the text's own
  /// script: a Tamil answer needs a Tamil voice whatever the UI language.
  Future<bool> speak(String text, {String? lang, String appLanguage = 'en'}) async {
    final t = text.trim();
    if (t.isEmpty) return false;
    final voice = lang ?? speechLanguageFor(t, appLanguage: appLanguage);
    if (speakOverride != null) {
      speakOverride!(t);
      return true;
    }
    if (kIsWeb) return false;
    if (isMobileNative || Platform.isMacOS) {
      try {
        return await _channel.invokeMethod<bool>('speak', {'text': t, 'lang': voice}) ?? false;
      } catch (_) {
        return false;
      }
    }
    try {
      if (Platform.isLinux) {
        await Process.start('spd-say', ['-l', voice.split('-').first, '--', t],
            mode: ProcessStartMode.detached);
        return true;
      }
      if (Platform.isWindows) {
        // Text goes through an environment variable, never the command line.
        await Process.start(
          'powershell',
          [
            '-NoProfile',
            '-Command',
            r'Add-Type -AssemblyName System.Speech; (New-Object System.Speech.Synthesis.SpeechSynthesizer).Speak($env:PARABOLA_SAY)',
          ],
          environment: {'PARABOLA_SAY': t},
          mode: ProcessStartMode.detached,
        );
        return true;
      }
    } catch (_) {}
    return false;
  }

  Future<bool> openFile(String path, {String? mimeType}) async {
    if (openFileOverride != null) {
      return openFileOverride!(path, mimeType: mimeType);
    }
    if (_supportsNativeChannel) {
      try {
        final ok = await _channel.invokeMethod<bool>('openFile', {
          'path': path,
          'mimeType': mimeType ?? inferMimeTypeFromPath(path),
        });
        return ok ?? false;
      } on MissingPluginException {
        // Fall through to desktop OS launcher
      } catch (_) {
        return false;
      }
    }
    return _launchDesktopTarget(path);
  }

  /// Controller readings from Android and macOS.
  void Function(PadState state)? onGamepad;

  /// For a controller user in a text field. Phones and headsets have a system
  /// keyboard; under Steam, Steam's own is asked for the way SDL does.
  Future<void> showOnScreenKeyboard() async {
    if (isMobileNative) {
      await SystemChannels.textInput.invokeMethod<void>('TextInput.show');
    } else if (const ['SteamDeck', 'SteamGameId', 'SteamAppId'].any(Platform.environment.containsKey)) {
      await _launchDesktopTarget('steam://open/keyboard?XPosition=0&YPosition=0&Width=0&Height=0&Mode=0');
    }
  }

  @visibleForTesting
  Future<PrintOutcome> Function(String path, String title)? printPdfOverride;

  /// Hands a PDF to the system print dialog (Android, iOS, macOS). Windows and
  /// Linux have no print dialog a plain app can open for a PDF, so the file
  /// opens in the user's PDF viewer, which has one.
  Future<PrintOutcome> printPdf(String path, {required String title}) async {
    if (printPdfOverride != null) return printPdfOverride!(path, title);
    if (Platform.isAndroid || Platform.isIOS || Platform.isMacOS) {
      try {
        final ok = await _channel.invokeMethod<bool>('printPdf', {
          'path': path,
          'title': title,
        });
        if (ok == true) return PrintOutcome.dialog;
      } catch (_) {
        // No print service: fall back to a viewer below.
      }
    }
    return await openFile(path, mimeType: 'application/pdf')
        ? PrintOutcome.viewer
        : PrintOutcome.unavailable;
  }

  /// Checks whether the host OS has an ebook reader (rather than an archive
  /// extractor like file-roller) configured for `application/epub+zip`.
  Future<bool> hasConfiguredEpubReader() async {
    if (hasConfiguredEpubReaderOverride != null) {
      return hasConfiguredEpubReaderOverride!();
    }
    if (Platform.isAndroid || Platform.isIOS || Platform.isMacOS) {
      return true;
    }
    if (Platform.isLinux) {
      try {
        final res = await Process.run('xdg-mime', [
          'query',
          'default',
          'application/epub+zip',
        ]);
        if (res.exitCode != 0) return false;
        final desktop = res.stdout.toString().trim().toLowerCase();
        if (desktop.isEmpty) return false;
        const archiveManagers = [
          'file-roller',
          'ark',
          'engrampa',
          'xarchiver',
          'peazip',
          'lxqt-archiver',
          'squeeze',
          'fileroller',
        ];
        return !archiveManagers.any(desktop.contains);
      } catch (_) {
        return false;
      }
    }
    return false;
  }

  /// Dispatches a local OS push notification (with optional `parabola://v1/...`
  /// Knowledgebase deep link) via Android NotificationManager, iOS
  /// UNUserNotificationCenter, Linux `notify-send`, macOS `osascript`, or
  /// Windows PowerShell notification.
  Future<bool> dispatchLocalNotification({
    required String title,
    required String body,
    String? deepLinkUri,
    int notificationId = 1001,
  }) async {
    if (dispatchNotificationOverride != null) {
      return dispatchNotificationOverride!(
        title: title,
        body: body,
        deepLinkUri: deepLinkUri,
      );
    }
    if (_supportsNativeChannel) {
      try {
        final ok = await _channel
            .invokeMethod<bool>('dispatchLocalNotification', {
              'title': title,
              'body': body,
              if (deepLinkUri != null && deepLinkUri.isNotEmpty)
                'deepLinkUri': deepLinkUri,
              'notificationId': notificationId,
            });
        return ok ?? false;
      } on MissingPluginException {
        // Fall through to desktop OS launcher
      } catch (_) {
        return false;
      }
    }
    // Linux and Windows (and macOS when its native plugin is missing).
    return DesktopNotifier.instance.show(
      notificationId: notificationId,
      title: title,
      body: body,
      deepLinkUri: deepLinkUri,
    );
  }

  Future<void> safeDeleteTempFile(PickedMediaFile file) async {
    if (!file.isTemporary || file.path.isEmpty) return;
    try {
      final f = File(file.path);
      if (f.existsSync()) {
        f.deleteSync();
      }
      final parent = f.parent;
      if (parent.path.contains('picked_media') && parent.existsSync()) {
        final remaining = parent.listSync();
        if (remaining.isEmpty) {
          parent.deleteSync();
        }
      }
    } catch (_) {}
  }

  /// Opens a native OS Save-As dialog to write [sourcePath] to a user-chosen
  /// destination (Android SAF `ACTION_CREATE_DOCUMENT`, iOS `UIDocumentPicker`,
  /// macOS `NSSavePanel`, Windows `IFileSaveDialog`, Linux `zenity`/`kdialog`).
  /// Returns the chosen path/URI string, or `null` when cancelled/unavailable.
  Future<String?> saveBackupDocument({
    required String sourcePath,
    required String suggestedName,
    String mimeType = 'application/vnd.parabola.backup+json',
  }) async {
    if (saveDocumentOverride != null) {
      return saveDocumentOverride!(
        sourcePath: sourcePath,
        suggestedName: suggestedName,
      );
    }
    if (_supportsNativeChannel) {
      try {
        final raw = await _channel.invokeMethod<dynamic>('saveDocument', {
          'sourcePath': sourcePath,
          'suggestedName': suggestedName,
          'mimeType': mimeType,
        });
        if (raw is Map && raw['saved'] == true) {
          final dest =
              (raw['uri'] as String?) ??
              (raw['path'] as String?) ??
              (raw['name'] as String?) ??
              suggestedName;
          return dest;
        }
        return null;
      } on MissingPluginException {
        // Fall through to Linux/desktop helpers
      } catch (_) {
        return null;
      }
    }
    if (!kIsWeb && Platform.isLinux) {
      try {
        final cmds = [
          (
            'zenity',
            [
              '--file-selection',
              '--save',
              '--confirm-overwrite',
              '--title=Save PARABOLA Backup',
              '--filename=$suggestedName',
            ],
          ),
          ('kdialog', ['--getsavefilename', suggestedName]),
        ];
        for (final (bin, args) in cmds) {
          if ((await Process.run('which', [bin])).exitCode != 0) continue;
          final res = await Process.run(bin, args);
          if (res.exitCode == 0) {
            final chosen = (res.stdout as String).trim();
            if (chosen.isNotEmpty) {
              await File(sourcePath).copy(chosen);
              return chosen;
            }
          }
          return null;
        }
      } catch (_) {}
    }
    return null;
  }

  /// Opens a native folder picker (`pickDirectory` on macOS/Windows,
  /// `zenity --directory` on Linux). On Android use [pickCloudFolder].
  Future<String?> pickDirectory() async {
    if (pickDirectoryOverride != null) {
      return pickDirectoryOverride!();
    }
    if (!kIsWeb && (Platform.isMacOS || Platform.isWindows)) {
      try {
        final path = await _channel.invokeMethod<String>('pickDirectory');
        if (path != null && path.trim().isNotEmpty) return path.trim();
        return null;
      } catch (_) {
        return null;
      }
    }
    if (!kIsWeb && Platform.isLinux) {
      try {
        final whichZ = await Process.run('which', ['zenity']);
        if (whichZ.exitCode == 0) {
          final res = await Process.run('zenity', [
            '--file-selection',
            '--directory',
            '--title=Select Cloud Sync / Backup Folder',
          ]);
          if (res.exitCode == 0) {
            final p = (res.stdout as String).trim();
            if (p.isNotEmpty) return p;
          }
        }
      } catch (_) {}
    }
    return null;
  }

  // ── Android Storage Access Framework (SAF) Cloud Folder Integration ──────

  Future<Map<String, dynamic>?> pickCloudFolder() async {
    if (!isAndroid) return null;
    return _invokeMap('pickCloudFolder');
  }

  Future<Map<String, dynamic>> getCloudFolderStatus() async {
    if (!isAndroid) return const {'configured': false, 'writable': false};
    return await _invokeMap('getCloudFolderStatus') ??
        const {'configured': false, 'writable': false};
  }

  Future<Map<String, dynamic>> saveToCloudFolder({
    required String sourcePath,
    required String fileName,
  }) async {
    if (!isAndroid) {
      return const {
        'saved': false,
        'error': 'SAF folder only applies on Android',
      };
    }
    try {
      final raw = await _channel.invokeMethod<dynamic>('saveToCloudFolder', {
        'sourcePath': sourcePath,
        'fileName': fileName,
      });
      if (raw is Map) return raw.cast<String, dynamic>();
    } catch (e) {
      return {'saved': false, 'error': e.toString()};
    }
    return const {'saved': false, 'error': 'Unknown SAF write failure'};
  }

  Future<List<Map<String, dynamic>>> listCloudFolderBackups() async {
    if (!isAndroid) return const [];
    return _invokeMapList('listCloudFolderBackups');
  }

  Future<String?> stageCloudFolderBackup({
    required String documentId,
    required String fileName,
  }) async {
    if (!isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>('stageCloudFolderBackup', {
        'documentId': documentId,
        'fileName': fileName,
      });
    } catch (_) {
      return null;
    }
  }

  // ── Apple iCloud Drive / Ubiquity Container Bridge ───────────────────────

  Future<Map<String, dynamic>> getICloudStatus() async {
    if (icloudStatusOverride != null) {
      return icloudStatusOverride!();
    }
    const unavailable = {
      'available': false,
      'signedIn': false,
      'containerPath': '',
      'requiresPickerFallback': true,
    };
    if (!isApple) return unavailable;
    // Widget/unit tests have no platform-channel responder: asking the bridge
    // would suspend forever on an Apple test host (Linux CI happens to skip it).
    if (Platform.environment['FLUTTER_TEST'] == 'true') return unavailable;
    return await _invokeMap('icloudStatus') ?? unavailable;
  }

  Future<Map<String, dynamic>> saveBackupToICloud({
    required String sourcePath,
    required String fileName,
  }) async {
    if (icloudSaveOverride != null) {
      return icloudSaveOverride!(sourcePath: sourcePath, fileName: fileName);
    }
    if (!isApple) {
      return const {
        'saved': false,
        'error': 'Apple iCloud container requires iOS or macOS',
      };
    }
    try {
      final raw = await _channel.invokeMethod<dynamic>('icloudSaveBackup', {
        'sourcePath': sourcePath,
        'fileName': fileName,
      });
      if (raw is Map) return raw.cast<String, dynamic>();
    } catch (e) {
      return {'saved': false, 'error': e.toString()};
    }
    return const {'saved': false, 'error': 'iCloud save failed'};
  }

  Future<List<Map<String, dynamic>>> listICloudBackups() async {
    if (icloudListOverride != null) {
      return icloudListOverride!();
    }
    if (!isApple) return const [];
    if (Platform.environment['FLUTTER_TEST'] == 'true') return const [];
    return _invokeMapList('icloudListBackups');
  }

  Future<String?> downloadICloudBackup(String identifier) async {
    if (icloudDownloadOverride != null) {
      return icloudDownloadOverride!(identifier);
    }
    if (!isApple) return null;
    try {
      return await _channel.invokeMethod<String>('icloudDownloadBackup', {
        'identifier': identifier,
      });
    } catch (_) {
      return null;
    }
  }

  Future<bool> deleteICloudBackup(String identifier) async {
    if (icloudDeleteOverride != null) {
      return icloudDeleteOverride!(identifier);
    }
    if (!isApple) return false;
    return _invokeBool('icloudDeleteBackup', {'identifier': identifier});
  }

  // ── Native Messaging, Stickers, Google Messages & iMessage Pack Bridge ───

  Future<MessagingCapabilities> getMessagingCapabilities() async {
    if (getMessagingCapabilitiesOverride != null) {
      return getMessagingCapabilitiesOverride!();
    }
    final fallbackPlatform = kIsWeb ? 'web' : Platform.operatingSystem;
    final fallbackDir = kIsWeb
        ? ''
        : '${Directory.systemTemp.path}${Platform.pathSeparator}parabola_stickers';
    if (!kIsWeb && Platform.environment['FLUTTER_TEST'] != 'true') {
      if (Platform.isAndroid ||
          Platform.isIOS ||
          Platform.isMacOS ||
          Platform.isWindows) {
        try {
          final raw = await _channel.invokeMethod<dynamic>(
            'getMessagingCapabilities',
          );
          return MessagingCapabilities.fromDynamic(
            raw,
            fallbackPlatform: fallbackPlatform,
            fallbackStagingDir: fallbackDir,
          );
        } catch (_) {}
      }
    }
    return MessagingCapabilities(
      platform: fallbackPlatform,
      stagingDir: fallbackDir,
    );
  }

  Future<bool> shareRichSticker({
    required String filePath,
    required String title,
    required String altText,
    required String deepLinkUri,
    bool preferGoogleMessages = false,
  }) async {
    if (shareRichStickerOverride != null) {
      return shareRichStickerOverride!(
        filePath: filePath,
        title: title,
        altText: altText,
        deepLinkUri: deepLinkUri,
        preferGoogleMessages: preferGoogleMessages,
      );
    }
    if (!kIsWeb && Platform.environment['FLUTTER_TEST'] != 'true') {
      if (Platform.isAndroid ||
          Platform.isIOS ||
          Platform.isMacOS ||
          Platform.isWindows) {
        try {
          final ok = await _channel.invokeMethod<bool>('shareRichSticker', {
            'path': filePath,
            'title': title,
            'altText': altText,
            'deepLinkUri': deepLinkUri,
            'preferGoogleMessages': preferGoogleMessages,
          });
          if (ok == true) return true;
        } catch (_) {}
      }
    }
    if (filePath.trim().isNotEmpty && await File(filePath).exists()) {
      return shareFile(
        filePath,
        mimeType: 'image/png',
        title: title,
        text: '$altText\n$deepLinkUri',
      );
    }
    return shareText('$altText\n$deepLinkUri', subject: title);
  }

  Future<Map<String, dynamic>?> stageNativeStickerPack({
    required double jdUt,
    bool hasLocation = true,
    double lat = 51.4779,
    double lon = -0.0015,
    String hsys = 'W',
    String? title,
  }) async {
    if (stageNativeStickerPackOverride != null) {
      return stageNativeStickerPackOverride!(
        jdUt: jdUt,
        hasLocation: hasLocation,
        lat: lat,
        lon: lon,
        hsys: hsys,
        title: title,
      );
    }
    String dirPath = kIsWeb
        ? ''
        : '${Directory.systemTemp.path}${Platform.pathSeparator}parabola_stickers';
    final useNativeChannel =
        !kIsWeb &&
        Platform.environment['FLUTTER_TEST'] != 'true' &&
        (Platform.isAndroid ||
            Platform.isIOS ||
            Platform.isMacOS ||
            Platform.isWindows);
    if (useNativeChannel) {
      try {
        final nativeDir = await _channel.invokeMethod<String>(
          'stageNativeStickerPack',
          const {'notify': false},
        );
        if (nativeDir != null && nativeDir.trim().isNotEmpty) {
          dirPath = nativeDir.trim();
        }
      } catch (_) {}
    }
    if (dirPath.isEmpty || !ParabolaBridge.isAvailable) {
      return null;
    }
    final manifest = ParabolaBridge().stageStickerPack(
      outputDir: dirPath,
      jdUt: jdUt,
      hasLocation: hasLocation,
      lat: lat,
      lon: lon,
      hsys: hsys,
      title: title,
      // Sticker Studio designs, rendered at this pack's moment.
      custom: [
        for (final c in AppThemeController.instance.workspacePreferences.customStickers)
          {...c, 'jdUt': jdUt, 'hasLocation': hasLocation, 'lat': lat, 'lon': lon, 'hsys': hsys},
      ],
    );
    if (manifest != null && useNativeChannel) {
      try {
        await _channel.invokeMethod<String>('stageNativeStickerPack', const {
          'notify': true,
        });
      } catch (_) {}
    }
    return manifest;
  }

  // MARK: - Platform Security (Screen Lock / Biometrics / DPAPI / Passphrase Policy)

  Future<PlatformSecurityCapabilities> getPlatformSecurityCapabilities() async {
    if (platformSecurityCapabilitiesOverrideForTest != null) {
      return platformSecurityCapabilitiesOverrideForTest!();
    }
    if (kIsWeb || Platform.environment['FLUTTER_TEST'] == 'true') {
      return const PlatformSecurityCapabilities();
    }
    // Linux desktop uses custom passphrase only (no DBus secret-tool keyring),
    // preventing headless/session keyring hangs during unlock or decryption.
    if (Platform.isLinux) {
      return const PlatformSecurityCapabilities(
        supported: false,
        isDeviceSecure: false,
        biometricAvailable: false,
        method: 'passphrase_only',
        label: 'Custom Passphrase',
      );
    }
    if (_supportsNativeChannel) {
      try {
        final raw = await _channel.invokeMethod<dynamic>(
          'getPlatformSecurityCapabilities',
        );
        return PlatformSecurityCapabilities.fromDynamic(raw);
      } catch (_) {}
    }
    return const PlatformSecurityCapabilities();
  }

  /// Reads the native capability map once; safe on every platform and in
  /// tests (a missing channel handler leaves the permissive defaults).
  Future<PlatformCapabilities> refreshPlatformCapabilities() async {
    if (platformCapabilitiesOverrideForTest != null) {
      _platformCapabilities = await platformCapabilitiesOverrideForTest!();
      return _platformCapabilities!;
    }
    if (kIsWeb || Platform.environment['FLUTTER_TEST'] == 'true') {
      _platformCapabilities ??= const PlatformCapabilities();
      return _platformCapabilities!;
    }
    if (_supportsNativeChannel) {
      try {
        final raw = await _channel.invokeMethod<dynamic>(
          'getPlatformCapabilities',
        );
        _platformCapabilities = PlatformCapabilities.fromDynamic(raw);
      } catch (_) {}
    }
    _platformCapabilities ??= const PlatformCapabilities();
    return _platformCapabilities!;
  }

  Future<String?> authenticateAndGetPlatformKey({
    String keyId = 'parabola_vault_default',
    String reason = 'Unlock your encrypted PARABOLA Vault',
  }) async {
    if (authenticatePlatformKeyOverrideForTest != null) {
      return authenticatePlatformKeyOverrideForTest!(
        keyId: keyId,
        reason: reason,
      );
    }
    if (kIsWeb ||
        Platform.environment['FLUTTER_TEST'] == 'true' ||
        Platform.isLinux) {
      return null;
    }
    if (_supportsNativeChannel) {
      try {
        final key = await _channel.invokeMethod<String>(
          'authenticateAndGetPlatformKey',
          {'keyId': keyId, 'reason': reason},
        );
        if (key != null && key.trim().isNotEmpty) {
          return key.trim();
        }
        return null;
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  /// Read-only, timeout-guarded lookup for legacy vaults on Linux that were
  /// encrypted via `secret-tool` before Linux switched to passphrase-only.
  /// Never writes or overwrites keys in the keyring.
  Future<String?> tryLegacyLinuxSecretLookup({
    String keyId = 'parabola_vault_default',
    Duration timeout = const Duration(seconds: 5),
  }) async {
    if (authenticatePlatformKeyOverrideForTest != null) {
      return authenticatePlatformKeyOverrideForTest!(
        keyId: keyId,
        reason: 'Legacy Linux Keyring lookup',
      );
    }
    if (kIsWeb ||
        Platform.environment['FLUTTER_TEST'] == 'true' ||
        !Platform.isLinux) {
      return null;
    }
    final cleanId = keyId.trim().isEmpty
        ? 'parabola_vault_default'
        : keyId.trim();
    Process? proc;
    try {
      proc = await Process.start('secret-tool', [
        'lookup',
        'service',
        'science.deptoftheunseen.parabola',
        'key_id',
        cleanId,
      ]);
      unawaited(proc.stderr.drain<void>().catchError((_) {}));
      final outFuture = utf8.decoder.bind(proc.stdout).join();
      final exitCode = await proc.exitCode.timeout(
        timeout,
        onTimeout: () {
          proc?.kill();
          return -1;
        },
      );
      if (exitCode != 0) return null;
      final existing = (await outFuture.timeout(
        const Duration(seconds: 1),
        onTimeout: () => '',
      )).trim();
      return existing.isEmpty ? null : existing;
    } catch (_) {
      proc?.kill();
      return null;
    }
  }

  Future<bool> deletePlatformKey({
    String keyId = 'parabola_vault_default',
  }) async {
    if (deletePlatformKeyOverrideForTest != null) {
      return deletePlatformKeyOverrideForTest!(keyId: keyId);
    }
    if (kIsWeb || Platform.environment['FLUTTER_TEST'] == 'true') {
      return false;
    }
    if (_supportsNativeChannel) {
      return _invokeBool('deletePlatformKey', {'keyId': keyId});
    }
    if (Platform.isLinux) {
      try {
        final res = await Process.run('secret-tool', [
          'clear',
          'service',
          'science.deptoftheunseen.parabola',
          'key_id',
          keyId,
        ]).timeout(const Duration(seconds: 3));
        return res.exitCode == 0;
      } catch (_) {
        return false;
      }
    }
    return false;
  }

  // MARK: - Scheduled Local Notifications

  Future<bool> scheduleLocalNotification({
    required int notificationId,
    required String title,
    required String body,
    required DateTime triggerAtUtc,
    String? deepLinkUri,
    String? alertId,
  }) async {
    if (scheduleNotificationOverrideForTest != null) {
      return scheduleNotificationOverrideForTest!(
        notificationId: notificationId,
        title: title,
        body: body,
        triggerAtUtc: triggerAtUtc,
        deepLinkUri: deepLinkUri,
      );
    }
    if (kIsWeb || Platform.environment['FLUTTER_TEST'] == 'true') {
      return false;
    }
    if (isMobileNative || Platform.isMacOS) {
      try {
        final ok = await _channel
            .invokeMethod<bool>('scheduleLocalNotification', {
              'notificationId': notificationId,
              'title': title,
              'body': body,
              'triggerAtEpochMs': triggerAtUtc.toUtc().millisecondsSinceEpoch,
              if (deepLinkUri != null && deepLinkUri.isNotEmpty)
                'deepLinkUri': deepLinkUri,
              if (alertId != null && alertId.isNotEmpty) 'alertId': alertId,
            });
        if (ok == true && Platform.isMacOS) {
          // UNUserNotificationCenter keeps it after quit; remember it so the
          // bus can mark it delivered instead of posting it twice.
          await DesktopNotifier.instance.recordNativeSchedule(
            notificationId: notificationId,
            triggerAtUtc: triggerAtUtc,
            alertId: alertId,
          );
        }
        return ok == true;
      } catch (_) {}
    }
    // Linux / Windows: hand it to the OS scheduler (systemd user timers /
    // Windows scheduled toasts) so it fires even when PARABOLA is closed.
    _desktopScheduledNotifications.remove(notificationId)?.cancel();
    if (await DesktopNotifier.instance.schedule(
      notificationId: notificationId,
      title: title,
      body: body,
      triggerAtUtc: triggerAtUtc,
      deepLinkUri: deepLinkUri,
      alertId: alertId,
    )) {
      return true;
    }
    // Fallback (sandboxed or non-systemd Linux): in-process Timer firing while open
    _desktopScheduledNotifications.remove(notificationId)?.cancel();
    var delay = triggerAtUtc.toUtc().difference(DateTime.now().toUtc());
    if (delay.isNegative || delay < const Duration(seconds: 2)) {
      delay = const Duration(seconds: 2);
    }
    // Cap Dart Timer at 30 days to avoid 32-bit timer overflow on some VMs.
    if (delay > const Duration(days: 30)) {
      return false;
    }
    _desktopScheduledNotifications[notificationId] = Timer(delay, () {
      _desktopScheduledNotifications.remove(notificationId);
      unawaited(
        dispatchLocalNotification(
          title: title,
          body: body,
          deepLinkUri: deepLinkUri,
          notificationId: notificationId,
        ),
      );
    });
    return true;
  }

  Future<bool> cancelScheduledNotification(int notificationId) async {
    if (cancelScheduledNotificationOverrideForTest != null) {
      return cancelScheduledNotificationOverrideForTest!(
        notificationId: notificationId,
      );
    }
    _desktopScheduledNotifications.remove(notificationId)?.cancel();
    if (kIsWeb || Platform.environment['FLUTTER_TEST'] == 'true') {
      return true;
    }
    final desktop = DesktopNotifier.instance.cancel(notificationId);
    if (isMobileNative || Platform.isMacOS) {
      await desktop;
      return _invokeBool('cancelScheduledNotification', {
        'notificationId': notificationId,
      });
    }
    return desktop;
  }

  Future<bool> cancelAllScheduledNotifications() async {
    if (cancelAllScheduledNotificationsOverrideForTest != null) {
      return cancelAllScheduledNotificationsOverrideForTest!();
    }
    for (final t in _desktopScheduledNotifications.values) {
      t.cancel();
    }
    _desktopScheduledNotifications.clear();
    if (kIsWeb || Platform.environment['FLUTTER_TEST'] == 'true') {
      return true;
    }
    final desktop = DesktopNotifier.instance.cancelAll();
    if (isMobileNative || Platform.isMacOS) {
      await desktop;
      return _invokeBool('cancelAllScheduledNotifications');
    }
    return desktop;
  }

  /// Makes sure the OS will show PARABOLA's notifications, asking for the
  /// Android 13+ POST_NOTIFICATIONS permission when needed, and waits for the
  /// user's answer. Returns false when notifications are blocked, so callers
  /// can keep alerts undelivered instead of posting into the void.
  Future<bool> ensureNotificationPermission() async {
    if (ensureNotificationPermissionOverrideForTest != null) {
      return ensureNotificationPermissionOverrideForTest!();
    }
    if (kIsWeb || Platform.environment['FLUTTER_TEST'] == 'true') return true;
    // Linux and Windows have no per-app runtime prompt; posting reports
    // failure itself. Android and macOS ask the user and wait.
    if (!isAndroid && !Platform.isMacOS) return true;
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'requestNotificationPermission',
      );
      return res?['granted'] == true;
    } on MissingPluginException {
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Opens the OS notification settings for PARABOLA (Android), for when the
  /// user has blocked notifications and the permission dialog no longer shows.
  Future<bool> openNotificationSettings() async {
    if (kIsWeb) return false;
    if (isAndroid || Platform.isMacOS) {
      return _invokeBool('openNotificationSettings');
    }
    try {
      if (Platform.isWindows) {
        await Process.start('explorer.exe', ['ms-settings:notifications']);
        return true;
      }
      if (Platform.isLinux) {
        // GNOME / Cinnamon / Budgie, then KDE Plasma.
        for (final cmd in const [
          ['gnome-control-center', 'notifications'],
          ['systemsettings', 'kcm_notifications'],
          ['kcmshell6', 'kcm_notifications'],
          ['kcmshell5', 'kcm_notifications'],
        ]) {
          try {
            await Process.start(
              cmd.first,
              cmd.sublist(1),
              mode: ProcessStartMode.detached,
            );
            return true;
          } catch (_) {}
        }
      }
    } catch (_) {}
    return false;
  }

  /// Alert ids whose OS-scheduled notification has already been shown while
  /// the app was closed. Reading them clears them.
  Future<List<String>> consumeFiredScheduledAlertIds() async {
    if (consumeFiredScheduledAlertIdsOverrideForTest != null) {
      return consumeFiredScheduledAlertIdsOverrideForTest!();
    }
    if (kIsWeb || Platform.environment['FLUTTER_TEST'] == 'true') {
      return const [];
    }
    if (!isAndroid) return DesktopNotifier.instance.consumeFiredAlertIds();
    try {
      final ids = await _channel.invokeListMethod<String>(
        'consumeFiredAlertIds',
      );
      return ids ?? const [];
    } catch (_) {
      return const [];
    }
  }

  // MARK: - OS Contacts Integration

  Future<ContactsCapabilities> getContactsCapabilities() async {
    if (contactsCapabilitiesOverrideForTest != null) {
      return contactsCapabilitiesOverrideForTest!();
    }
    if (kIsWeb || Platform.environment['FLUTTER_TEST'] == 'true') {
      return const ContactsCapabilities();
    }
    if (isMobileNative || Platform.isMacOS) {
      try {
        final raw = await _channel.invokeMethod<dynamic>(
          'getContactsCapabilities',
        );
        return ContactsCapabilities.fromDynamic(raw);
      } catch (_) {}
    }
    return const ContactsCapabilities(
      supported: false,
      canImport: false,
      canExport: false,
      supportsVCardFallback: true,
    );
  }

  Future<Map<String, dynamic>?> pickSystemContact() async {
    if (pickSystemContactOverrideForTest != null) {
      return pickSystemContactOverrideForTest!();
    }
    if (kIsWeb || Platform.environment['FLUTTER_TEST'] == 'true') {
      return null;
    }
    if (isMobileNative || Platform.isMacOS) {
      return _invokeMap('pickSystemContact');
    }
    return null;
  }

  Future<bool> exportToSystemContacts(Map<String, dynamic> contact) async {
    if (exportSystemContactOverrideForTest != null) {
      return exportSystemContactOverrideForTest!(contact);
    }
    if (kIsWeb || Platform.environment['FLUTTER_TEST'] == 'true') {
      return false;
    }
    if (isMobileNative || Platform.isMacOS) {
      return _invokeBool('exportToSystemContacts', contact);
    }
    return false;
  }

  // MARK: - Cross-Platform OS Widgets Integration

  Future<WidgetPlatformCapabilities> getWidgetCapabilities() async {
    if (widgetCapabilitiesOverrideForTest != null) {
      return widgetCapabilitiesOverrideForTest!();
    }
    if (kIsWeb) {
      return const WidgetPlatformCapabilities(
        supported: true,
        canPinWidgets: false,
        platformKind: 'web',
        supportsLockScreen: false,
        setupSummary:
            'Embed <parabola-widget> Web Component or open /widget.html',
      );
    }
    if (Platform.environment['FLUTTER_TEST'] == 'true') {
      return const WidgetPlatformCapabilities();
    }
    if (Platform.isAndroid ||
        Platform.isIOS ||
        Platform.isMacOS ||
        Platform.isWindows) {
      try {
        final raw = await _channel.invokeMethod<dynamic>(
          'getWidgetCapabilities',
        );
        return WidgetPlatformCapabilities.fromDynamic(raw);
      } catch (_) {}
    }
    return const WidgetPlatformCapabilities(
      supported: false,
      platformKind: 'linux',
      setupSummary:
          'Linux DE widgets planned for a future milestone; use PNG cards or CLI.',
    );
  }

  /// Hands the native widgets a PNG to draw behind them; null clears it.
  Future<bool> setWidgetWallpaper(Uint8List? png) async {
    if (kIsWeb || Platform.environment['FLUTTER_TEST'] == 'true') return false;
    if (!(Platform.isAndroid || Platform.isIOS)) return false;
    try {
      return await _channel.invokeMethod<bool>('setWidgetWallpaper', png) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Chart-wheel home-screen widget calls (ChartWheelWidgetSync): `getChartWheelWidgetConfig`,
  /// `setChartWheelWidgetConfig`, `refreshChartWheelWidgets` (Android), `chartWheelWidgetInstalled`
  /// and `setChartWheelFrames` (iOS). Null off mobile or on failure.
  Future<Object?> chartWheelWidget(String method, [Object? args]) async {
    if (kIsWeb || Platform.environment['FLUTTER_TEST'] == 'true') return null;
    if (!(Platform.isAndroid || Platform.isIOS)) return null;
    try {
      return await _channel.invokeMethod<Object?>(method, args);
    } catch (_) {
      return null;
    }
  }

  /// Set by WidgetSyncService.attachWatch: drains commands a paired watch sent.
  Future<void> Function()? onWatchCommands;

  /// Commands (`parabola-watch-v1` JSON) the native layer queued from a paired
  /// watch since the last call; empty where there is no watch link.
  Future<List<String>> consumeWatchCommands() async {
    if (kIsWeb || Platform.environment['FLUTTER_TEST'] == 'true') return const [];
    if (!Platform.isAndroid && !Platform.isIOS) return const [];
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('consumeWatchCommands');
      return [...?raw?.whereType<String>()];
    } catch (_) {
      return const [];
    }
  }

  /// Routes a deep link (e.g. a watch's "open on phone") like any incoming link.
  void deliverIncomingLink(String link) => _incomingController
      .add(IncomingPlatformPayload(type: 'share_payload', shareText: link));

  Future<bool> syncWidgetTimeline(Map<String, dynamic> payload) async {
    if (syncWidgetTimelineOverrideForTest != null) {
      return syncWidgetTimelineOverrideForTest!(payload);
    }
    if (kIsWeb || Platform.environment['FLUTTER_TEST'] == 'true') {
      return false;
    }
    if (Platform.isAndroid ||
        Platform.isIOS ||
        Platform.isMacOS ||
        Platform.isWindows) {
      try {
        return await _invokeBool('syncWidgetTimeline', payload);
      } catch (_) {}
    }
    return false;
  }

  Future<bool> requestPinAndroidWidget({
    required String sizeFamily,
    required String widgetId,
  }) async {
    if (requestPinAndroidWidgetOverrideForTest != null) {
      return requestPinAndroidWidgetOverrideForTest!(
        sizeFamily: sizeFamily,
        widgetId: widgetId,
      );
    }
    if (kIsWeb || Platform.environment['FLUTTER_TEST'] == 'true') {
      return false;
    }
    if (Platform.isAndroid) {
      try {
        return await _invokeBool('requestPinAndroidWidget', {
          'sizeFamily': sizeFamily,
          'widgetId': widgetId,
        });
      } catch (_) {}
    }
    return false;
  }
}

/// The BCP-47 voice for [text], from its script. Latin-script text uses the
/// app language when that is Latin-script too, else English.
String speechLanguageFor(String text, {String appLanguage = 'en'}) {
  final counts = <String, int>{};
  for (final r in text.runes) {
    final tag = switch (r) {
      >= 0x0900 && <= 0x097F => appLanguage == 'mr' ? 'mr-IN' : 'hi-IN',
      >= 0x0980 && <= 0x09FF => 'bn-IN',
      >= 0x0B80 && <= 0x0BFF => 'ta-IN',
      >= 0x0600 && <= 0x06FF => 'ar',
      >= 0x0370 && <= 0x03FF => 'el-GR',
      >= 0x0400 && <= 0x04FF => 'ru-RU',
      >= 0xAC00 && <= 0xD7AF => 'ko-KR',
      >= 0x3040 && <= 0x30FF => 'ja-JP',
      >= 0x4E00 && <= 0x9FFF => appLanguage == 'ja' ? 'ja-JP' : (appLanguage == 'zh_Hant' ? 'zh-TW' : 'zh-CN'),
      _ => null,
    };
    if (tag != null) counts[tag] = (counts[tag] ?? 0) + 1;
  }
  if (counts.isNotEmpty) {
    return counts.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
  }
  return switch (appLanguage) {
    'es' => 'es-ES',
    'fr' => 'fr-FR',
    'pt_BR' => 'pt-BR',
    _ => 'en-US',
  };
}

/// PowerShell for the Windows file dialog; prints one chosen path per line.
@visibleForTesting
String windowsPickerScript({required bool allowMultiple, List<String>? mimeTypes}) {
  final m = mimeTypes ?? const [];
  final filter = m.contains('image/*')
      ? 'Images|*.png;*.jpg;*.jpeg;*.webp;*.gif|All files|*.*'
      : m.contains('audio/*')
          ? 'Audio|*.wav;*.mp3;*.m4a;*.ogg;*.flac|All files|*.*'
          : m.contains('application/json')
              ? 'JSON|*.json|All files|*.*'
              : 'All files|*.*';
  final multi = allowMultiple ? r'$true' : r'$false';
  return 'Add-Type -AssemblyName System.Windows.Forms; '
      r'$d = New-Object System.Windows.Forms.OpenFileDialog; '
      "\$d.Filter = '$filter'; "
      "\$d.Multiselect = $multi; "
      r"if ($d.ShowDialog() -eq 'OK') { $d.FileNames | ForEach-Object { Write-Output $_ } }";
}
