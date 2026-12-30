import 'dart:async';
import 'widgets/session_shell.dart';
import 'widgets/app_shortcuts.dart';
import 'screens/keyboard_shortcuts_screen.dart';
import 'screens/link_settings_screen.dart';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'l10n/parabola_l10n.dart';
import 'accessibility/display_scale.dart';
import 'chart/glyph_assets.dart';
import 'feature_gates.dart';
import 'ffi_bridge.dart';
import 'media/media_worker.dart';
import 'screens/media_studio_screen.dart';
import 'screens/audio_studio_screen.dart';
import 'screens/content_studio_screen.dart';
import 'screens/sticker_studio_screen.dart';
import 'screens/motion_studio_screen.dart';
import 'screens/aphelion_console_screen.dart';
import 'screens/appearance_settings_screen.dart';
import 'screens/backup_sync_screen.dart';
import 'screens/case_workspace_screen.dart';
import 'screens/lan_sync_screen.dart';
import 'screens/script_guide_screen.dart';
import 'services/gamepad/gamepad_service.dart';
import 'services/incoming_link_router.dart';
import 'services/report_diagnostics.dart';
import 'services/lan_sync_service.dart';
import 'services/platform_service.dart';
import 'screens/time_scrubber_screen.dart';
import 'screens/planetarium_screen.dart';
import 'screens/year_ephemeris_screen.dart';
import 'screens/circles_screen.dart';
import 'screens/synastry_screen.dart';
import 'theme.dart';
import 'widgets/liquid_glass.dart';
import 'screens/dashboard_screen.dart';
import 'screens/create_case_screen.dart';
import 'screens/chart_view_screen.dart';
import 'screens/dasha_view_screen.dart';
import 'screens/zr_view_screen.dart';
import 'screens/acg_view_screen.dart';
import 'screens/chart_defaults_screen.dart';
import 'screens/lunations_view_screen.dart';
import 'screens/multi_wheel_workspace_screen.dart';
import 'screens/progressions_screen.dart';
import 'screens/sky_calendar_screen.dart';
import 'screens/almanac_screen.dart';
import 'screens/stargazing_screen.dart';
import 'screens/chart_colors_screen.dart';
import 'screens/pattern_search_screen.dart';
import 'screens/knowledgebase_screen.dart';
import 'screens/resource_library_screen.dart';
import 'screens/mass_import_screen.dart';
import 'screens/notifications_screen.dart';
import 'screens/sidereal_observatory_screen.dart';
import 'screens/tabbed_chart_workspace_screen.dart';
import 'screens/widget_studio_screen.dart';
import 'screens/desktop_widgets_screen.dart';
import 'screens/chart_wheel_widget_screen.dart';
import 'desktop_widget/desktop_chart_widget_app.dart';
import 'desktop_widget/desktop_widget_host.dart';
import 'screens/advanced_analysis_hub_screen.dart';
import 'services/cast_stage.dart';
import 'services/notification_bus_service.dart';
import 'widgets/cast_remote_sheet.dart';
import 'widgets/vault_lock_gate.dart';
import 'widgets/workspace_browser_shell.dart';

