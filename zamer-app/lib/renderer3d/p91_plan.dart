import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import '../services/plan_viewport_link.dart';
import 'native_project_scene.dart';
import 'zamer_scene_geometry.dart';

/// North-up, in the same millimetre space as the editor hit targets.
/// Include the wall thickness outside the centre-line bounds.
class P91PlanFrame {
  P91PlanFrame(ZamerSceneBounds bounds)
      : world = Rect.fromCenter(center: Offset(bounds.centerX, bounds.centerY),
          width: bounds.widthMm + 1000, height: bounds.depthMm + 1000);

  final Rect world;
  double get _scale => math.min(2400 / world.longestSide,
      math.sqrt(4000000 / (world.width * world.height)));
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
        .timeout(const Duration(seconds: 12));
    if (pixels == null || pixels.length != width * height * 4) {
      throw StateError('Invalid P91 frame');
    }
    final result = Completer<ui.Image>();
    ui.decodeImageFromPixels(pixels, width, height, ui.PixelFormat.rgba8888,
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
  const P91PlanPainter(this.frame, this.image, this.camera);
  final P91PlanFrame frame;
  final ui.Image image;
  final PlanViewportSnapshot camera;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawImageRect(image, Rect.fromLTWH(0, 0,
        image.width.toDouble(), image.height.toDouble()),
        frame.destination(camera, size), Paint()..filterQuality = FilterQuality.medium);
    canvas.restore();
  }

  @override
  bool shouldRepaint(P91PlanPainter oldDelegate) =>
      image != oldDelegate.image || camera != oldDelegate.camera;
}
