import 'dart:convert';
import 'dart:ui' show Size;
import '../services/plan_viewport_link.dart';

import 'zamer_scene_geometry.dart';
import 'model_asset_catalog.dart';
import '../services/material_catalog.dart';
import '../services/object_catalog.dart';

/// Versioned, engine-neutral snapshot. Plan X/Y become native X/Z;
/// elevation is native Y. All distances in this packet are millimetres.
/// The native consumer must convert units exactly once.
class NativeProjectScene {
  static const schemaVersion = 1;

  /// Zero in persisted finish settings means use the catalog's natural color.
  /// Opaque black (0xff000000) remains a valid explicitly selected color.
  static int resolveMaterialColor(int argb, String materialId) =>
      argb == 0 ? MaterialCatalog.byId(materialId).color.toARGB32() : argb;

  /// The shipped bed-160 low-poly GLB faces opposite its plan artwork.
  /// Keep the correction local to the native LOD2 snapshot; do not rotate the
  /// saved object or change the shared catalog's legacy renderer convention.
  static double nativeModelYaw(ZamerModelAsset model) =>
      model.catalogId == 'bed-160' ? 0 : model.yawCorrectionRad;

  /// Exact camera contract for an embedded native plan viewport.
  /// Extents are world millimetres, independent of device pixel density.
  static Map<String, dynamic> topPlanCamera(
      PlanViewportSnapshot camera, Size viewport) {
    if (!camera.valid || !viewport.width.isFinite ||
        !viewport.height.isFinite || viewport.width <= 0 ||
        viewport.height <= 0) {
      throw ArgumentError('Invalid orthographic plan viewport');
    }
    final extent = camera.visibleWorldMm(viewport);
    return {
      'center': [camera.centerXMm, camera.centerYMm],
      'width': extent.width,
      'height': extent.height,
      'northUp': true,
      'hideCeiling': true,
    };
  }

  static String encode(ZamerSceneGeometry scene, {
    Map<String, dynamic>? elevation,
    Map<String, dynamic>? topPlan,
  }) => jsonEncode({
    if (topPlan != null) 'topPlanView': topPlan,
    if (elevation != null) 'elevationView': elevation,
    'version': schemaVersion,
    'units': 'mm',
    'axes': 'planXZ_heightY',
    'bounds': [scene.bounds.minX, scene.bounds.minY,
      scene.bounds.maxX, scene.bounds.maxY],
    'floors': scene.floors.map((f) => {
      'roomKey': f.roomKey,
      'polygon': f.polygonMm.map((p) => [p.x, p.y]).toList(),
      'material': f.materialId, 'mode': f.materialMode,
      'tint': resolveMaterialColor(f.tintArgb, f.materialId),
      'ceilingMaterial': f.ceilingMaterialId,
      'ceilingColor': resolveMaterialColor(f.ceilingColorArgb, f.ceilingMaterialId),
      'ceilingHeight': f.ceilingHeightMm,
      'directionDeg': f.directionDeg, 'anchor': [f.anchorXMm, f.anchorYMm],
      'tileSize': [f.tileWidthMm, f.tileHeightMm],
      'plankSize': [f.plankLengthMm, f.plankWidthMm],
      'laminatePattern': f.laminatePattern, 'laminateOffsetMode': f.laminateOffsetMode,
      'laminateOffset': [f.laminateOffsetXMm, f.laminateOffsetYMm],
      'tilePattern': f.tilePattern, 'tileOffset': [f.tileOffsetXMm, f.tileOffsetYMm],
      'grout': f.groutMm, 'sharedFloorGroup': f.sharedFloorGroup,
    }).toList(),
    'walls': scene.walls.map((w) => {
      'wallId': w.wallId, 'center': [w.centerXMm, w.centerYMm],
      'angleRad': w.angleRad, 'length': w.lengthMm, 'thickness': w.thicknessMm,
      'bottom': w.bottomMm, 'height': w.heightMm, 'textureStart': w.textureStartMm,
      'material': w.materialId, 'tileMaterial': w.tileMaterialId,
      'tileEnabled': w.tileEnabled, 'tileSize': [w.tileWidthMm, w.tileHeightMm],
      'tileOffset': [w.tileOffsetXMm, w.tileOffsetYMm], 'tileMirrored': w.tileMirrored,
      'color': resolveMaterialColor(w.wallColorArgb, w.materialId),
      'tileTint': resolveMaterialColor(w.tileTintArgb, w.tileMaterialId),
      'finishes': w.finishes.map((f) => {
        'roomKey': f.roomKey, 'side': f.sideSign, 'material': f.materialId,
        'tileMaterial': f.tileMaterialId, 'tileEnabled': f.tileEnabled,
        'tileSize': [f.tileWidthMm, f.tileHeightMm],
        'tileOffset': [f.tileOffsetXMm, f.tileOffsetYMm],
        'tileMirrored': f.tileMirrored, 'tileRotated': f.tileRotated,
        'grout': f.groutMm,
        'color': resolveMaterialColor(f.wallColorArgb, f.materialId),
        'tileTint': resolveMaterialColor(f.tileTintArgb, f.tileMaterialId),
      }).toList(),
    }).toList(),
    'objects': scene.objects.map((o) {
      final model = ZamerModelAssetCatalog.byId(o.catalogId);
      return {
      if (ObjectCatalog.byId(o.catalogId).id == o.catalogId) 'label': ObjectCatalog.byId(o.catalogId).name,
      if(o.finish.isNotEmpty)'finish':o.finish,
      if(o.topFinish.isNotEmpty)'topFinish':o.topFinish,
      if(o.baseFinish.isNotEmpty)'baseFinish':o.baseFinish,
      'id': o.id, 'catalogId': o.catalogId, 'type': o.type.name,
      'center': [o.xMm, o.yMm], 'size': [o.widthMm, o.heightMm, o.depthMm],
      'elevation': o.elevationMm, 'angleRad': o.rotationRad,
      if (model != null) 'modelAsset': model.pathForLod(ZamerModelLod.lod2),
      if (model != null) 'modelYaw': nativeModelYaw(model),
      };
    }).toList(),
    'openings': scene.openings.map((o) => {
      if (ObjectCatalog.fitsOpening(o.openingModelId,o.type))
        'modelAsset': ZamerModelAssetCatalog.byId(o.openingModelId)?.pathForLod(ZamerModelLod.lod2),
      'id': o.id, 'wallId': o.wallId, 'type': o.type.name,
      'center': [o.xMm, o.yMm], 'width': o.widthMm, 'height': o.heightMm,
      'exterior': o.exterior, 'sillHeight': o.sillHeightMm, 'thickness': o.wallThicknessMm,
      'angleRad': o.rotationRad, 'doorSwing': o.doorSwing.name,'construction':o.construction.name,'panes':o.panes,
    }).toList(),
    'switchKeys': scene.switchKeys,
    'electrical': scene.electrical.map((e) => {
      'id': e.id, 'wallId': e.wallId, 'type': e.type.name,
      'center': [e.xMm, e.yMm], 'height': e.heightMm,
      'angleRad': e.rotationRad, 'wallSide': e.wallSide,
      'thickness': e.wallThicknessMm,
      'modules': e.modules.map((m) => m.name).toList(),
      'frameVertical': e.frameVertical, 'modulePitch': e.modulePitchMm, 'powerW': e.powerW,
    }).toList(),
  });
}