Route<dynamic>? buildParabolaRoute(RouteSettings settings) {
  WidgetBuilder builder;
  switch (settings.name) {
    case '/new_tab':
      builder = (_) => const WorkspaceNewTabScreen();
      break;
    case '/create_case':
      builder = (_) => const CreateCaseScreen();
      break;
    case '/case_workspace':
      builder = (_) => const CaseWorkspaceScreen();
      break;
    case '/year_ephemeris':
      builder = (_) => const YearEphemerisScreen();
      break;
    case '/planetarium':
      builder = (_) => const PlanetariumScreen();
      break;
    case '/chart_view':
      builder = (_) => const ChartViewScreen();
      break;
    case '/zr_view':
      builder = (_) => const ZRViewScreen();
      break;
    case '/dasha_view':
      builder = (_) => const DashaViewScreen();
      break;
    case '/progressions':
      builder = (_) => const ProgressionsScreen();
      break;
    case '/acg_view':
      builder = (_) => const ACGViewScreen();
      break;
    case '/lunations_view':
      builder = (_) => const LunationsViewScreen();
      break;
    case '/multi_wheel':
      builder = (_) => const MultiWheelWorkspaceScreen();
      break;
    case '/circles':
      builder = (_) => const CirclesScreen();
      break;
    case '/synastry':
      builder = (_) => const SynastryScreen();
      break;
    case '/sky_calendar':
      builder = (_) => const SkyCalendarScreen();
      break;
    case '/almanac':
      final args = settings.arguments is Map ? settings.arguments as Map : const {};
      builder = (_) => AlmanacScreen(
            initialDate: DateTime.tryParse('${args['date'] ?? ''}'),
            initialJob: args['job'] as String?,
          );
    case '/stargazing':
      builder = (_) => const StargazingScreen();
      break;
    case '/chart_colors':
      builder = (_) => const ChartColorsScreen();
      break;
    case '/pattern_search':
      builder = (_) => const PatternSearchScreen();
      break;
    case '/sidereal_observatory':
      builder = (_) => const SiderealObservatoryScreen();
      break;
    case '/appearance':
      builder = (_) => const AppearanceAndAccessibilityScreen();
      break;
    case '/backup':
    case '/backup_sync':
      builder = (_) => const BackupAndSyncScreen();
      break;
    case '/lan_sync':
      builder = (_) => const LanSyncScreen();
      break;
    case '/developer_console':
      builder = (_) => const AphelionConsoleScreen();
      break;
    case '/script_guide':
      builder = (_) => const ScriptGuideScreen();
      break;
    case '/keyboard_shortcuts':
      builder = (_) => const KeyboardShortcutsScreen();
      break;
    case '/link':
      builder = (_) => const LinkSettingsScreen();
      break;
    case '/timeline':
      builder = (_) => const TimeScrubberScreen();
      break;
    case '/knowledgebase':
      builder = (_) => const KnowledgebaseScreen();
      break;
    case '/library':
      builder = (_) => const ResourceLibraryScreen();
      break;
    case '/chart_defaults':
      builder = (_) => const ChartDefaultsScreen();
      break;
    case '/tabbed_charts':
      builder = (_) => const TabbedChartWorkspaceScreen();
      break;
    case '/mass_import':
      builder = (_) => const MassImportScreen();
      break;
    case '/notifications':
      builder = (_) => const NotificationsScreen();
      break;
    case '/media_studio':
      builder = (_) => const MediaStudioScreen();
      break;
    case '/audio_studio':
      builder = (_) => const AudioStudioScreen();
      break;
    case '/desktop_widgets':
      builder = (_) => const DesktopWidgetsScreen();
      break;
    case '/wheel_widget':
      builder = (_) => const ChartWheelWidgetScreen();
      break;
    case '/widget_studio':
      builder = (_) => const WidgetStudioScreen();
      break;
    case '/content_studio':
      builder = (_) => const ContentStudioScreen();
      break;
    case '/sticker_studio':
      builder = (_) => const StickerStudioScreen();
      break;
    case '/motion_studio':
      builder = (_) => const MotionStudioScreen();
      break;
    case '/observatory':
      builder = (_) => const AdvancedAnalysisHubScreen();
      break;
    case '/':
    default:
      builder = (_) => const DashboardScreen();
      break;
  }
  return MaterialPageRoute<dynamic>(
    settings: settings,
    builder: builder,
  );
}

bool _parabolaLicensesRegistered = false;

