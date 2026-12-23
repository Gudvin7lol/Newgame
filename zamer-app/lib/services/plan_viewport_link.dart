import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Keep the same screen-space origin below different tool strips. Clip
/// pointer targets and painting to the visible portion of the work area.
class PlanDrawingArea extends InheritedWidget {
  const PlanDrawingArea({super.key, required this.height, required super.child});
  final double height;
  @override
  bool updateShouldNotify(PlanDrawingArea oldWidget) => height != oldWidget.height;
  static Widget align(BuildContext context, Widget canvas) {
    final area=context.dependOnInheritedWidgetOfExactType<PlanDrawingArea>();
    if(area==null || area.height<=0) return canvas;
    return ClipRect(child:OverflowBox(alignment:Alignment.bottomCenter,
      minHeight:area.height,maxHeight:area.height,child:canvas));
  }
}

/// One world-space viewport for Plan / Floor / Furniture.
///
/// Values are in saved floor-plan millimetres and logical screen pixels.
/// Canvas origins, fixed canvas sizes, and per-screen fit transforms are
/// intentionally absent, so switching tabs does not jump the camera.
@immutable
class PlanViewportSnapshot {
  const PlanViewportSnapshot({
    required this.centerXMm,
    required this.centerYMm,
    required this.pixelsPerMm,
  });

  static const minPixelsPerMm = .004;
  static const maxPixelsPerMm = .8;
  static const canvasMmToPx = .10;
  static const minCanvasScale = minPixelsPerMm / canvasMmToPx;
  static const maxCanvasScale = maxPixelsPerMm / canvasMmToPx;

  static double limitScale(double value) =>
      value.clamp(minPixelsPerMm, maxPixelsPerMm).toDouble();

  final double centerXMm;
  final double centerYMm;
  final double pixelsPerMm;

  bool get valid => centerXMm.isFinite && centerYMm.isFinite &&
      pixelsPerMm.isFinite && pixelsPerMm > 0;

  // A 2D transform can leave Z at 1 even when XY is zoomed out.
  // The maximum 3D axis scale would then shift the camera and hit targets.
  static double canvasScale(Matrix4 transform) {
    final m = transform.storage;
    return math.sqrt(m[0] * m[0] + m[1] * m[1]);
  }

  static PlanViewportSnapshot? capture({
    required Size viewport,
    required Offset origin,
    required double mmToPx,
    required Matrix4 transform,
  }) {
    if (!viewport.isFinite || viewport.width <= 0 || viewport.height <= 0 || !origin.isFinite || !mmToPx.isFinite || mmToPx <= 0) {
      return null;
    }
    final scale = canvasScale(transform);
    if (!scale.isFinite || scale <= 0) return null;
    final center = Offset(viewport.width / 2, viewport.height / 2);
    final worldPx = Offset(
      (center.dx - transform.storage[12]) / scale - origin.dx,
      (center.dy - transform.storage[13]) / scale - origin.dy,
    );
    final snapshot = PlanViewportSnapshot(
      centerXMm: worldPx.dx / mmToPx,
      centerYMm: worldPx.dy / mmToPx,
      pixelsPerMm: scale * mmToPx,
    );
    return snapshot.valid ? snapshot : null;
  }

  Matrix4? toCanvasTransform({
    required Size viewport,
    required Offset origin,
    required double mmToPx,
    double minScale = minCanvasScale,
    double maxScale = maxCanvasScale,
  }) {
    if (!valid || !viewport.isFinite || viewport.width <= 0 || viewport.height <= 0 ||
        !origin.isFinite || !mmToPx.isFinite || mmToPx <= 0) return null;
    final scale = (pixelsPerMm / mmToPx)
        .clamp(minScale, maxScale).toDouble();
    final worldCenter = origin +
        Offset(centerXMm * mmToPx, centerYMm * mmToPx);
    return Matrix4.identity()
      ..translate(viewport.width / 2 - worldCenter.dx * scale,
          viewport.height / 2 - worldCenter.dy * scale)
      ..scale(scale);
  }

  /// Move and zoom the shared camera around the finger centroid. Both
  /// coordinates are relative to the centre of the actual drawing viewport.
  PlanViewportSnapshot transformGesture({
    required Offset focalBefore,
    required Offset focalAfter,
    required double scaleFactor,
  }) {
    if (!valid || !scaleFactor.isFinite || scaleFactor <= 0 ||
        !focalBefore.isFinite || !focalAfter.isFinite) return this;
    final next = limitScale(pixelsPerMm * scaleFactor);
    return PlanViewportSnapshot(
      centerXMm: centerXMm + focalBefore.dx / pixelsPerMm - focalAfter.dx / next,
      centerYMm: centerYMm + focalBefore.dy / pixelsPerMm - focalAfter.dy / next,
      pixelsPerMm: next,
    );
  }

  /// Exact orthographic mapping shared by rendering, CAD and hit testing.
  /// Screen coordinates are local to the drawing viewport, in logical pixels.
  Offset worldToScreen(Offset worldMm, Size viewport) => Offset(
    viewport.width / 2 + (worldMm.dx - centerXMm) * pixelsPerMm,
    viewport.height / 2 + (worldMm.dy - centerYMm) * pixelsPerMm,
  );

  Offset screenToWorld(Offset screenPx, Size viewport) => Offset(
    centerXMm + (screenPx.dx - viewport.width / 2) / pixelsPerMm,
    centerYMm + (screenPx.dy - viewport.height / 2) / pixelsPerMm,
  );

  Rect visibleWorldMm(Size viewport) => Rect.fromPoints(
    screenToWorld(Offset.zero, viewport),
    screenToWorld(Offset(viewport.width, viewport.height), viewport),
  );

  /// Preserve the world point at the centre when an inspector, keyboard or
  /// system inset changes the drawable area. Scale is in logical pixels/mm.
  static Matrix4? resizeCanvas({
    required Size before, required Size after, required Offset origin,
    required double mmToPx, required Matrix4 transform,
  }) {
    if (before == after || before.isEmpty || after.isEmpty) return null;
    return capture(viewport:before, origin:origin, mmToPx:mmToPx,
      transform:transform)?.toCanvasTransform(viewport:after,
      origin:origin,mmToPx:mmToPx);
  }

  /// A logarithmic scale keeps zoom speed uniform across large apartments.
  PlanViewportSnapshot towards(PlanViewportSnapshot target,double t) {
    if(t<=0 || !target.valid)return this;
    if(t>=1 || !valid)return target;
    return PlanViewportSnapshot(
      centerXMm:centerXMm+(target.centerXMm-centerXMm)*t,
      centerYMm:centerYMm+(target.centerYMm-centerYMm)*t,
      pixelsPerMm:pixelsPerMm*math.pow(target.pixelsPerMm/pixelsPerMm,t).toDouble());
  }

  bool nearlyEquals(PlanViewportSnapshot other) =>
      (centerXMm - other.centerXMm).abs() < 1 &&
      (centerYMm - other.centerYMm).abs() < 1 &&
      (math.log(pixelsPerMm / other.pixelsPerMm)).abs() < .0001;
}
