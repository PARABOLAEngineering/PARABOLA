import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/services/notification_bus_service.dart';

void main() {
  test('OS notification ids are stable FNV-1a values in 31 bits', () {
    // Fixed vectors: the OS keys scheduled alarms by this number across app
    // runs, so the mapping must never change.
    expect(NotificationBusService.osNotificationId(''), 0x811c9dc5 & 0x7fffffff);
    expect(NotificationBusService.osNotificationId('a'), 0xe40c292c & 0x7fffffff);
    expect(NotificationBusService.osNotificationId('foobar'), 0xbf9cf968 & 0x7fffffff);
    final id = NotificationBusService.osNotificationId('lunation:case1:chart1:2461000.5');
    expect(id, inInclusiveRange(0, 0x7fffffff));
  });
}