void _registerParabolaLicenses() {
  if (_parabolaLicensesRegistered) return;
  _parabolaLicensesRegistered = true;
  LicenseRegistry.addLicense(() async* {
    yield const LicenseEntryWithLineBreaks(
      <String>['PARABOLA'],
      'PARABOLA — Free, Open-Source Astrological Research Suite\n'
      'License: Apache License, Version 2.0 (Apache-2.0).\n\n'
      'Notice:\n'
      'Includes Laminar One engine, apheliond intent bus, Rust CLI, and Flutter UI.\n'
      'Full notices are in repository root LICENSE, NOTICE, and THIRD_PARTY_NOTICES.md.',
    );
    yield const LicenseEntryWithLineBreaks(
      <String>['Laminar One (Ephemeris Engine)'],
      'Laminar One Astrological Computation Kernel\n'
      'Pure-Rust astronomical and astrological engine using published IAU standards,\n'
      'patent-free PARABOLA-CZ-01 ("Laminar-CZ") ephemeris compression, NASA/JPL DE441/SB441\n'
      'ephemerides, and NASA/JPL NAIF CODES AST300 asteroid ephemerides.\n'
      'Licensed under Apache License, Version 2.0 (Apache-2.0). Per-module provenance,\n'
      'including modules awaiting independent clean-room review, is listed in NOTICE.',
    );
    yield const LicenseEntryWithLineBreaks(
      <String>['NASA / JPL NAIF Ephemerides (DE440, DE441, SB441, AST300)'],
      'Solar System Ephemerides DE440, DE441, SB441, and Small-Body Ephemeris AST300\n'
      '(codes_300ast_20100725.bsp — Boris V. Semenov / NAIF & Jim Baer CODES/BC405.2).\n'
      'Prepared by NASA Jet Propulsion Laboratory (JPL) / Navigation and Ancillary Information Facility (NAIF).\n'
      'U.S. Federal Government Work — Public Domain (17 U.S.C. § 105).',
    );
    yield const LicenseEntryWithLineBreaks(
      <String>['GeoNames Gazetteer (cities500)'],
      'World cities and geographical coordinates derived from GeoNames (https://www.geonames.org).\n'
      'Licensed under Creative Commons Attribution 4.0 International (CC BY 4.0).',
    );
    yield const LicenseEntryWithLineBreaks(
      <String>['Natural Earth Coastlines'],
      'Vector coastline geometry for 3D Astrocartography and planetary projections.\n'
      'Public Domain Dedication (CC0 1.0).',
    );
    var dejavuText =
        'Fonts are (c) Bitstream (Bitstream Vera Fonts License) and (c) Tavmjong Bah (Arev Fonts License). DejaVu changes are in public domain.';
    try {
      dejavuText = await rootBundle.loadString('assets/fonts/DEJAVU-LICENSE.txt');
    } catch (_) {}
    yield LicenseEntryWithLineBreaks(<String>['DejaVu Sans Fonts'], dejavuText);
    var interText = 'Inter 4.1, Copyright (c) 2016 The Inter Project Authors. '
        'SIL Open Font License 1.1.';
    try {
      interText = await rootBundle.loadString('assets/fonts/inter/OFL.txt');
    } catch (_) {}
    yield LicenseEntryWithLineBreaks(<String>['Inter (typeface)'], interText);
    var varelaText = 'Varela Round, Copyright 2023 The Varela Round Project '
        'Authors. SIL Open Font License 1.1.';
    try {
      varelaText =
          await rootBundle.loadString('assets/fonts/varela_round/OFL.txt');
    } catch (_) {}
    yield LicenseEntryWithLineBreaks(<String>['Varela Round (typeface)'], varelaText);
    var intelMonoText = 'Intel One Mono 1.5.0, Copyright 2023-2026 The Intel One '
        'Mono Project Authors. SIL Open Font License 1.1.';
    try {
      intelMonoText =
          await rootBundle.loadString('assets/fonts/intel_one_mono/OFL.txt');
    } catch (_) {}
    yield LicenseEntryWithLineBreaks(
        <String>['Intel One Mono (typeface)'], intelMonoText);
    yield const LicenseEntryWithLineBreaks(
      <String>['Mononoki Nerd Font'],
      'Mononoki Nerd Font (fonts/MononokiNerdFont-Regular.ttf)\n'
      'Copyright (c) 2015-2023 Matthias Tellen; Nerd Fonts 3.4.0 patch set (Ryan L McIntyre).\n'
      'Licensed under SIL Open Font License, Version 1.1 (OFL-1.1). See MONONOKI-OFL-LICENSE.txt.',
    );
    yield const LicenseEntryWithLineBreaks(
      <String>['Jupiter image (PIA22946)'],
      'Enhanced image by Kevin M. Gill, licensed under Creative Commons Attribution (CC BY),\n'
      'based on images provided courtesy of NASA/JPL-Caltech/SwRI/MSSS. Resized for this app.',
    );
    var twemojiText = 'Creative Commons Attribution 4.0 International (CC-BY 4.0).';
    try {
      twemojiText = await rootBundle.loadString('assets/twemoji/LICENSE-GRAPHICS.txt');
    } catch (_) {}
    yield LicenseEntryWithLineBreaks(
      <String>['Twemoji'],
      'Emoji artwork: Twemoji v15.1.0, Copyright 2019 Twitter, Inc and other contributors;\n'
      'Copyright 2024 jdecked and contributors. https://github.com/jdecked/twemoji\n'
      'Licensed under CC-BY 4.0. Used unmodified.\n\n$twemojiText',
    );
    yield const LicenseEntryWithLineBreaks(
      <String>['Icons8 (icons8.com)'],
      'Sunrise and sunset chart glyphs: Icons8, https://icons8.com\n'
      'Used under the Icons8 Free License (https://icons8.com/license), which permits\n'
      'personal and commercial use with attribution. PARABOLA credits Icons8 here and\n'
      'in THIRD_PARTY_NOTICES.md; the glyphs are bundled at assets/glyphs/.',
    );
    // Full legal texts bundled from flutter_ui/assets/licenses/ (generated by
    // scripts/gen_third_party_licenses.py): Apache-2.0, NOTICE, and the
    // licenses of every statically linked Rust crate and ZXing.
    for (final (packages, asset) in const <(List<String>, String)>[
      (<String>['PARABOLA'], 'assets/licenses/LICENSE'),
      (<String>['PARABOLA'], 'assets/licenses/NOTICE'),
      (<String>['Mononoki Nerd Font'], 'assets/licenses/MONONOKI-OFL-LICENSE.txt'),
      (<String>['Rust crates & Android libraries'], 'assets/licenses/THIRD_PARTY_LICENSES.txt'),
    ]) {
      try {
        yield LicenseEntryWithLineBreaks(packages, await rootBundle.loadString(asset));
      } catch (_) {}
    }
  });
}

