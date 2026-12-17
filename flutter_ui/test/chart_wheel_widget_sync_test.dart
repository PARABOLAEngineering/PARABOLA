import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_ui/services/chart_wheel_widget_sync.dart';

/// A fake core: frames 40 minutes apart, PNG bytes that name their theme and index.
class _FakeCore {
  final commands = <Map<String, dynamic>>[];
  static const t0 = 2461385.0;

  Future<dynamic> call(Map<String, dynamic> cmd) async {
    commands.add(cmd);
    if (cmd['RenderChartWheelPng'] case final Map req) {
      return {
        'ChartWheelRendered': {
          'frame': {
            'png_base64': '',
            'size': req['size'],
            'summary': 'probe',
            'generated_jd': t0,
            'next_change_jd': t0 + 40 / 1440,
            'vault_locked': false,
          },
        },
      };
    }
    final req = cmd['RenderChartWheelTimeline'] as Map;
    final step = (req['step_minutes'] as num?)?.toDouble() ?? 0;
    return {
      'ChartWheelTimeline': {
        'frames': [
          for (var i = 0; i < (req['count'] as int); i++)
            {
              'png_base64': base64Encode(utf8.encode('${req['theme']}#$i')),
              'size': req['size'],
              'summary': 'Natal chart of Ada with transits, frame $i',
              'generated_jd': t0 + i * step / 1440,
              'next_change_jd': t0 + (i + 1) * step / 1440,
              'vault_locked': false,
            },
        ],
      },
    };
  }
}

void main() {
  test('plan spaces frames by visible change, floors the step, caps the count', () {
    expect(ChartWheelWidgetSync.plan(null), (count: 1, stepMinutes: 0.0));
    // Moon-driven bi-wheel: 40 min steps cover 12 h in 19 frames.
    expect(ChartWheelWidgetSync.plan(40), (count: 19, stepMinutes: 40.0));
    // Ascendant-driven sky: 2 min would be 361 frames; floored to 30 min and capped at 24.
    expect(ChartWheelWidgetSync.plan(2), (count: 24, stepMinutes: 30.0));
  });

  test('iOS sync writes aligned light/dark frames with summaries and dates', () async {
    final core = _FakeCore();
    final calls = <String, Object?>{};
    final sync = ChartWheelWidgetSync(
      isIOS: true,
      dispatch: core.call,
      channel: (m, [a]) async {
        calls[m] = a;
        return true;
      },
    );
    final cfg = {'case_id': 'c 1', 'chart_id': 'natal_1', 'transits': true};
    expect(await sync.saveConfig(cfg), isTrue);

    // Config stored as JSON; every render uses the iOS size and both themes.
    expect(jsonDecode(calls['setChartWheelWidgetConfig'] as String), cfg);
    final timelines = core.commands.where((c) => c.containsKey('RenderChartWheelTimeline')).toList();
    expect(timelines.map((c) => c['RenderChartWheelTimeline']['theme']), ['cupertino_light', 'cupertino_dark']);
    for (final c in core.commands) {
      final req = (c.values.first as Map);
      expect(req['size'], ChartWheelWidgetSync.iosSize);
      expect(req['case_id'], 'c 1');
    }

    final payload = calls['setChartWheelFrames'] as Map;
    final frames = payload['frames'] as List;
    expect(frames, hasLength(19));
    expect(payload['deepLink'], 'parabola://v1/cases/c%201/charts/natal_1');
    expect(payload['vaultLocked'], isFalse);
    final f3 = frames[3] as Map;
    expect(utf8.decode(f3['light'] as Uint8List), 'cupertino_light#3');
    expect(utf8.decode(f3['dark'] as Uint8List), 'cupertino_dark#3');
    expect(f3['summary'], 'Natal chart of Ada with transits, frame 3');
    expect(f3['date'], ChartWheelWidgetSync.jdToEpochMs(_FakeCore.t0) + 3 * 40 * 60000);
  });

  test('Android only stores the config and asks the widget to redraw', () async {
    final core = _FakeCore();
    final calls = <String>[];
    final sync = ChartWheelWidgetSync(
      isIOS: false,
      dispatch: core.call,
      channel: (m, [a]) async {
        calls.add(m);
        return true;
      },
    );
    await sync.saveConfig({'now_sky': true});
    expect(await sync.refresh(), isTrue);
    expect(calls, ['setChartWheelWidgetConfig', 'refreshChartWheelWidgets']);
    expect(core.commands, isEmpty);
  });

  test('deep links match the Android rule', () {
    expect(ChartWheelWidgetSync.deepLink({}), 'parabola://v1/open?feature=here_and_now');
    expect(ChartWheelWidgetSync.deepLink({'case_id': 'c1', 'now_sky': true}),
        'parabola://v1/open?feature=here_and_now');
    expect(ChartWheelWidgetSync.deepLink({'case_id': 'c 1'}), 'parabola://v1/case/c%201');
  });
}
