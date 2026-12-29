import '../services/object_catalog.dart';

enum ZamerAssetCategory {
  seating,
  beds,
  tables,
  storage,
  kitchen,
  plumbing,
  appliances,
  openings,
  heating,
  lighting,
  decor,
}

class ZamerAssetSizeMm {
  const ZamerAssetSizeMm(this.width, this.depth, this.height);
  final double width;
  final double depth;
  final double height;
}

class ZamerCatalogAsset {
  const ZamerCatalogAsset({
    required this.id,
    required this.title,
    required this.category,
    required this.sizeMm,
    this.planCatalogId,
    this.preview2d,
    this.model3d,
    this.materialIds = const [],
  });

  final String id;
  final String title;
  final ZamerAssetCategory category;
  final ZamerAssetSizeMm sizeMm;

  /// Canonical id of the existing 2D object in ObjectCatalog. The 2D plan
  /// renderer already knows how to draw these objects, so we do not need a
  /// second raster preview just to connect the same item to its production GLB.
  final String? planCatalogId;

  /// Optional orthographic raster preview for assets that cannot yet be drawn
  /// by the live 2D plan renderer.
  final String? preview2d;

  /// Production GLB. Null means that the matching model is still being prepared.
  final String? model3d;

  /// PBR material presets allowed for this asset.
  final List<String> materialIds;

  bool get has2dSource => planCatalogId != null || preview2d != null;
  bool get hasLinked2d3d => has2dSource && model3d != null;
}

class ZamerPbrMaterial {
  const ZamerPbrMaterial({
    required this.id,
    required this.title,
    required this.realWorldTileMm,
    required this.baseColor,
    required this.normal,
    required this.roughness,
    this.height,
    this.ao,
    this.metallic,
  });

  final String id;
  final String title;

  /// Physical repeat size. Renderer must use this instead of stretching one
  /// texture over an entire wall or floor.
  final double realWorldTileMm;
  final String baseColor;
  final String normal;
  final String roughness;
  final String? height;
  final String? ao;
  final String? metallic;
}

/// Canonical bridge between the approved 2D furnishing catalogue and the GLBs
/// used by the live 3D renderer. Production models with authored LOD chains are
/// all registered here so catalogue, room renderer and tests share one source
/// of truth instead of relying on a second implicit filename convention.
abstract final class ZamerProductionCatalog {
  static final assets = List<ZamerCatalogAsset>.unmodifiable(
    ObjectCatalog.items.map((item) => ZamerCatalogAsset(
      id: item.id, title: item.name, planCatalogId: item.id,
      sizeMm: ZamerAssetSizeMm(item.widthMm, item.depthMm, item.heightMm),
      model3d: 'assets/models/zamer_catalog/${item.id}.glb',
      category: switch (item.group) {
        'Мягкая мебель' => ZamerAssetCategory.seating,
        'Кровати' => ZamerAssetCategory.beds,
        'Столы и стулья' => ZamerAssetCategory.tables,
        'Хранение' => ZamerAssetCategory.storage,
        'Кухня' => ZamerAssetCategory.kitchen,
        'Сантехника' => ZamerAssetCategory.plumbing,
        'Двери и окна' => ZamerAssetCategory.openings,
        'Инженерия' => ZamerAssetCategory.heating,
        'Бытовая техника' => ZamerAssetCategory.appliances,
        'Освещение' => ZamerAssetCategory.lighting,
        _ => ZamerAssetCategory.decor,
      },
    )),
  );

  static const materials = <ZamerPbrMaterial>[];

  static ZamerCatalogAsset? byId(String id) {
    for (final asset in assets) {
      if (asset.id == id) return asset;
    }
    return null;
  }

  static ZamerCatalogAsset? byPlanCatalogId(String catalogId) {
    if (catalogId.isEmpty) return null;
    for (final asset in assets) {
      if (asset.planCatalogId == catalogId) return asset;
    }
    return null;
  }

  static Iterable<ZamerCatalogAsset> get linked2d3d =>
      assets.where((asset) => asset.hasLinked2d3d);
}
