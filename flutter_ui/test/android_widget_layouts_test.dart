import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Home-screen widgets may only inflate RemoteViews-approved classes; one
/// plain <View> made every PARABOLA widget show "Can't load widget".
const _allowed = {
  'FrameLayout', 'LinearLayout', 'RelativeLayout', 'GridLayout', 'AnalogClock', 'Button',
  'Chronometer', 'ImageButton', 'ImageView', 'ProgressBar', 'TextView', 'ViewFlipper',
  'ListView', 'GridView', 'StackView', 'AdapterViewFlipper', 'ViewStub', 'CheckBox',
  'Switch', 'RadioButton', 'RadioGroup', 'merge', 'include',
};

void main() {
  test('Android widget layouts use only RemoteViews-approved views', () {
    final layouts = Directory('android/app/src/main/res/layout')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.contains('widget'));
    expect(layouts, isNotEmpty);
    for (final f in layouts) {
      for (final m in RegExp(r'<([A-Za-z][\w.]*)').allMatches(f.readAsStringSync())) {
        expect(_allowed, contains(m.group(1)), reason: '${f.path} uses <${m.group(1)}>');
      }
    }
  });
}