void main([List<String> args = const []]) {
  WidgetsFlutterBinding.ensureInitialized();
  _registerParabolaLicenses();
  LiquidGlassSurface.warmUp();
  unawaited(GlyphAssetCache.instance.preloadBundled());
  // Desktop chart widget: its own process showing only the live wheel.
  final desktopWidgetId = DesktopWidgetHost.widgetIdFromArgs(args);
  if (desktopWidgetId != null) {
    unawaited(runDesktopChartWidget(desktopWidgetId));
    return;
  }
  if (args.contains('--parabola-media-worker') ||
      Platform.environment['PARABOLA_MEDIA_WORKER'] == '1') {
    runMediaProductionWorker(args);
    return;
  }
  // Keeps recent errors (and any from a crashed last run) for bug reports.
  ReportDiagnostics.instance.install();
  ParabolaPlatformService.instance.ingestStartupCliArgs(args);
  // Assistant links and notification taps must survive vault lock and any
  // startup route; the router queues them until a screen can handle them.
  IncomingLinkRouter.instance.start();
  unawaited(ParabolaPlatformService.instance.refreshPlatformCapabilities());
  // The local API, if the user turned it on (it listens on 127.0.0.1 only).
  if (ParabolaBridge.isAvailable) {
    try {
      ParabolaBridge().dispatchIntent({'Link': {'action': 'start', 'args': {}}});
    } catch (_) {}
  }
  runApp(const ParabolaApp());
  GamepadService.instance.start();
}

@pragma('vm:entry-point')
void externalDisplayMain() {
  WidgetsFlutterBinding.ensureInitialized();
  isCastStage = true;
  LiquidGlassSurface.warmUp();
  unawaited(GlyphAssetCache.instance.preloadBundled());
  IncomingLinkRouter.instance.start();
  runApp(const ParabolaApp());
}

class ParabolaApp extends StatefulWidget {
  final Future<VaultSecurityStatus> Function({
    String? passphrase,
    String? platformKeyB64,
  })? vaultUnlockOverrideForTest;
  final bool skipInitialVaultRefreshForTest;

  const ParabolaApp({
    super.key,
    this.vaultUnlockOverrideForTest,
    this.skipInitialVaultRefreshForTest = false,
  });

  @override
  State<ParabolaApp> createState() => _ParabolaAppState();
}

