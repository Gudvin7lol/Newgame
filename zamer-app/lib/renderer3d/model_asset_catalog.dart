import '../models/production_asset_catalog.dart';
import '../services/object_catalog.dart';

enum ZamerModelLod { lod0, lod1, lod2 }

class ZamerModelAsset {
  const ZamerModelAsset({
    required this.catalogId,
    required this.assetPath,
    required this.nativeWidthMm,
    required this.nativeDepthMm,
    required this.nativeHeightMm,
    this.lod1AssetPath,
    this.lod2AssetPath,
    this.yawCorrectionRad = 0,
  });

  final String catalogId;
  final String assetPath;
  final String? lod1AssetPath;
  final String? lod2AssetPath;
  final double nativeWidthMm, nativeDepthMm, nativeHeightMm;
  final double yawCorrectionRad;

  bool get hasRenderableDimensions =>
      nativeWidthMm.isFinite &&
      nativeDepthMm.isFinite &&
      nativeHeightMm.isFinite &&
      nativeWidthMm > 0 &&
      nativeDepthMm > 0 &&
      nativeHeightMm > 0;

  bool get hasLod1 => lod1AssetPath != null;
  bool get hasLod2 => lod2AssetPath != null;
  bool get hasCompleteLodChain => hasLod1 && hasLod2;

  String pathForLod(ZamerModelLod lod) => switch (lod) {
    ZamerModelLod.lod0 => assetPath,
    ZamerModelLod.lod1 => lod1AssetPath ?? assetPath,
    ZamerModelLod.lod2 => lod2AssetPath ?? lod1AssetPath ?? assetPath,
  };
}

class ZamerModelAssetCatalog {
  // CI fills these sets from the generated index patches. Development
  // checkouts keep using the normal GLB without optional assets.
  static const mediumIds = <String>{};
  static const lowIds = <String>{};
  static int indexLevel(String id,int count) {
    if (count>=40 && lowIds.contains(id)) return 2;
    if (count>=16 && mediumIds.contains(id)) return 1;
    return 0;
  }
  static const productionLodIds = <String>{};
  static final _models = <String,ZamerModelAsset>{
    for (final entry in ZamerProductionCatalog.linked2d3d)
      entry.id: ZamerModelAsset(
        catalogId: entry.id, assetPath: entry.model3d!,
        nativeWidthMm: entry.sizeMm.width,
        nativeDepthMm: entry.sizeMm.depth,
        nativeHeightMm: entry.sizeMm.height,
      ),
  };
  static ZamerModelAsset? byId(String id) =>
      _models[ObjectCatalog.replacements[id] ?? id];
}
