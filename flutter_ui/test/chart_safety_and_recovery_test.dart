import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_ui/ffi_bridge.dart';
import 'package:flutter_ui/screens/backup_sync_screen.dart';
import 'package:flutter_ui/screens/case_workspace_screen.dart';
import 'package:flutter_ui/screens/create_case_screen.dart';
import 'package:flutter_ui/screens/dashboard_screen.dart';
import 'package:flutter_ui/services/platform_service.dart';
import 'package:flutter_ui/theme.dart';

void main() {
  group('Chart Safety, Empty Vault UX & Recovery Bin', () {
    setUp(() {
      AppThemeController.instance.resetForTest();
      ParabolaPlatformService.instance.resetTestOverrides();
    });

    tearDown(() {
      AppThemeController.instance.resetForTest();
      ParabolaPlatformService.instance.resetTestOverrides();
    });

    testWidgets(
      '1. Empty Vault displays friendly CTAs and Recovery Bin settings row at 360x800',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: const DashboardScreen(debugEmptyVault: true),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.text('Your PARABOLA Vault is Empty'), findsOneWidget);
        expect(find.byKey(const Key('empty_vault_create_btn')), findsOneWidget);
        expect(
          find.byKey(const Key('empty_vault_restore_btn')),
          findsOneWidget,
        );

        await tester.tap(find.text('Settings').last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 250));

        await tester.dragUntilVisible(
          find.byKey(const Key('settings_recovery_bin_row')),
          find.byType(Scrollable).last,
          const Offset(0, -200),
        );
        expect(
          find.byKey(const Key('settings_recovery_bin_row')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '2. CreateCaseScreen PopScope unsaved-changes guard confirms before discarding edits',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            routes: {
              '/create': (_) => const CreateCaseScreen(),
            },
            home: Scaffold(
              body: Builder(
                builder: (ctx) => Center(
                  child: ElevatedButton(
                    key: const Key('launch_create_btn'),
                    onPressed: () => Navigator.pushNamed(ctx, '/create'),
                    child: const Text('Launch'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('launch_create_btn')));
        await tester.pumpAndSettle();
        expect(find.byType(CreateCaseScreen), findsOneWidget);

        await tester.enterText(
          find.byType(TextField).first,
          'Unsaved Subject Chart',
        );
        await tester.pump();

        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.text('Discard unsaved changes?'), findsOneWidget);
        expect(
          find.byKey(const Key('confirm_destructive_action_btn')),
          findsOneWidget,
        );

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.byType(CreateCaseScreen), findsOneWidget);

        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('confirm_destructive_action_btn')),
        );
        await tester.pumpAndSettle();

        expect(find.byType(CreateCaseScreen), findsNothing);
        expect(find.byKey(const Key('launch_create_btn')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '3. CaseWorkspace confirmation, chart_revision archival & Recovery Bin restore/purge',
      (WidgetTester tester) async {
        if (!ParabolaBridge.isAvailable) return;

        final bridge = ParabolaBridge();
        String? cid;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
          if (cid != null) {
            try {
              bridge.deleteCase(cid);
              for (final entry in bridge.listTrash()) {
                if (entry['caseId'] == cid) {
                  final tid = entry['trashId'] as String?;
                  if (tid != null) bridge.purgeTrashItem(tid);
                }
              }
            } catch (_) {}
          }
        });

        final created = bridge.createCase(
          title: '__safety_recovery_case__',
          category: 'investigation',
          summary: 'Safety & recovery verification',
          initialChart: {
            'id': 'rev_test_chart',
            'label': 'Rev V1',
            'role': 'natal',
            'year': 1994,
            'month': 8,
            'day': 11,
            'timeType': 'NOON',
          },
        );
        expect(created, isNotNull);
        cid = created!['id'] as String;

        // Overwrite rev_test_chart -> must automatically archive prior version
        final updated = bridge.upsertCaseChart(
          caseId: cid,
          chart: {
            'id': 'rev_test_chart',
            'label': 'Rev V2',
            'role': 'natal',
            'year': 1994,
            'month': 8,
            'day': 11,
            'timeType': 'NOON',
          },
        );
        expect(updated, isNotNull);

        final revEntry = bridge.listTrash().firstWhere(
              (e) =>
                  e['caseId'] == cid &&
                  e['kind'] == 'chart_revision' &&
                  e['itemLabel'] == 'Rev V1',
            );
        expect(revEntry['reason'], 'overwritten');

        // Confirm CaseWorkspaceScreen gates Delete Chart behind confirmation
        tester.view.physicalSize = const Size(900, 800);
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: CaseWorkspaceScreen(initialCase: updated),
          ),
        );
        await tester.pumpAndSettle();

        final delBtn = find.byKey(const Key('delete_chart_rev_test_chart'));
        await tester.ensureVisible(delBtn);
        await tester.pumpAndSettle();

        await tester.tap(delBtn);
        await tester.pumpAndSettle();
        expect(
          find.text('Move chart "Rev V2" to Recovery Bin?'),
          findsOneWidget,
        );

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(bridge.getCase(cid)!['charts'], hasLength(1));

        await tester.tap(delBtn);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('confirm_destructive_action_btn')),
        );
        await tester.pumpAndSettle();

        expect(find.text('UNDO'), findsOneWidget);
        expect(bridge.getCase(cid)!['charts'], isEmpty);

        // Open BackupAndSyncScreen directly on Tab 3 (Recovery Bin)
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            home: const BackupAndSyncScreen(initialTab: 3),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('recovery_bin_tab_view')), findsOneWidget);
        expect(find.text('Rev V2'), findsOneWidget);
        expect(find.text('Rev V1'), findsOneWidget);

        // Permanent purge is gated behind confirmation
        final purge0 = find.byKey(const Key('trash_purge_0'));
        await tester.ensureVisible(purge0);
        await tester.tap(purge0);
        await tester.pumpAndSettle();
        expect(find.text('Delete Permanently'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        // Restore top item (Rev V2 or Rev V1) via Recovery Bin UI
        final trashBeforeRestore = bridge
            .listTrash()
            .where((e) => e['caseId'] == cid)
            .toList();
        expect(trashBeforeRestore.length, greaterThanOrEqualTo(2));

        final restore0 = find.byKey(const Key('trash_restore_0'));
        await tester.ensureVisible(restore0);
        await tester.tap(restore0);
        await tester.pumpAndSettle();

        expect(bridge.getCase(cid)!['charts'], hasLength(1));

        // Restore the second entry -> triggers collision-safe ID rename
        final remainingForCase = bridge
            .listTrash()
            .where((e) => e['caseId'] == cid)
            .toList();
        expect(remainingForCase.length, 1);
        final restoreRes = bridge.restoreTrashItem(
          remainingForCase.first['trashId'] as String,
        );
        expect(restoreRes, isNotNull);
        expect(restoreRes!['renamedDueToConflict'], isTrue);
        expect(bridge.getCase(cid)!['charts'], hasLength(2));
        expect(tester.takeException(), isNull);
      },
    );
  });
}
