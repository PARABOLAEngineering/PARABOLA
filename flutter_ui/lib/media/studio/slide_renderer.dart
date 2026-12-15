import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../theme.dart';

/// Renders [widget] at exactly [size] logical pixels into a PNG, off screen
/// (same technique as the media worker's stage), so exports don't depend on
/// the preview's size or the phone's display scale.
Future<Uint8List> renderWidgetToPng(Widget widget, Size size,
    {double pixelRatio = 1.0}) async {
  final image = await renderWidgetToImage(widget, size, pixelRatio: pixelRatio);
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}

/// [renderWidgetToPng] without the PNG step. With [palette], the widget builds
/// and paints in those colours instead of the active theme's. The caller
/// disposes the image.
Future<ui.Image> renderWidgetToImage(Widget widget, Size size,
        {double pixelRatio = 1.0, ParabolaThemePalette? palette}) =>
    palette == null
        ? _renderWidget(widget, size, pixelRatio)
        // Building and painting finish before the first await inside.
        : AppThemeController.instance
            .withPaintPalette(palette, () => _renderWidget(widget, size, pixelRatio));

Future<ui.Image> _renderWidget(Widget widget, Size size, double pixelRatio) async {
  final boundary = RenderRepaintBoundary();
  final dispatcher = WidgetsBinding.instance.platformDispatcher;
  final view = dispatcher.views.isNotEmpty
      ? dispatcher.views.first
      : dispatcher.implicitView!;
  final renderView = RenderView(
    view: view,
    configuration: ViewConfiguration(
      logicalConstraints: BoxConstraints.tight(size),
      physicalConstraints: BoxConstraints.tight(size * pixelRatio),
      devicePixelRatio: pixelRatio,
    ),
    child: RenderPositionedBox(alignment: Alignment.center, child: boundary),
  )..automaticSystemUiAdjustment = false;
  final pipeline = PipelineOwner()..rootNode = renderView;
  renderView.prepareInitialFrame();
  final buildOwner = BuildOwner(focusManager: FocusManager());
  final root = RenderObjectToWidgetAdapter<RenderBox>(
    container: boundary,
    child: Directionality(textDirection: TextDirection.ltr, child: widget),
  ).attachToRenderTree(buildOwner);
  try {
    buildOwner
      ..buildScope(root)
      ..finalizeTree();
    pipeline
      ..flushLayout()
      ..flushCompositingBits()
      ..flushPaint();
    return await boundary.toImage(pixelRatio: pixelRatio);
  } finally {
    // Unmount the detached tree so nothing keeps listening or painting.
    RenderObjectToWidgetAdapter<RenderBox>(container: boundary)
        .attachToRenderTree(buildOwner, root);
    buildOwner.finalizeTree();
    pipeline.rootNode = null;
  }
}
