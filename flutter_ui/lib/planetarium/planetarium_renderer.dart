import 'package:flutter/widgets.dart';

import 'planetarium_scene.dart';
import 'vector_planetarium_renderer.dart';

/// Pluggable rendering strategy interface for PARABOLA Planetarium.
///
/// New rendering backends (OpenGL / Impeller fragment shaders, high-precision
/// star catalogs, VR dome projections, etc.) implement [PlanetariumRenderStrategy]
/// and register themselves with [PlanetariumRendererRegistry.instance].
abstract interface class PlanetariumRenderStrategy {
  String get id;
  String get displayName;
  String get description;

  Widget buildViewport({
    required PlanetariumScene scene,
    required PlanetariumMode mode,
    required PlanetariumCameraState camera,
    required PlanetariumDisplayOptions options,
    required String? selectedTargetId,
    required String? hoveredTargetId,
    void Function(PlanetariumHit? hit, Offset localPos)? onHover,
    void Function(PlanetariumHit? hit)? onTap,
  });

  PlanetariumHit? hitTest({
    required Size size,
    required Offset localPosition,
    required PlanetariumScene scene,
    required PlanetariumMode mode,
    required PlanetariumCameraState camera,
    required PlanetariumDisplayOptions options,
  });
}

class PlanetariumRendererRegistry {
  PlanetariumRendererRegistry._() {
    register(VectorCanvasPlanetariumRenderer());
  }

  static final PlanetariumRendererRegistry instance =
      PlanetariumRendererRegistry._();

  final Map<String, PlanetariumRenderStrategy> _strategies = {};

  List<PlanetariumRenderStrategy> get available =>
      List.unmodifiable(_strategies.values);

  PlanetariumRenderStrategy get defaultStrategy =>
      _strategies['vector_canvas'] ?? _strategies.values.first;

  void register(PlanetariumRenderStrategy strategy) {
    _strategies[strategy.id] = strategy;
  }

  void unregister(String id) {
    if (id == 'vector_canvas') return;
    _strategies.remove(id);
  }

  PlanetariumRenderStrategy getById(String? id) {
    if (id != null && _strategies.containsKey(id)) {
      return _strategies[id]!;
    }
    return defaultStrategy;
  }
}
