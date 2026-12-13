import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/services/platform_service.dart';

void main() {
  final service = ParabolaPlatformService.instance;

  tearDown(() {
    service.resetTestOverrides();
  });

  test('camera-less television hides live QR scanning but keeps image import',
      () async {
    service.mobileNativeOverrideForTest = true;
    service.platformCapabilitiesOverrideForTest = () async =>
        const PlatformCapabilities(
          platform: 'android',
          sdkInt: 24,
          hasCamera: false,
          hasTouchscreen: false,
          isTelevision: true,
        );

    final caps = await service.refreshPlatformCapabilities();
    expect(caps.hasCamera, isFalse);
    expect(service.supportsLiveCameraScanner, isFalse);
    expect(service.isTelevision, isTrue);
    expect(service.hasTouchscreen, isFalse);
  });

  test('camera-equipped phones keep the live scanner', () async {
    service.mobileNativeOverrideForTest = true;
    service.platformCapabilitiesOverrideForTest = () async =>
        const PlatformCapabilities(
          platform: 'android',
          sdkInt: 34,
          hasCamera: true,
          hasTouchscreen: true,
          isTelevision: false,
        );

    final caps = await service.refreshPlatformCapabilities();
    expect(caps.hasCamera, isTrue);
    expect(service.supportsLiveCameraScanner, isTrue);
    expect(service.isTelevision, isFalse);
    expect(service.hasTouchscreen, isTrue);
  });

  test('unknown native capabilities stay permissive', () async {
    service.mobileNativeOverrideForTest = true;
    final caps = await service.refreshPlatformCapabilities();
    expect(caps.hasCamera, isTrue);
    expect(service.supportsLiveCameraScanner, isTrue);
  });
}
