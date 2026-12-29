import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

import '../design_system/zamer_tokens.dart';
import '../renderer3d/model_asset_catalog.dart';
import 'zamer157_photo.dart';

/// Cached still preview rendered from the same bundled GLB used by the room.
///
/// A live SceneView in every catalogue cell is needlessly expensive on a phone.
/// Production models render from LOD1 for a visibly richer catalogue preview;
/// legacy objects and very large libraries still fall back safely.
class ZamerModelThumbnail extends StatelessWidget {
  const ZamerModelThumbnail({
    super.key,
    required this.catalogId,
    required this.size,
    required this.fallback,
  });

  final String catalogId;
  final double size;
  final Widget fallback;

  static final Map<String, Future<Uint8List?>> _cache =
      <String, Future<Uint8List?>>{};
  static Future<void> _renderQueue = Future<void>.value();

  static Future<Uint8List?> _enqueueRender(String catalogId) {
    final result = Completer<Uint8List?>();
    _renderQueue = _renderQueue.then((_) async {
      result.complete(await _render(catalogId));
    });
    return result.future;
  }

  static Future<Uint8List?> _render(String catalogId) async {
    if (!ui.ImageFilter.isShaderFilterSupported) return null;
    final asset = ZamerModelAssetCatalog.byId(catalogId);
    if (asset == null) return null;
    try {
      await Scene.initializeStaticResources();
      final scene = Scene();
      scene.environmentSettings = EnvironmentSettings(
        toneMapping: ToneMappingMode.pbrNeutral,
        environmentIntensity: 0.94,
        exposure: 1.02,
        ambientOcclusionEnabled: false,
        screenSpaceReflectionsEnabled: false,
        bloomEnabled: false,
        vignetteEnabled: false,
        autoExposureEnabled: false,
      );
      scene.antiAliasingMode = AntiAliasingMode.auto;
      scene.environmentIntensity = 0.94;
      scene.directionalLight = DirectionalLight(
        direction: vm.Vector3(-0.45, -1.0, -0.35)..normalize(),
        color: vm.Vector3(1.0, 0.97, 0.92),
        intensity: 2.2,
        castsShadow: false,
        cacheStaticShadows: false,
        shadowMapResolution: 256,
        shadowMaxDistance: 10,
        shadowSoftness: 0.16,
      );

      // LOD2 was intentionally tiny for distant scene objects, but using it in
      // the catalogue threw away the details we spent time modelling. LOD1 is
      // still mobile-friendly and is rendered only once into the thumbnail
      // cache, so it is the right trade-off here.
      final previewLod = asset.hasLod1
          ? ZamerModelLod.lod1
          : ZamerModelLod.lod2;
      final model = await Node.fromGlbAsset(asset.pathForLod(previewLod));
      final bounds = model.combinedLocalBounds;
      if (bounds == null) return null;

      final width = (bounds.max.x - bounds.min.x).abs();
      final height = (bounds.max.y - bounds.min.y).abs();
      final depth = (bounds.max.z - bounds.min.z).abs();
      final maxDimension = [width, height, depth]
          .where((value) => value.isFinite && value > 0.0001)
          .fold<double>(0, math.max);
      if (maxDimension <= 0) return null;

      const normalizedSpan = 1.72;
      final scale = normalizedSpan / maxDimension;
      final scaledHeight = math.max(0.06, height * scale);
      final target = vm.Vector3(0, scaledHeight * .46, 0);
      model
        ..scale = vm.Vector3.all(scale)
        ..position = vm.Vector3(
          -bounds.center.x * scale,
          -bounds.min.y * scale,
          -bounds.center.z * scale,
        )
        ..rotation = vm.Quaternion.axisAngle(
          vm.Vector3(0, 1, 0),
          asset.yawCorrectionRad + 0.55,
        );
      scene.add(model);

      const fov = 34 * math.pi / 180;
      final radius = normalizedSpan * .56;
      final distance = radius / math.tan(fov / 2) * 1.14;
      final viewDirection = vm.Vector3(1.45, .92, 1.8)..normalize();
      final camera = PerspectiveCamera(
        fovRadiansY: fov,
        position: target + viewDirection * distance,
        target: target,
        up: vm.Vector3(0, 1, 0),
        fovNear: 0.01,
        fovFar: 25,
      );

      const pixels = 256;
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      final rect = ui.Rect.fromLTWH(0, 0, pixels.toDouble(), pixels.toDouble());
      canvas.drawRRect(
        ui.RRect.fromRectAndRadius(rect, const ui.Radius.circular(24)),
        ui.Paint()
          ..shader = ui.Gradient.linear(
            const ui.Offset(0, 0),
            ui.Offset(pixels.toDouble(), pixels.toDouble()),
            const <Color>[ZamerColors.surfaceHigh, ZamerColors.surfaceLow],
          ),
      );

      final shadowRect = ui.Rect.fromCenter(
        center: const ui.Offset(pixels * .51, pixels * .73),
        width: pixels * .55,
        height: pixels * .14,
      );
      canvas.drawOval(
        shadowRect,
        ui.Paint()
          ..shader = ui.Gradient.radial(
            shadowRect.center,
            shadowRect.width * .48,
            const <Color>[Color(0x55000000), Color(0x00000000)],
          ),
      );

      scene.render(camera, canvas, viewport: rect, pixelRatio: 1);
      final picture = recorder.endRecording();
      final image = await picture.toImage(pixels, pixels);
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        return data?.buffer.asUint8List();
      } finally {
        image.dispose();
      }
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (catalogId.startsWith('zm_')) {
      return Zamer157Photo(id: catalogId, side: size, fallback: fallback);
    }
    final future = _cache.putIfAbsent(
      catalogId,
      () => _enqueueRender(catalogId),
    );
    final production = ZamerModelAssetCatalog.productionLodIds.contains(
      catalogId,
    );
    return SizedBox.square(
      dimension: size,
      child: FutureBuilder<Uint8List?>(
        future: future,
        builder: (context, snapshot) {
          final bytes = snapshot.data;
          final loading = snapshot.connectionState != ConnectionState.done;
          if (bytes == null || bytes.isEmpty) {
            return Stack(
              fit: StackFit.expand,
              children: [
                fallback,
                if (loading)
                  Positioned(
                    top: 6,
                    right: 6,
                    child: Container(
                      width: 22,
                      height: 22,
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        color: ZamerColors.surfaceHighest.withValues(alpha: .9),
                        borderRadius: BorderRadius.circular(ZamerRadius.sm),
                        border: Border.all(color: ZamerColors.outlineSoft),
                      ),
                      child: const CircularProgressIndicator(strokeWidth: 1.5),
                    ),
                  ),
              ],
            );
          }
          return Stack(
            fit: StackFit.expand,
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                child: ClipRRect(
                  key: ValueKey(catalogId),
                  borderRadius: BorderRadius.circular(ZamerRadius.md),
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      color: ZamerColors.surfaceHigh,
                    ),
                    child: Image.memory(
                      bytes,
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                      filterQuality: FilterQuality.high,
                    ),
                  ),
                ),
              ),
              if (production)
                Positioned(
                  top: 6,
                  left: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: ZamerColors.surfaceHighest.withValues(alpha: .90),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: ZamerColors.accent),
                    ),
                    child: Text(
                      '3D',
                      style: ZamerTypography.caption.copyWith(
                        color: ZamerColors.accent,
                        fontSize: 8,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
