import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/screens/circles_screen.dart';

Map<String, dynamic> _person(String id, String title, List<String> tags) => {
      'id': id,
      'title': title,
      'tags': tags,
      'primaryChart': {'id': '$id-chart', 'jdUt': 2451545.0},
    };

class _FakeSource extends CirclesSource {
  _FakeSource(this.people);
  final List<Map<String, dynamic>> people;
  final saved = <String, List<String>>{};

  @override
  List<Map<String, dynamic>> listPeople() => people;

  @override
  bool setTags(String caseId, List<String> tags) {
    saved[caseId] = tags;
    return true;
  }

  @override
  Map<String, dynamic>? compare(Map<String, dynamic> a, Map<String, dynamic> b) => {
        'crossAspects': [
          {'bodyA': 'Venus', 'bodyB': 'Moon', 'aspectName': 'Trine', 'orbDeg': 1.2, 'certain': true},
        ],
      };

  @override
  Map<String, dynamic>? compareNow(Map<String, dynamic> chart) => null;

  @override
  Map<String, dynamic>? compatibility(String a, String b) =>
      {'score': 72, 'verdict': 'Warm', 'spoken': 'A warm match.'};
}

_FakeSource _source() => _FakeSource([
      _person('me', 'Me Myself', ['circle:me']),
      _person('ana', 'Ana', ['circle:inner']),
      _person('ben', 'Ben', ['circle:inner', 'family']),
      _person('cleo', 'Cleo', ['circle:wider']),
      _person('dan', 'Dan', []),
    ]);

void main() {
  test('summary names every ring', () {
    expect(
      circlesSummary({
        CircleRing.inner: ['Ana', 'Ben'],
        CircleRing.wider: ['Cleo'],
      }),
      'Inner circle: Ana, Ben. Close: nobody yet. Wider: Cleo.',
    );
  });

  testWidgets('people land on their rings; list announces ring and top aspect',
      (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(MaterialApp(home: CirclesScreen(source: _source())));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('circles_person_ana')), findsOneWidget);
    expect(find.byKey(const Key('circles_person_cleo')), findsOneWidget);
    expect(find.byKey(const Key('circles_person_dan')), findsNothing,
        reason: 'not in a ring');
    expect(find.byKey(const Key('circles_person_me')), findsNothing);
    expect(
      tester.getSemantics(find.byKey(const Key('circles_person_ana'))),
      containsSemantics(
        label: "Ana\nInner circle · your Venus trine Ana's Moon",
        isButton: true,
        isFocusable: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('menu moves a person to another ring and persists the tag',
      (tester) async {
    final src = _source();
    await tester.pumpWidget(MaterialApp(home: CirclesScreen(source: src)));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('circles_menu_ben')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('circles_move_close')));
    await tester.pumpAndSettle();

    expect(src.saved['ben'], ['family', 'circle:close'],
        reason: 'other tags survive');
    final closeHeader = tester.getTopLeft(find.text('Close').first).dy;
    final benRow = tester.getTopLeft(find.byKey(const Key('circles_person_ben'))).dy;
    final widerHeader = tester.getTopLeft(find.text('Wider').first).dy;
    expect(benRow, greaterThan(closeHeader));
    expect(benRow, lessThan(widerHeader));
  });

  testWidgets('add a person to a ring', (tester) async {
    final src = _source();
    await tester.pumpWidget(MaterialApp(home: CirclesScreen(source: src)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('circles_add')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('circles_add_dan')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('circles_ring_wider')));
    await tester.pumpAndSettle();
    expect(src.saved['dan'], ['circle:wider']);
    expect(find.byKey(const Key('circles_person_dan')), findsOneWidget);
  });

  testWidgets('diagram carries the ring summary and person buttons',
      (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(MaterialApp(home: CirclesScreen(source: _source())));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Diagram'));
    await tester.pumpAndSettle();

    expect(
      tester.getSemantics(find.byKey(const Key('circles_diagram'))).label,
      'Inner circle: Ana, Ben. Close: nobody yet. Wider: Cleo.',
    );
    expect(
      find.bySemanticsLabel(RegExp(r"^Cleo, Wider, your Venus trine Cleo's Moon")),
      findsOneWidget,
    );
    handle.dispose();
  });
}
