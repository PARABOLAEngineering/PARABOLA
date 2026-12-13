import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/services/platform_service.dart';

void main() {
  test('Windows picker script filters images and honours single selection', () {
    final s = windowsPickerScript(allowMultiple: false, mimeTypes: const ['image/*']);
    expect(s, contains(r"$d.Filter = 'Images|*.png;*.jpg;*.jpeg;*.webp;*.gif|All files|*.*'"));
    expect(s, contains(r'$d.Multiselect = $false'));
    expect(s, contains(r'$d.FileNames'));
    expect(windowsPickerScript(allowMultiple: true), contains(r'$d.Multiselect = $true'));
  });
}
