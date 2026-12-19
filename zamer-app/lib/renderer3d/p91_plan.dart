import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/widgets.dart';
import '../services/plan_viewport_link.dart';
import '../models/models.dart';
import 'native_project_scene.dart';
import 'zamer_scene_geometry.dart';

/// North-up, in the same millimetre space as the editor hit targets.
/// Include the wall thickness outside the centre-line bounds.
class P91PlanFrame {
  P91PlanFrame(ZamerSceneBounds bounds, [this.objects = const []])
      : world = Rect.fromCenter(center: Offset(bounds.centerX, bounds.centerY),
          width: bounds.widthMm + 1000, height: bounds.depthMm + 1000);

  final Rect world;
  final List<ZamerObjectPlacement> objects;
  int get totalHeight => objects.isEmpty ? height : height * 2;

  Rect tile(int index) {
    final grid = math.sqrt(objects.length).ceil();
    final w = width ~/ grid, h = height ~/ grid;
    return Rect.fromLTWH((index % grid) * w.toDouble(),
        height + (index ~/ grid) * h.toDouble(), w.toDouble(), h.toDouble());
  }

  double get _scale => math.min(1920 / world.longestSide,
      math.sqrt(1850000 / (world.width * world.height)));
  int get width => math.max(1, (world.width * _scale).round());
  int get height => math.max(1, (world.height * _scale).round());

  Rect destination(PlanViewportSnapshot camera, Size size) => Rect.fromPoints(
      camera.worldToScreen(world.topLeft, size),
      camera.worldToScreen(world.bottomRight, size));

  String packet(ZamerSceneGeometry geometry) => NativeProjectScene.encode(
    geometry, topPlan: NativeProjectScene.topPlanCamera(
      PlanViewportSnapshot(centerXMm: world.center.dx, centerYMm: world.center.dy,
          pixelsPerMm: 1), world.size));

  static const _channel = MethodChannel('ru.zamer/render_lab');
  static String? _lastPacket;
  static ui.Image? _lastImage;
  static int _sequence = 0;
  Future<ui.Image> render(String scene) async {
    if (_lastPacket == scene && _lastImage != null) return _lastImage!.clone();
    final request = ++_sequence;
    final pixels = await _channel.invokeMethod<Uint8List>('renderPlanProjection',
        {'scene': scene, 'width': width, 'height': height})
        .timeout(const Duration(seconds: 18));
    if (pixels == null || pixels.length != width * totalHeight * 4) {
      throw StateError('Invalid P91 frame');
    }
    final result = Completer<ui.Image>();
    ui.decodeImageFromPixels(pixels, width, totalHeight, ui.PixelFormat.rgba8888,
        (image) => result.complete(image));
    final image = await result.future;
    if (request == _sequence) {
      _lastImage?.dispose();
      _lastPacket = scene;
      _lastImage = image.clone();
    }
    return image;
  }
}

class P91PlanPainter extends CustomPainter {
  P91PlanPainter(this.frame, this.image, this.camera, FloorPlan floor)
      : positions = {
          for (final o in floor.planObjects)
            if (o.layer != ProjectLayer.demolition)
              o.id: (Offset(o.xMm, o.yMm), o.rotationDeg * math.pi / 180),
        };
  final Map<String, (Offset, double)> positions;
  final P91PlanFrame frame;
  final ui.Image image;
  final PlanViewportSnapshot camera;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final paint = Paint()..filterQuality = FilterQuality.low;
    canvas.drawImageRect(image, Rect.fromLTWH(0, 0,
        image.width.toDouble(), frame.height.toDouble()),
        frame.destination(camera, size), paint);
    final items = frame.objects;
    final order = List.generate(items.length, (i) => i)..sort((i, j) {
      final a = items[i], b = items[j];
      final byTop = (a.elevationMm + a.heightMm).compareTo(b.elevationMm + b.heightMm);
      return byTop == 0 ? i.compareTo(j) : byTop;
    });
    for (final i in order) {
      final item = items[i];
      final current = positions[item.id];
      if (current == null) continue;
      final center = camera.worldToScreen(current.$1, size);
      final diagonal = math.sqrt(item.widthMm * item.widthMm + item.depthMm * item.depthMm);
      final radius = (diagonal * .55 + 20) * camera.pixelsPerMm;
      final target = Rect.fromCircle(center: Offset.zero, radius: radius);
      if (!(Offset.zero & size).overlaps(target.shift(center))) continue;
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(current.$2 - item.rotationRad);
      canvas.drawImageRect(image, frame.tile(i), target, paint);
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(P91PlanPainter oldDelegate) =>
      image != oldDelegate.image || camera != oldDelegate.camera ||
      !mapEquals(positions, oldDelegate.positions);
}
