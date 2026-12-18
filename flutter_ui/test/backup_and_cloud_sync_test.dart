import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/feature_gates.dart';
import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/main.dart';
import 'package:flutter_ui/screens/backup_sync_screen.dart';
import 'package:flutter_ui/services/cloud_backup_service.dart';
import 'package:flutter_ui/services/platform_service.dart';
import 'package:flutter_ui/theme.dart';

Future<void> _tapConfirmRestoreAndWait(WidgetTester tester, String cid) async {
  await tester.tap(find.byKey(const Key('backup_confirm_restore_btn')));
  await tester.pump();
  for (var i = 0; i < 40; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );
    await tester.pump(const Duration(milliseconds: 60));
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty &&
        ParabolaBridge().listCases().any((c) => c['id'] == cid)) {
      break;
    }
  }
  await tester.pump(const Duration(milliseconds: 200));
}

class _MockGoogleDriveTransport implements GoogleDriveHttpTransport {
  final Map<String, ({String name, Uint8List bytes, String hash8})> files = {};
  int _seq = 0;
  bool folderCreated = false;

  @override
  Future<CloudHttpResponse> send({
    required String method,
    required Uri uri,
    Map<String, String> headers = const {},
    List<int>? bodyBytes,
  }) async {
    expect(headers['Authorization'], 'Bearer ya29.test_access_token');

    if (method == 'GET' && uri.path == '/drive/v3/files') {
      final q = uri.queryParameters['q'] ?? '';
      if (q.contains('application/vnd.google-apps.folder')) {
        return CloudHttpResponse(
          statusCode: 200,
          bodyBytes: Uint8List.fromList(
            utf8.encode(
              jsonEncode({
                'files': folderCreated
                    ? [
                        {'id': 'folder_parabola_1', 'name': 'PARABOLA Backups'},
                      ]
                    : [],
              }),
            ),
          ),
        );
      }
      final listJson = files.entries
          .map(
            (e) => {
              'id': e.key,
              'name': e.value.name,
              'size': '${e.value.bytes.length}',
              'modifiedTime': '2026-11-19T12:00:00Z',
              'appProperties': {
                'parabolaFormat': 'parabola-vault-backup-v1',
                'blake3Hash8': e.value.hash8,
              },
            },
          )
          .toList();
      return CloudHttpResponse(
        statusCode: 200,
        bodyBytes: Uint8List.fromList(utf8.encode(jsonEncode({'files': listJson}))),
      );
    }

    if (method == 'POST' && uri.path == '/drive/v3/files') {
      folderCreated = true;
      return CloudHttpResponse(
        statusCode: 200,
        bodyBytes: Uint8List.fromList(
          utf8.encode(
            jsonEncode({'id': 'folder_parabola_1', 'name': 'PARABOLA Backups'}),
          ),
        ),
      );
    }

    if (method == 'POST' && uri.path == '/upload/drive/v3/files') {
      final raw = utf8.decode(bodyBytes ?? const [], allowMalformed: true);
      final metaStart = raw.indexOf('{');
      final nextBoundary = raw.indexOf('--parabola_boundary_', metaStart);
      final metaJson = jsonDecode(
        raw.substring(metaStart, nextBoundary).trim(),
      ) as Map<String, dynamic>;
      final fileName =
          (metaJson['name'] as String?) ?? 'parabola_drive.parabola-backup';
      final props =
          (metaJson['appProperties'] as Map?)?.cast<String, dynamic>() ?? {};
      final hash8 = (props['blake3Hash8'] as String?) ?? '';

      final part2Marker = 'Content-Type: application/vnd.parabola.backup+json\r\n\r\n';
      final part2Idx = raw.indexOf(part2Marker);
      final endBoundary = raw.lastIndexOf('\r\n--parabola_boundary_');
      final archiveJson = raw.substring(part2Idx + part2Marker.length, endBoundary);
      final bytes = Uint8List.fromList(utf8.encode(archiveJson));

      _seq += 1;
      final id = 'drive_file_$_seq';
      files[id] = (name: fileName, bytes: bytes, hash8: hash8);

      return CloudHttpResponse(
        statusCode: 200,
        bodyBytes: Uint8List.fromList(
          utf8.encode(
            jsonEncode({
              'id': id,
              'name': fileName,
              'size': '${bytes.length}',
              'modifiedTime': '2026-11-19T12:00:00Z',
              'appProperties': props,
            }),
          ),
        ),
      );
    }

    if (method == 'GET' &&
        uri.path.startsWith('/drive/v3/files/') &&
        uri.queryParameters['alt'] == 'media') {
      final id = uri.pathSegments.last;
      final item = files[id];
      if (item == null) {
        return CloudHttpResponse(statusCode: 404, bodyBytes: Uint8List(0));
      }
      return CloudHttpResponse(statusCode: 200, bodyBytes: item.bytes);
    }

    if (method == 'DELETE' && uri.path.startsWith('/drive/v3/files/')) {
      final id = uri.pathSegments.last;
      files.remove(id);
      return CloudHttpResponse(statusCode: 204, bodyBytes: Uint8List(0));
    }

    return CloudHttpResponse(statusCode: 404, bodyBytes: Uint8List(0));
  }
}

