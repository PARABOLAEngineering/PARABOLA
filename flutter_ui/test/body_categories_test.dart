import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/theme.dart';
import 'package:flutter_ui/utils/midpoints.dart';
import 'package:flutter_ui/widgets/body_categories.dart';

class _Harness extends StatefulWidget {
  const _Harness();
  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  Set<int> selection = {0, 1, 4, kAscId};
  List<BodyCategory> cats = loadBodyCategories(const [kAscId]);

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SingleChildScrollView(
          child: BodyCategoryBar(
            categories: cats,
            selection: selection,
            onSelection: (s) => setState(() => selection = s),
            onCategoriesChanged: () =>
                setState(() => cats = loadBodyCategories(selection)),
          ),
        ),
      );
}

void main() {
  testWidgets('categories isolate, re-add and create custom groups',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
        MaterialApp(theme: AppTheme.themeData, home: const _Harness()));
    final state = tester.state<_HarnessState>(find.byType(_Harness));

    expect(find.byKey(const Key('body_category_planet')), findsOneWidget);
    expect(find.byKey(const Key('body_category_angle')), findsOneWidget);

    // Exclusive view of the angles drops the planets.
    await tester.longPress(find.byKey(const Key('body_category_angle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('body_category_only')));
    await tester.pumpAndSettle();
    expect(state.selection.contains(0), isFalse);
    expect(state.selection.containsAll([kAscId, kMcId]), isTrue);

    // Planets come back by category, the angles stay.
    await tester.tap(find.byKey(const Key('body_category_planet')));
    await tester.pumpAndSettle();
    expect(state.selection.containsAll([0, 1, 9, kAscId]), isTrue);

    // A custom category from the current selection.
    await tester.tap(find.byKey(const Key('body_category_new')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('body_category_name')), 'Mine');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final mine = state.cats.firstWhere((c) => c.custom);
    expect(mine.id, 'custom:mine');
    expect(mine.bodyIds.toSet(), state.selection);
    expect(deleteBodyCategory(mine.id), isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('selection sheet isolates a category and respects a cap',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    Set<int>? result;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.themeData,
      home: Builder(
        builder: (ctx) => Scaffold(
          body: TextButton(
            onPressed: () async => result = await showBodySelectionSheet(ctx,
                initial: const [0, 1], maxCount: 3),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    // All ten planets exceed the cap: Done is disabled until trimmed.
    await tester.tap(find.byKey(const Key('body_category_planet')));
    await tester.pumpAndSettle();
    final done = find.byKey(const Key('body_selection_done'));
    expect(tester.widget<FilledButton>(done).onPressed, isNull);
    await tester.longPress(find.byKey(const Key('body_category_lot')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('body_category_only')));
    await tester.pumpAndSettle();
    await tester.tap(done);
    await tester.pumpAndSettle();
    expect(result, {kFortuneId, kSpiritId});
    expect(tester.takeException(), isNull);
  });
}
