import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/main.dart';
import 'package:flutter_ui/screens/backup_sync_screen.dart';
import 'package:flutter_ui/screens/case_workspace_screen.dart';
import 'package:flutter_ui/screens/create_case_screen.dart';
import 'package:flutter_ui/screens/notifications_screen.dart';
import 'package:flutter_ui/services/cloud_backup_service.dart';
import 'package:flutter_ui/services/notification_bus_service.dart';
import 'package:flutter_ui/services/platform_service.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/widgets/vault_lock_gate.dart';
import 'package:flutter_ui/widgets/vault_security_dialogs.dart';
import 'package:flutter_ui/icons/parabola_icons.dart';

void main() {
  group('Vault Encryption, Notification Bus, Client Alerts & Contacts', () {
    setUp(() {
      AppThemeController.instance.resetForTest();
      CloudBackupService.instance.resetForTest();
      ParabolaPlatformService.instance.resetTestOverrides();
      NotificationBusService.instance.stop();
      NotificationBusService.instance.clearCachedState();
    });

    tearDown(() {
      NotificationBusService.instance.stop();
      NotificationBusService.instance.clearCachedState();
      ParabolaPlatformService.instance.resetTestOverrides();
      CloudBackupService.instance.resetForTest();
      AppThemeController.instance.resetForTest();
    });

    testWidgets(
      'VaultLockGate supports platform screen lock & custom passphrase unlock',
      (WidgetTester tester) async {
        const lockedBoth = VaultSecurityStatus(
          vaultEncrypted: true,
          unlocked: false,
          authMode: 'platform_and_passphrase',
          platformKeyAlias: 'test_alias',
          hasPlatformUnlock: true,
          hasPassphraseUnlock: true,
          autoLockMinutes: 15,
        );

        VaultSecurityStatus? unlockedResult;
        ParabolaPlatformService.instance.authenticatePlatformKeyOverrideForTest =
            ({required String keyId, required String reason}) async {
          expect(keyId, 'test_alias');
          return 'mock_platform_key_32b';
        };

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData,
            home: VaultLockGate(
              status: lockedBoth,
              unlockOverrideForTest: ({passphrase, platformKeyB64}) async {
                if (passphrase == 'wrong') {
                  throw StateError('Incorrect passphrase');
                }
                if (platformKeyB64 == 'mock_platform_key_32b' ||
                    passphrase == 'open-sesame') {
                  return const VaultSecurityStatus(
                    vaultEncrypted: true,
                    unlocked: true,
                    authMode: 'platform_and_passphrase',
                    hasPlatformUnlock: true,
                    hasPassphraseUnlock: true,
                  );
                }
                throw StateError('Authentication failed');
              },
              onUnlocked: (st) => unlockedResult = st,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('PARABOLA Vault Locked'), findsOneWidget);
        expect(find.byKey(const Key('vault_gate_platform_unlock_btn')),
            findsOneWidget);
        expect(find.byKey(const Key('vault_gate_passphrase_field')),
            findsOneWidget);

        // Wrong passphrase shows inline error
        await tester.enterText(
          find.byKey(const Key('vault_gate_passphrase_field')),
          'wrong',
        );
        await tester.tap(
          find.byKey(const Key('vault_gate_passphrase_unlock_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('vault_gate_error_text')), findsOneWidget);
        expect(find.textContaining('Incorrect passphrase'), findsOneWidget);
        expect(unlockedResult, isNull);

        // Biometric / Screen Lock button unlocks cleanly
        await tester.tap(
          find.byKey(const Key('vault_gate_platform_unlock_btn')),
        );
        await tester.pumpAndSettle();
        expect(unlockedResult?.unlocked, isTrue);
      },
    );

    testWidgets(
      'NotificationBus auto-monitors investigator (personal copy), requires opt-in for clients (check-in prompt), and NotificationsScreen renders controls',
      (WidgetTester tester) async {
        if (!ParabolaBridge.isAvailable) return;

        final vaultRoot =
            ParabolaBridge().getBackupStatus()?['vaultRoot'] as String?;
        final prefBackup = <String, String?>{};
        if (vaultRoot != null) {
          for (final fn in const [
            'investigator_profile.json',
            'notification_bus.json',
            'notification_state.json',
            'ui_preferences.json',
          ]) {
            final f = File('$vaultRoot/$fn');
            prefBackup[fn] = f.existsSync() ? f.readAsStringSync() : null;
          }
        }
        final createdIds = <String>[];
        addTearDown(() {
          for (final cid in createdIds) {
            try {
              ParabolaBridge().deleteCase(cid);
              for (final tr in ParabolaBridge().listTrash()) {
                if (tr['caseId'] == cid) {
                  final tid = tr['trashId'] as String?;
                  if (tid != null) ParabolaBridge().purgeTrashItem(tid);
                }
              }
            } catch (_) {}
          }
          if (vaultRoot != null) {
            for (final e in prefBackup.entries) {
              final f = File('$vaultRoot/${e.key}');
              if (e.value == null) {
                if (f.existsSync()) f.deleteSync();
              } else {
                f.writeAsStringSync(e.value!);
              }
            }
          }
        });

        // Create Self chart (Taurus rising -> Libra is 6th house)
        final selfCase = ParabolaBridge().createCase(
          title: 'Self Test Chart',
          category: 'person',
          initialChart: {
            'label': 'Self',
            'role': 'natal',
            'subjectDesignation': 'self',
            'year': 1990,
            'month': 5,
            'day': 12,
            'timeType': 'EXACT',
            'timeStr': '05:15:00',
            'locationName': 'London, United Kingdom',
            'lat': 51.5074,
            'lon': -0.1278,
            'hsys': 'W',
          },
        );
        expect(selfCase, isNotNull);
        final selfCid = selfCase!['id'] as String;
        createdIds.add(selfCid);
        final selfChid =
            ((selfCase['charts'] as List).first as Map)['id'] as String;

        ParabolaBridge().dispatchIntent({
          'SetInvestigatorProfile': {
            'profile': {
              'displayName': 'Self',
              'caseId': selfCid,
              'chartId': selfChid,
              'promptCompleted': true,
            }
          }
        });

        // Create Client chart ("Morgan", born 1997-04-15 -> Saturn Return ~May 31, 2026)
        final clientCase = ParabolaBridge().createCase(
          title: 'Morgan Client Test',
          category: 'person',
          initialChart: {
            'label': 'Morgan',
            'role': 'natal',
            'subjectDesignation': 'client',
            'alertsOptIn': false,
            'year': 1997,
            'month': 4,
            'day': 15,
            'timeType': 'EXACT',
            'timeStr': '12:00:00',
            'locationName': 'London, United Kingdom',
            'lat': 51.5074,
            'lon': -0.1278,
            'hsys': 'W',
          },
        );
        expect(clientCase, isNotNull);
        final clientCid = clientCase!['id'] as String;
        createdIds.add(clientCid);
        final clientChid =
            ((clientCase['charts'] as List).first as Map)['id'] as String;
        final curPrefs = ParabolaBridge().getNotificationPreferences();
        final clientKey = '$clientCid:$clientChid';
        if (curPrefs.perChartOverrides.containsKey(clientKey)) {
          final cleaned = Map<String, ChartNotificationOverride>.from(
            curPrefs.perChartOverrides,
          )..remove(clientKey);
          ParabolaBridge().updateNotificationPreferences(
            curPrefs.copyWith(perChartOverrides: cleaned),
          );
        }

        final dispatched = <String>[];
        ParabolaPlatformService.instance.dispatchNotificationOverride = ({
          required String title,
          required String body,
          String? deepLinkUri,
        }) async {
          dispatched.add('$title::$body');
          return true;
        };

        // Evaluate April 2, 2026 (Full Moon in Libra)
        final apr2Jd = ParabolaBridge()
                .resolveLocalDateTime(
                  year: 2026,
                  month: 4,
                  day: 2,
                  hour: 0,
                  minute: 0,
                  second: 0,
                  locationName: 'London, United Kingdom',
                )
                ?.jdUt ??
            2461132.5;
        final snap1 = await NotificationBusService.instance.evaluateNow(
          referenceJdUt: apr2Jd,
          dispatchOsAlerts: true,
        );
        expect(snap1, isNotNull);

        // Investigator gets automatic Libra 6th-house Full Moon copy
        final fm = snap1!.alerts.firstWhere(
          (a) =>
              a.chartId == selfChid &&
              a.category == 'lunation' &&
              a.signName == 'Libra',
        );
        expect(fm.audience, 'personal');
        expect(fm.houseNumber, 6);
        expect(fm.body, contains('sixth house (Libra)'));
        expect(fm.body, contains('drink enough water'));
        // Unsubscribed client receives ZERO alerts
        expect(snap1.alerts.where((a) => a.chartId == clientChid), isEmpty);
        expect(dispatched, isNotEmpty);

        // Opt-in client and evaluate May 22, 2026 (upcoming Saturn Return)
        await NotificationBusService.instance.setChartSubscription(
          caseId: clientCid,
          chartId: clientChid,
          enabled: true,
          leadDays: 14,
        );
        final may22Jd = ParabolaBridge()
                .resolveLocalDateTime(
                  year: 2026,
                  month: 5,
                  day: 22,
                  hour: 0,
                  minute: 0,
                  second: 0,
                  locationName: 'London, United Kingdom',
                )
                ?.jdUt ??
            2461182.5;
        final snap2 = await NotificationBusService.instance.evaluateNow(
          referenceJdUt: may22Jd,
          dispatchOsAlerts: false,
        );
        final satRet = snap2!.alerts.firstWhere(
          (a) =>
              a.chartId == clientChid &&
              a.category == 'lifecycle_return' &&
              a.title.contains('Saturn Return'),
        );
        expect(satRet.audience, 'client');
        expect(satRet.body, "Morgan's Saturn Return is coming up; check in?");

        // Render NotificationsScreen UI & check tabs/controls
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData,
            home: const NotificationsScreen(),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Notification Bus & Client Alerts'), findsOneWidget);
      },
    );

    testWidgets(
      'CreateCaseScreen & CaseWorkspaceScreen expose Client designation, Contact & Address fields, OS Contact hooks, and vCard roundtrip',
      (WidgetTester tester) async {
        ParabolaPlatformService.instance.contactsCapabilitiesOverrideForTest =
            () async => const ContactsCapabilities(
                  supported: true,
                  canImport: true,
                  canExport: true,
                  supportsVCardFallback: true,
                );
        ParabolaPlatformService.instance.pickSystemContactOverrideForTest =
            () async => {
                  'fullName': 'Elena Vance',
                  'phone': '+1-555-0199',
                  'email': 'elena@example.org',
                  'streetAddress': '742 Evergreen Terrace',
                  'city': 'Portland',
                  'region': 'OR',
                  'postalCode': '97205',
                  'country': 'USA',
                };

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData,
            home: const CreateCaseScreen(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('designation_chip_client')), findsOneWidget);
        expect(find.byKey(const Key('create_chart_alerts_switch')),
            findsOneWidget);
        expect(find.byKey(const Key('create_contact_expansion')),
            findsOneWidget);

        await tester.ensureVisible(
          find.byKey(const Key('create_contact_expansion')),
        );
        await tester.tap(find.byKey(const Key('create_contact_expansion')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('create_import_os_contact_btn')),
            findsOneWidget);
        await tester.ensureVisible(
          find.byKey(const Key('create_import_os_contact_btn')),
        );
        await tester.tap(find.byKey(const Key('create_import_os_contact_btn')));
        await tester.pumpAndSettle();

        expect(find.text('Elena Vance'), findsWidgets);
        expect(find.text('+1-555-0199'), findsOneWidget);
        expect(find.text('elena@example.org'), findsOneWidget);

        if (!ParabolaBridge.isAvailable) return;

        final createdIds = <String>[];
        addTearDown(() {
          for (final cid in createdIds) {
            try {
              ParabolaBridge().deleteCase(cid);
              for (final tr in ParabolaBridge().listTrash()) {
                if (tr['caseId'] == cid) {
                  final tid = tr['trashId'] as String?;
                  if (tid != null) ParabolaBridge().purgeTrashItem(tid);
                }
              }
            } catch (_) {}
          }
        });

        final vcfIn = '''BEGIN:VCARD
VERSION:3.0
FN:Dr. Julian Reed
TEL;TYPE=CELL:+1-555-0144
EMAIL:julian@example.net
ADR;TYPE=HOME:;;10 Downing St;London;;SW1A 2AA;UK
BDAY:1985-08-19
END:VCARD
''';
        final imported = ParabolaBridge().importContactsVcf(
          vcfRaw: vcfIn,
          defaultDesignation: 'client',
        );
        expect(imported, hasLength(1));
        final impCase = imported.first;
        final impCid = impCase['id'] as String;
        createdIds.add(impCid);
        final impChart = (impCase['charts'] as List).first as Map<String, dynamic>;
        expect(impChart['subjectDesignation'], 'client');
        expect((impChart['contactInfo'] as Map)['email'], 'julian@example.net');

        final exportedVcf = ParabolaBridge().exportChartVCard(
          caseId: impCid,
          chartId: impChart['id'] as String,
        );
        expect(exportedVcf, contains('BEGIN:VCARD'));
        expect(exportedVcf, contains('julian@example.net'));

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData,
            home: CaseWorkspaceScreen(initialCase: impCase),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('CLIENT'), findsWidgets);
        expect(find.textContaining('julian@example.net'), findsOneWidget);
      },
    );

    testWidgets(
      'BackupAndSyncScreen renders Vault Security & Selective Encrypted Backup controls and verifies encrypted restore',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData,
            home: const BackupAndSyncScreen(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('vault_security_card')), findsOneWidget);
        expect(
          find.byKey(const Key('backup_encryption_scope_card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('enable_vault_encryption_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('backup_encrypt_archive_switch')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('backup_selective_scope_switch')),
          findsOneWidget,
        );

        if (!ParabolaBridge.isAvailable) return;

        final tmpDir =
            Directory.systemTemp.createTempSync('parabola_enc_bak_test_');
        final createdIds = <String>[];
        addTearDown(() {
          for (final cid in createdIds) {
            try {
              ParabolaBridge().deleteCase(cid);
              for (final tr in ParabolaBridge().listTrash()) {
                if (tr['caseId'] == cid) {
                  final tid = tr['trashId'] as String?;
                  if (tid != null) ParabolaBridge().purgeTrashItem(tid);
                }
              }
            } catch (_) {}
          }
          if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
        });

        final c1 = ParabolaBridge().createCase(
          title: 'Secret Client Dossier',
          category: 'person',
        )!;
        final c2 = ParabolaBridge().createCase(
          title: 'Excluded General Case',
          category: 'event',
        )!;
        final cid1 = c1['id'] as String;
        final cid2 = c2['id'] as String;
        createdIds.addAll([cid1, cid2]);

        final outBak = '${tmpDir.path}/selective_secret.parabola-backup';
        final summary = ParabolaBridge().createVaultBackup(
          outputPath: outBak,
          label: 'Selective Encrypted Test',
          encrypt: true,
          passphrase: 'correct-horse-battery',
          keyHint: 'Four random words',
          caseIds: [cid1],
          includePreferences: false,
        );
        expect(summary, isNotNull);
        expect(summary!['encrypted'], isTrue);
        expect(summary['selective'], isTrue);

        // Plaintext leakage check
        final rawText = File(outBak).readAsStringSync();
        expect(rawText.contains('Secret Client Dossier'), isFalse);

        // Locked inspection without passphrase
        final lockedInspect = ParabolaBridge().inspectVaultBackup(outBak);
        expect(lockedInspect?['locked'], isTrue);
        expect(lockedInspect?['caseTitles'], isEmpty);

        // Wrong passphrase throws
        expect(
          () => ParabolaBridge().inspectVaultBackup(outBak, passphrase: 'nope'),
          throwsStateError,
        );

        // Correct passphrase unlocks & sees only selective case
        final okInspect = ParabolaBridge().inspectVaultBackup(
          outBak,
          passphrase: 'correct-horse-battery',
        );
        expect(okInspect?['locked'], isFalse);
        expect(okInspect?['caseTitles'], ['Secret Client Dossier']);
      },
    );

    testWidgets(
      'ParabolaApp locked state mounts real Overlay for Tooltip/TextField and transitions cleanly to unlocked app',
      (WidgetTester tester) async {
        addTearDown(() {
          VaultSecurityController.instance.setStatus(
            const VaultSecurityStatus(vaultEncrypted: false, unlocked: true),
          );
          if (ParabolaBridge.isAvailable) {
            VaultSecurityController.instance.refreshStatus();
          }
        });

        VaultSecurityController.instance.setStatus(
          const VaultSecurityStatus(
            vaultEncrypted: true,
            unlocked: false,
            authMode: 'platform_and_passphrase',
            platformKeyAlias: 'legacy_alias',
            hasPlatformUnlock: true,
            hasPassphraseUnlock: true,
            autoLockMinutes: 15,
          ),
        );

        await tester.pumpWidget(
          ParabolaApp(
            skipInitialVaultRefreshForTest: true,
            vaultUnlockOverrideForTest: ({passphrase, platformKeyB64}) async {
              if (passphrase == 'linux-overlay-pass') {
                return const VaultSecurityStatus(
                  vaultEncrypted: true,
                  unlocked: true,
                  authMode: 'platform_and_passphrase',
                  hasPlatformUnlock: true,
                  hasPassphraseUnlock: true,
                );
              }
              throw StateError('Incorrect passphrase');
            },
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('PARABOLA Vault Locked'), findsOneWidget);
        // Linux desktops have no keyring, so they hide the platform unlock
        // button when a passphrase also exists; Apple hosts keep it. Assert the
        // running host's documented behaviour so this test means the same thing
        // on a developer Mac and on Linux CI.
        final linuxDesktop = !kIsWeb &&
            Platform.isLinux &&
            !ParabolaPlatformService.instance.hasPlatformKeyTestOverride;
        expect(
          find.byKey(const Key('vault_gate_platform_unlock_btn')),
          linuxDesktop ? findsNothing : findsOneWidget,
        );

        // Hover & tap visibility toggle Tooltip -> must never crash with No Overlay
        final eyeIcon = find.byIcon(PIcons.visibility_outlined);
        expect(eyeIcon, findsOneWidget);
        final mouse = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await mouse.addPointer(location: tester.getCenter(eyeIcon));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.tap(eyeIcon);
        await tester.pump(const Duration(milliseconds: 100));
        await mouse.removePointer();

        // Wrong passphrase -> inline error, stays locked
        await tester.enterText(
          find.byKey(const Key('vault_gate_passphrase_field')),
          'bad-pass',
        );
        await tester.tap(
          find.byKey(const Key('vault_gate_passphrase_unlock_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('vault_gate_error_text')), findsOneWidget);
        expect(find.text('PARABOLA Vault Locked'), findsOneWidget);

        // Correct passphrase -> transitions cleanly into Dashboard without Overlay/Navigator errors
        await tester.enterText(
          find.byKey(const Key('vault_gate_passphrase_field')),
          'linux-overlay-pass',
        );
        await tester.tap(
          find.byKey(const Key('vault_gate_passphrase_unlock_btn')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('PARABOLA Vault Locked'), findsNothing);
        final unlockedAppMounted =
            find.text('CURRENT SKY').evaluate().isNotEmpty ||
                find.byKey(const Key('workspace_tab_bar')).evaluate().isNotEmpty;
        expect(unlockedAppMounted, isTrue);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'BackupAndSyncScreen enforces Linux passphrase-only UI, safely animates enable/change/disable dialogs, and unlocks custom_passphrase selective items',
      (WidgetTester tester) async {
        const linuxPassphraseCaps = PlatformSecurityCapabilities(
          supported: false,
          isDeviceSecure: false,
          biometricAvailable: false,
          method: 'passphrase_only',
          label: 'Custom Passphrase',
        );
        ParabolaPlatformService.instance
                .platformSecurityCapabilitiesOverrideForTest =
            () async => linuxPassphraseCaps;

        if (ParabolaBridge.isAvailable) {
          final createdIds = <String>[];
          addTearDown(() {
            for (final cid in createdIds) {
              try {
                final cur = ParabolaBridge().getVaultSecurityStatus();
                for (final p in cur.protectedItems) {
                  if (p.caseId == cid) {
                    ParabolaBridge().decryptVaultItem(
                      scopeKind: p.scopeKind,
                      caseId: p.caseId,
                      itemId: p.itemId,
                      passphrase: 'item-secret-pass',
                    );
                  }
                }
                ParabolaBridge().deleteCase(cid);
                for (final tr in ParabolaBridge().listTrash()) {
                  if (tr['caseId'] == cid) {
                    final tid = tr['trashId'] as String?;
                    if (tid != null) ParabolaBridge().purgeTrashItem(tid);
                  }
                }
              } catch (_) {}
            }
            VaultSecurityController.instance.refreshStatus();
          });

          final selCase = ParabolaBridge().createCase(
            title: 'Selectively Locked Case',
            category: 'person',
          )!;
          final selCid = selCase['id'] as String;
          createdIds.add(selCid);

          ParabolaBridge().encryptVaultItem(
            scopeKind: 'case',
            caseId: selCid,
            passphrase: 'item-secret-pass',
            labelHint: 'Selectively Locked Case',
          );
          ParabolaBridge().lockVaultItem(scopeKind: 'case', caseId: selCid);
          VaultSecurityController.instance.refreshStatus();

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.themeData,
              home: const BackupAndSyncScreen(),
            ),
          );
          await tester.pumpAndSettle();

          // Unlock specific custom_passphrase item via unambiguously keyed button
          final itemUnlockBtn =
              find.byKey(Key('protected_item_btn_case:$selCid'));
          await tester.ensureVisible(itemUnlockBtn);
          await tester.tap(itemUnlockBtn);
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('unlock_item_dialog')), findsOneWidget);
          expect(
            find.byKey(const Key('unlock_item_platform_btn')),
            findsNothing,
          );
          await tester.enterText(
            find.byKey(const Key('unlock_item_passphrase_field')),
            'item-secret-pass',
          );
          await tester.tap(find.byKey(const Key('unlock_item_passphrase_btn')));
          await tester.pump(const Duration(milliseconds: 50));
          await tester.pump(const Duration(milliseconds: 50));
          await tester.pumpAndSettle();

          final afterItemUnlock = ParabolaBridge().getVaultSecurityStatus();
          expect(
            afterItemUnlock.findProtectedItem('case', selCid)?.unlocked,
            isTrue,
          );
        }

        // Exercise Enable / Change / Disable Vault Encryption StatefulWidget dialogs
        // with mid-transition frame pumps so no TextEditingController is disposed early.
        EnableVaultEncryptionResult? enableRes;
        ChangeVaultPassphraseResult? changeRes;
        ({String? passphrase})? disableRes;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData,
            home: Scaffold(
              body: Builder(
                builder: (ctx) => Column(
                  children: [
                    ElevatedButton(
                      key: const Key('open_enable_dlg_btn'),
                      onPressed: () async {
                        enableRes = await showEnableVaultEncryptionDialog(
                          ctx,
                          platSecCaps: linuxPassphraseCaps,
                        );
                      },
                      child: const Text('Enable'),
                    ),
                    ElevatedButton(
                      key: const Key('open_change_dlg_btn'),
                      onPressed: () async {
                        changeRes = await showChangeVaultPassphraseDialog(
                          ctx,
                          status: const VaultSecurityStatus(
                            vaultEncrypted: true,
                            unlocked: true,
                            authMode: 'platform_and_passphrase',
                            hasPlatformUnlock: true,
                            hasPassphraseUnlock: true,
                            autoLockMinutes: 10,
                          ),
                          platSecCaps: linuxPassphraseCaps,
                        );
                      },
                      child: const Text('Change'),
                    ),
                    ElevatedButton(
                      key: const Key('open_disable_dlg_btn'),
                      onPressed: () async {
                        disableRes = await showDisableVaultEncryptionDialog(
                          ctx,
                          status: const VaultSecurityStatus(
                            vaultEncrypted: true,
                            unlocked: true,
                            authMode: 'passphrase',
                            hasPassphraseUnlock: true,
                          ),
                          platSecCaps: linuxPassphraseCaps,
                        );
                      },
                      child: const Text('Disable'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Enable dialog: Linux passphrase-only + mismatch validation + clean exit
        await tester.tap(find.byKey(const Key('open_enable_dlg_btn')));
        await tester.pumpAndSettle();
        expect(find.text('Biometric / Lock Only'), findsNothing);
        expect(find.text('Both (Recommended)'), findsNothing);

        await tester.enterText(
          find.byKey(const Key('vault_enable_pass_field')),
          'custom-pass-99',
        );
        await tester.enterText(
          find.byKey(const Key('vault_enable_confirm_field')),
          'wrong-confirm',
        );
        await tester.tap(find.byKey(const Key('vault_enable_submit_btn')));
        await tester.pumpAndSettle();
        expect(find.textContaining('Passphrases do not match'), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('vault_enable_confirm_field')),
          'custom-pass-99',
        );
        await tester.tap(find.byKey(const Key('vault_enable_submit_btn')));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(enableRes?.mode, 'passphrase');
        expect(enableRes?.passphrase, 'custom-pass-99');

        // 2. Change dialog: odd autoLockMinutes=10 supported, clear legacy platform option works
        await tester.tap(find.byKey(const Key('open_change_dlg_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Remove legacy platform keyring unlock'));
        await tester.enterText(
          find.byKey(const Key('vault_change_pass_field')),
          'next-pass-100',
        );
        await tester.enterText(
          find.byKey(const Key('vault_change_confirm_field')),
          'next-pass-100',
        );
        await tester.tap(find.byKey(const Key('vault_change_submit_btn')));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(changeRes?.newPassphrase, 'next-pass-100');
        expect(changeRes?.clearPlatformLock, isTrue);

        // 3. Disable dialog: requires non-empty passphrase inline + clean exit animation
        await tester.tap(find.byKey(const Key('open_disable_dlg_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('vault_disable_submit_btn')));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Enter your Vault passphrase'),
          findsOneWidget,
        );

        await tester.enterText(
          find.byKey(const Key('vault_disable_pass_field')),
          'next-pass-100',
        );
        await tester.tap(find.byKey(const Key('vault_disable_submit_btn')));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(disableRes?.passphrase, 'next-pass-100');
      },
    );
  });
}