void main() {
  group('Manual File Backup, Apple iCloud & Google Drive Cloud Sync', () {
    setUp(() {
      AppThemeController.instance.resetForTest();
      CloudBackupService.instance.resetForTest();
      ParabolaPlatformService.instance.resetTestOverrides();
    });

    tearDown(() {
      ParabolaPlatformService.instance.resetTestOverrides();
      CloudBackupService.instance.resetForTest();
      AppThemeController.instance.resetForTest();
    });

    test('Pure-Dart FIPS 180-4 SHA-256 and RFC 7636 PKCE S256 match test vectors', () {
      // NIST SHA-256 test vector for "abc"
      expect(
        sha256Hex('abc'),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      // RFC 7636 Appendix B test vector
      const verifier = 'dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk';
      expect(
        computePkceS256Challenge(verifier),
        'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM',
      );
    });

    testWidgets(
      'Dashboard BACKUP & SYNC pill navigates at 360x800 and 1280x800; Manual File export, tamper rejection & restore work end-to-end',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;

        final tmpDir = Directory.systemTemp.createTempSync('parabola_manual_bak_');
        String? createdCaseId;
        final String? vaultRoot = ParabolaBridge.isAvailable
            ? (ParabolaBridge().getBackupStatus()?['vaultRoot'] as String?)
            : null;
        final String? vaultBackupsDir =
            vaultRoot != null ? '$vaultRoot/backups' : null;
        final hadBackupsDir =
            vaultBackupsDir != null && Directory(vaultBackupsDir).existsSync();
        final existingBackups = hadBackupsDir
            ? Directory(vaultBackupsDir)
                .listSync()
                .map((e) => e.path)
                .toSet()
            : <String>{};
        final hadSettings =
            vaultRoot != null && File('$vaultRoot/backup_settings.json').existsSync();

        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          final cid = createdCaseId;
          if (ParabolaBridge.isAvailable && cid != null) {
            try {
              ParabolaBridge().deleteCase(cid);
              for (final entry in ParabolaBridge().listTrash()) {
                if (entry['caseId'] == cid) {
                  final tid = entry['trashId'] as String?;
                  if (tid != null) ParabolaBridge().purgeTrashItem(tid);
                }
              }
            } catch (_) {}
          }
          if (vaultBackupsDir != null && Directory(vaultBackupsDir).existsSync()) {
            for (final ent in Directory(vaultBackupsDir).listSync()) {
              if (!existingBackups.contains(ent.path)) {
                try {
                  ent.deleteSync(recursive: true);
                } catch (_) {}
              }
            }
            if (!hadBackupsDir && Directory(vaultBackupsDir).listSync().isEmpty) {
              try {
                Directory(vaultBackupsDir).deleteSync();
              } catch (_) {}
            }
          }
          if (!hadSettings && vaultRoot != null) {
            try {
              final sf = File('$vaultRoot/backup_settings.json');
              if (sf.existsSync()) sf.deleteSync();
            } catch (_) {}
          }
          if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
        });

        // 1. Navigate from DashboardScreen pill at narrow 360x800 phone size
        await tester.pumpWidget(const ParabolaApp());
        await tester.pump(const Duration(milliseconds: 250));

        final pillBtn = find.byKey(const Key('dashboard_backup_pill_btn'));
        expect(pillBtn, findsOneWidget);
        await tester.ensureVisible(pillBtn);
        await tester.pump(); // let the scroll land before tapping
        await tester.tap(pillBtn);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('backup_sync_screen')), findsOneWidget);
        expect(find.byKey(const Key('manual_export_file_btn')), findsOneWidget);

        // Verify wide desktop 1280x800 layout without overflow
        tester.view.physicalSize = const Size(1280, 800);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        if (!ParabolaBridge.isAvailable) return;

        // 2. Seed a test case, export via OS Save-As hook, verify BLAKE3 & tamper check
        final created = ParabolaBridge().createCase(
          title: '000_backup_ui_test_case',
          category: 'investigation',
          summary: 'Manual backup round-trip test',
        );
        expect(created, isNotNull);
        final cid = created!['id'] as String;
        createdCaseId = cid;

        String? exportedPath;
        ParabolaPlatformService.instance.saveDocumentOverride = ({
          required String sourcePath,
          required String suggestedName,
        }) async {
          final dest = '${tmpDir.path}/$suggestedName';
          File(sourcePath).copySync(dest);
          exportedPath = dest;
          return dest;
        };

        await tester.tap(find.byKey(const Key('manual_export_file_btn')));
        await tester.pump();
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 80)));
        await tester.pumpAndSettle();
        expect(exportedPath, isNotNull);
        expect(File(exportedPath!).existsSync(), isTrue);

        // Tamper detection check
        final rawText = File(exportedPath!).readAsStringSync();
        final env = jsonDecode(rawText) as Map<String, dynamic>;
        final hash8 = env['hash8'] as String;
        final tamperedPath = '${tmpDir.path}/tampered.parabola-backup';
        File(tamperedPath)
            .writeAsStringSync(rawText.replaceFirst(hash8, 'deadbeef'));
        expect(
          () => CloudBackupService.instance.inspectBackupFile(tamperedPath),
          throwsStateError,
        );

        // 3. Delete the case locally, then restore from the exported .parabola-backup file
        expect(ParabolaBridge().deleteCase(cid), isTrue);
        expect(
          ParabolaBridge().listCases().any((c) => c['id'] == cid),
          isFalse,
        );

        ParabolaPlatformService.instance.pickFilesOverride = ({
          bool allowMultiple = true,
          List<String>? mimeTypes,
        }) async {
          return [
            PickedMediaFile(
              path: exportedPath!,
              name: exportedPath!.split('/').last,
              sizeBytes: File(exportedPath!).lengthSync(),
              mimeType: 'application/vnd.parabola.backup+json',
              isTemporary: false,
            ),
          ];
        };

        await tester.tap(find.byKey(const Key('manual_import_file_btn')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('backup_restore_confirm_dialog')),
          findsOneWidget,
        );
        expect(find.textContaining('000_backup_ui_test_case'), findsOneWidget);
        await _tapConfirmRestoreAndWait(tester, cid);

        expect(
          ParabolaBridge().listCases().any((c) => c['id'] == cid),
          isTrue,
        );
        if (vaultBackupsDir != null) {
          expect(Directory(vaultBackupsDir).existsSync(), isTrue);
        }
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Apple iCloud tab backs up Vault archive and downloads + restores it cleanly',
      (WidgetTester tester) async {
        if (!ParabolaBridge.isAvailable) return;

        tester.view.physicalSize = const Size(800, 900);
        tester.view.devicePixelRatio = 1.0;

        final tmpDir = Directory.systemTemp.createTempSync('parabola_icloud_test_');
        final icloudFiles = <String, ({String name, Uint8List bytes})>{};
        String? createdCaseId;
        final List<String> localSnapshots = [];
        final String? vaultRoot =
            ParabolaBridge().getBackupStatus()?['vaultRoot'] as String?;
        final String? vaultBackupsDir =
            vaultRoot != null ? '$vaultRoot/backups' : null;
        final hadBackupsDir =
            vaultBackupsDir != null && Directory(vaultBackupsDir).existsSync();
        final hadSettings =
            vaultRoot != null && File('$vaultRoot/backup_settings.json').existsSync();

        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          final cid = createdCaseId;
          if (cid != null) {
            try {
              ParabolaBridge().deleteCase(cid);
              for (final entry in ParabolaBridge().listTrash()) {
                if (entry['caseId'] == cid) {
                  final tid = entry['trashId'] as String?;
                  if (tid != null) ParabolaBridge().purgeTrashItem(tid);
                }
              }
            } catch (_) {}
          }
          for (final p in localSnapshots) {
            try {
              final f = File(p);
              if (f.existsSync()) f.deleteSync();
            } catch (_) {}
          }
          if (!hadBackupsDir &&
              vaultBackupsDir != null &&
              Directory(vaultBackupsDir).existsSync() &&
              Directory(vaultBackupsDir).listSync().isEmpty) {
            try {
              Directory(vaultBackupsDir).deleteSync();
            } catch (_) {}
          }
          if (!hadSettings && vaultRoot != null) {
            try {
              final sf = File('$vaultRoot/backup_settings.json');
              if (sf.existsSync()) sf.deleteSync();
            } catch (_) {}
          }
          if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
        });

        final created = ParabolaBridge().createCase(
          title: '__icloud_backup_case__',
          category: 'person',
          summary: 'iCloud Ubiquity backup test',
        )!;
        final cid = created['id'] as String;
        createdCaseId = cid;

        ParabolaPlatformService.instance.icloudStatusOverride = () async => {
              'available': true,
              'signedIn': true,
              'containerPath': tmpDir.path,
              'requiresPickerFallback': false,
            };
        ParabolaPlatformService.instance.icloudSaveOverride = ({
          required String sourcePath,
          required String fileName,
        }) async {
          localSnapshots.add(sourcePath);
          final id = '${tmpDir.path}/$fileName';
          icloudFiles[id] = (
            name: fileName,
            bytes: File(sourcePath).readAsBytesSync(),
          );
          return {'saved': true, 'identifier': id, 'name': fileName, 'path': id};
        };
        ParabolaPlatformService.instance.icloudListOverride = () async {
          return icloudFiles.entries
              .map(
                (e) => {
                  'identifier': e.key,
                  'name': e.value.name,
                  'sizeBytes': e.value.bytes.length,
                  'modifiedUtc': '2026-11-19T12:00:00Z',
                },
              )
              .toList();
        };
        ParabolaPlatformService.instance.icloudDownloadOverride =
            (String identifier) async {
          final entry = icloudFiles[identifier];
          if (entry == null) return null;
          final f = File(identifier)..writeAsBytesSync(entry.bytes);
          return f.path;
        };

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData,
            home: const BackupAndSyncScreen(initialTab: 1),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('icloud_backup_now_btn')));
        await tester.pumpAndSettle();

        expect(icloudFiles.length, 1);
        expect(find.byKey(const Key('icloud_restore_0')), findsOneWidget);

        // Delete local case, then download & restore from iCloud list
        expect(ParabolaBridge().deleteCase(cid), isTrue);
        await tester.tap(find.byKey(const Key('icloud_restore_0')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('backup_restore_confirm_dialog')),
          findsOneWidget,
        );
        await _tapConfirmRestoreAndWait(tester, cid);

        expect(
          ParabolaBridge().listCases().any((c) => c['id'] == cid),
          isTrue,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Google Drive tab uploads via REST v3 multipart API and downloads + restores verified backup',
      (WidgetTester tester) async {
        if (!ParabolaBridge.isAvailable) return;

        tester.view.physicalSize = const Size(800, 900);
        tester.view.devicePixelRatio = 1.0;

        String? createdCaseId;
        final String? vaultRoot =
            ParabolaBridge().getBackupStatus()?['vaultRoot'] as String?;
        final String? vaultBackupsDir =
            vaultRoot != null ? '$vaultRoot/backups' : null;
        final hadBackupsDir =
            vaultBackupsDir != null && Directory(vaultBackupsDir).existsSync();
        final existingBackups = hadBackupsDir
            ? Directory(vaultBackupsDir)
                .listSync()
                .map((e) => e.path)
                .toSet()
            : <String>{};
        final hadSettings =
            vaultRoot != null && File('$vaultRoot/backup_settings.json').existsSync();

        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          final cid = createdCaseId;
          if (cid != null) {
            try {
              ParabolaBridge().deleteCase(cid);
              for (final entry in ParabolaBridge().listTrash()) {
                if (entry['caseId'] == cid) {
                  final tid = entry['trashId'] as String?;
                  if (tid != null) ParabolaBridge().purgeTrashItem(tid);
                }
              }
            } catch (_) {}
          }
          if (vaultBackupsDir != null && Directory(vaultBackupsDir).existsSync()) {
            for (final ent in Directory(vaultBackupsDir).listSync()) {
              if (!existingBackups.contains(ent.path)) {
                try {
                  ent.deleteSync(recursive: true);
                } catch (_) {}
              }
            }
            if (!hadBackupsDir && Directory(vaultBackupsDir).listSync().isEmpty) {
              try {
                Directory(vaultBackupsDir).deleteSync();
              } catch (_) {}
            }
          }
          if (!hadSettings && vaultRoot != null) {
            try {
              final sf = File('$vaultRoot/backup_settings.json');
              if (sf.existsSync()) sf.deleteSync();
            } catch (_) {}
          }
        });

        ParabolaFeatureGates.debugOverrideDirectCloudOAuthEnabled = true;
        addTearDown(ParabolaFeatureGates.resetForTest);

        final created = ParabolaBridge().createCase(
          title: '__gdrive_backup_case__',
          category: 'person',
          summary: 'Google Drive REST v3 backup test',
        )!;
        final cid = created['id'] as String;
        createdCaseId = cid;

        final mockHttp = _MockGoogleDriveTransport();
        CloudBackupService.instance.googleDrive.setTransportForTest(mockHttp);
        CloudBackupService.instance.googleDrive.connectWithAccessToken(
          accessToken: 'ya29.test_access_token',
          clientId: 'test-client-id.apps.googleusercontent.com',
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeData,
            home: const BackupAndSyncScreen(initialTab: 2),
          ),
        );
        await tester.pumpAndSettle();

        final uploadBtn = find.byKey(const Key('gdrive_api_upload_btn'));
        await tester.scrollUntilVisible(
          uploadBtn,
          200.0,
          scrollable: find.byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          ),
        );
        await tester.ensureVisible(uploadBtn);
        await tester.pumpAndSettle();

        await tester.tap(uploadBtn);
        await tester.pump();
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 120)));
        await tester.pumpAndSettle();

        expect(mockHttp.folderCreated, isTrue);
        expect(mockHttp.files.length, 1);

        final remoteRestoreBtn =
            find.byKey(const Key('gdrive_restore_drive_file_1'));
        await tester.scrollUntilVisible(
          remoteRestoreBtn,
          200.0,
          scrollable: find.byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          ),
        );
        await tester.ensureVisible(remoteRestoreBtn);
        await tester.pumpAndSettle();

        // Remove local case then restore directly from Google Drive API
        expect(ParabolaBridge().deleteCase(cid), isTrue);
        await tester.tap(remoteRestoreBtn);
        await tester.pump();
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 120)));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('backup_restore_confirm_dialog')),
          findsOneWidget,
        );
        await _tapConfirmRestoreAndWait(tester, cid);

        expect(
          ParabolaBridge().listCases().any((c) => c['id'] == cid),
          isTrue,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