class _ParabolaAppState extends State<ParabolaApp>
    with WidgetsBindingObserver {
  final Map<String, GlobalKey<NavigatorState>> _navKeys = {};
  final Map<String, StageRouteObserver> _routeObservers = {};
  String _activeAppKey = '';
  StreamSubscription<Map<String, dynamic>>? _remoteOpenSub;
  SemanticsHandle? _semanticsHandle;
  DateTime? _backgroundedAtUtc;

  @override
  void initState() {
    super.initState();
    _registerParabolaLicenses();
    WidgetsBinding.instance.addObserver(this);
    final secStatus = widget.skipInitialVaultRefreshForTest
        ? VaultSecurityController.instance.status
        : VaultSecurityController.instance.refreshStatus();
    if (!secStatus.vaultEncrypted || secStatus.unlocked) {
      AppThemeController.instance.ensureInitializedFromRust();
    }
    // The copy on the TV only shows things; the phone's own copy runs these.
    if (!isCastStage && !VaultSecurityController.instance.isLocked) {
      NotificationBusService.instance.start();
      LanSyncService.instance.maybeAutoStartOnDesktop();
      LanSyncService.instance.configureAutoReconnect(
        enabled: AppThemeController.instance
            .workspacePreferences.autoReconnectPairedDevices,
      );
    }
    _remoteOpenSub =
        LanSyncService.instance.remoteOpenEvents.listen(_handleRemoteOpenEvent);
    AppThemeController.instance.addListener(_syncSemanticsHandle);
    _syncSemanticsHandle();
  }

  void _handleRemoteOpenEvent(Map<String, dynamic> event) {
    if (VaultSecurityController.instance.isLocked) return;
    final nav = _navKeys[_activeAppKey]?.currentState;
    if (nav == null) return;
    final caseId = event['caseId'] as String?;
    final chartId = event['chartId'] as String?;
    final calcId = event['calcId'] as String?;
    if (caseId == null || caseId.isEmpty) return;

    if (calcId != null && calcId.isNotEmpty) {
      nav.pushNamed(
        '/case_workspace',
        arguments: {
          'caseId': caseId,
          'initialTab': 'calculations',
          'focusCalculationId': calcId,
        },
      );
    } else if (chartId != null && chartId.isNotEmpty) {
      nav.pushNamed(
        '/chart_view',
        arguments: {
          'caseId': caseId,
          'chartId': chartId,
        },
      );
    } else {
      nav.pushNamed('/case_workspace', arguments: {'caseId': caseId});
    }
  }

  void _syncSemanticsHandle() {
    final active = AppThemeController.instance.accessibility.screenReaderOptimized;
    if (active && _semanticsHandle == null) {
      _semanticsHandle = SemanticsBinding.instance.ensureSemantics();
    } else if (!active && _semanticsHandle != null) {
      _semanticsHandle?.dispose();
      _semanticsHandle = null;
    }
  }

  void _handleVaultUnlocked(VaultSecurityStatus unlockedStatus) {
    AppThemeController.instance.syncFromRust();
    VaultSecurityController.instance.setStatus(unlockedStatus);
    if (isCastStage) return;
    NotificationBusService.instance.start();
    NotificationBusService.instance.evaluateNow();
    LanSyncService.instance.maybeAutoStartOnDesktop();
    LanSyncService.instance.configureAutoReconnect(
      enabled: AppThemeController.instance
          .workspacePreferences.autoReconnectPairedDevices,
    );
  }

  @override
  void didChangeAccessibilityFeatures() {
    // High visibility on "System" follows the OS contrast setting live.
    AppThemeController.instance.systemAccessibilityChanged();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (isCastStage) return;
    final sec = VaultSecurityController.instance.status;
    // Coming back from system settings (or after a long background stint):
    // re-check, so newly allowed notifications and alerts that came due while
    // the app was away are posted now rather than at the next hourly tick.
    if (state == AppLifecycleState.resumed &&
        NotificationBusService.instance.isStarted &&
        (!sec.vaultEncrypted || sec.unlocked)) {
      unawaited(NotificationBusService.instance.evaluateNow());
    }
    if (!sec.vaultEncrypted) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _backgroundedAtUtc ??= DateTime.now().toUtc();
    } else if (state == AppLifecycleState.resumed) {
      final since = _backgroundedAtUtc;
      _backgroundedAtUtc = null;
      if (since != null && sec.unlocked && sec.autoLockMinutes > 0) {
        final elapsed = DateTime.now().toUtc().difference(since);
        if (elapsed >= Duration(minutes: sec.autoLockMinutes)) {
          NotificationBusService.instance.stop();
          NotificationBusService.instance.clearCachedState();
          VaultSecurityController.instance.lockVaultNow();
        }
      }
    }
  }

  @override
  void dispose() {
    _remoteOpenSub?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    AppThemeController.instance.removeListener(_syncSemanticsHandle);
    _semanticsHandle?.dispose();
    _semanticsHandle = null;
    NotificationBusService.instance.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        AppThemeController.instance,
        VaultSecurityController.instance,
      ]),
      builder: (context, _) {
        final vaultLocked = VaultSecurityController.instance.isLocked;
        final a11y = AppThemeController.instance.accessibility;
        final winSpec = ParabolaPlatformService.instance.startupWindowSpec;
        final multiTab = !isCastStage && AppThemeController.instance.multiTabEnabled;
        final customWindowTitle = winSpec?.title?.trim();
        final appTitle =
            (customWindowTitle != null && customWindowTitle.isNotEmpty)
                ? '$customWindowTitle — Parabola'
                : 'Parabola Cases';
        final hasCustomInitialRoute = !multiTab &&
            winSpec != null &&
            winSpec.route != null &&
            winSpec.route!.trim().isNotEmpty &&
            winSpec.route!.trim() != '/';
        final appKeyStr =
            'parabola_app_${vaultLocked ? 'locked' : (multiTab ? 'tabs' : 'single')}_${winSpec?.route ?? ''}_${winSpec?.title ?? ''}';
        _activeAppKey = appKeyStr;
        final navKey = _navKeys.putIfAbsent(
          appKeyStr,
          () => GlobalKey<NavigatorState>(),
        );
        return MaterialApp(
          navigatorKey: navKey,
          key: ValueKey(appKeyStr),
          navigatorObservers: [
            _routeObservers.putIfAbsent(
              appKeyStr,
              () => StageRouteObserver(isCastStage ? null : StageFollow.instance.routesChanged),
            ),
          ],
          title: appTitle,
          theme: AppTheme.themeData,
          scrollBehavior: const ParabolaScrollBehavior(),
          locale: AppThemeController.instance.activeLocale,
          supportedLocales: kParabolaSupportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          builder: (context, child) {
            final base = child ?? const SizedBox.shrink();
            // MaterialApp.builder sits above the Navigator's Overlay, so the
            // cast shell (whose remote controls carry tooltips) gets its own.
            Widget wrapped = vaultLocked
                ? base
                : Overlay.wrap(
                    // Every piece of text can be selected and copied: information
                    // should be usable, not just viewable.
                    child: SelectionArea(
                      child: AppShortcuts(
                          navigatorKey: navKey,
                          child: SessionShell(
                              navigatorKey: navKey,
                              child: ParabolaCastShell(child: base))),
                    ));
            if ((a11y.largeTextScale - 1.0).abs() > 0.01) {
              // On top of the phone's own text size, never instead of it.
              final mq = MediaQuery.of(context);
              wrapped = MediaQuery(
                data: mq.copyWith(
                  textScaler: ScaledTextScaler(
                      mq.textScaler, a11y.largeTextScale),
                ),
                child: wrapped,
              );
            }
            if (isCastStage) wrapped = CastStageHost(navigatorKey: navKey, child: wrapped);
            return DisplayScale(scale: a11y.displayScale, child: wrapped);
          },
          home: vaultLocked
              ? VaultLockGate(
                  status: VaultSecurityController.instance.status,
                  unlockOverrideForTest: widget.vaultUnlockOverrideForTest,
                  onUnlocked: _handleVaultUnlocked,
                )
              : multiTab
                  ? const ParabolaWorkspaceShell(
                      onGenerateRoute: buildParabolaRoute,
                    )
                  : null,
          initialRoute:
              (vaultLocked || multiTab || hasCustomInitialRoute) ? null : '/',
          onGenerateInitialRoutes: (!vaultLocked && hasCustomInitialRoute)
              ? (_) {
                  final initialRoute = buildParabolaRoute(
                    RouteSettings(
                      name: winSpec.route!.trim(),
                      arguments: winSpec.args,
                    ),
                  );
                  return [
                    ?initialRoute,
                  ];
                }
              : null,
          onGenerateRoute: buildParabolaRoute,
        );
      },
    );
  }
}
