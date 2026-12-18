import 'package:flutter/foundation.dart';

/// Where a learning flow started, so a later article can link back into the
/// chart it began from (docs/PRIMAL_COMPUTING.md, "Information flows to you").
/// Only lots start a trail today; [kind] leaves room for a body or a house.
class LearningTrail {
  LearningTrail._();
  static final LearningTrail instance = LearningTrail._();

  String? kind;
  String? id;
  String? name;
  int? zrLotIndex;

  /// What chart_view passes to '/zr_view': jdUt, lat, lon, hsys, sidereal…
  Map<String, dynamic>? chartArgs;

  bool get isEmpty => kind == null;

  /// Starting a flow replaces whatever trail was there.
  void start({
    required String kind,
    required String id,
    required String name,
    int? zrLotIndex,
    Map<String, dynamic>? chartArgs,
  }) {
    this.kind = kind;
    this.id = id;
    this.name = name;
    this.zrLotIndex = zrLotIndex;
    this.chartArgs = chartArgs;
  }

  void clear() {
    kind = id = name = zrLotIndex = chartArgs = null;
  }

  /// '/zr_view' arguments releasing from [lotIndex], or null without a chart.
  Map<String, dynamic>? releaseArgs(int lotIndex) => chartArgs == null
      ? null
      : {...chartArgs!, 'initialLotIndex': lotIndex};

  @visibleForTesting
  void reset() => clear();
}
