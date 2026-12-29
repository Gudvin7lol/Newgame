import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/production_asset_catalog.dart';
import 'package:zamer_app/renderer3d/model_asset_catalog.dart';
import 'package:zamer_app/services/generated_material_ids.dart';
import 'package:zamer_app/services/material_catalog.dart';
import 'package:zamer_app/services/object_catalog.dart';

void main() {
  test('generated ZAMER materials are installable runtime assets', () {
    final generated = <VisualMaterialPreset>[
      ...MaterialCatalog.generatedV1,
      ...MaterialCatalog.runtimeV4,
    ];
    expect(generated.length, GeneratedMaterialIds.all.length);
    final ids = generated.map((e) => e.id).toSet();
    expect(ids, GeneratedMaterialIds.all);

    for (final preset in generated) {
      final asset = preset.textureAsset;
      expect(asset, isNotNull, reason: 'No texture for ${preset.id}');
      expect(
        asset!.startsWith('assets/textures/'),
        isTrue,
        reason:
            'Generated texture is outside bundled texture assets: ${preset.id}',
      );
      expect(File(asset).existsSync(), isTrue, reason: 'Missing $asset');
      expect(
        preset.roughness,
        isNotNull,
        reason: 'No roughness for ${preset.id}',
      );
    }
  });

  test('only the 157 R3.1 GLBs are present in the model directory', () {
    final shipped = Directory('assets/models/zamer_catalog').listSync()
        .whereType<File>().where((f) => f.path.endsWith('.glb')).map((f) => f.path).toSet();
    expect(shipped, hasLength(157));
    expect(shipped, ObjectCatalog.items.map((i) => ZamerModelAssetCatalog.byId(i.id)!.assetPath).toSet());
  });

  test('production links approved 2D objects to exact production GLBs', () {
    final linked = ZamerProductionCatalog.linked2d3d.toList(growable: false);
    expect(linked, isNotEmpty);
    expect(
      linked.length,
      greaterThanOrEqualTo(ZamerModelAssetCatalog.productionLodIds.length),
      reason: 'Production bridge must grow with the approved 3D library',
    );

    for (final production in linked) {
      final planId = production.planCatalogId!;
      final planItem = ObjectCatalog.items.singleWhere(
        (item) => item.id == planId,
        orElse: () => throw StateError('Missing 2D catalog item $planId'),
      );
      final model = ZamerModelAssetCatalog.byId(planId);

      expect(model, isNotNull, reason: 'No 3D resolver entry for $planId');
      expect(
        model!.assetPath,
        production.model3d,
        reason: '$planId does not resolve through production catalog',
      );
      expect(
        File(production.model3d!).existsSync(),
        isTrue,
        reason: 'Missing production GLB for ${production.id}',
      );
      expect(production.sizeMm.width, planItem.widthMm);
      expect(production.sizeMm.depth, planItem.depthMm);
      expect(production.sizeMm.height, planItem.heightMm);
      expect(ZamerProductionCatalog.byId(production.id), same(production));
      expect(ZamerProductionCatalog.byPlanCatalogId(planId), same(production));
    }
  });

  test('catalog thumbnails render production models from richer LOD1', () {
    final source = File('lib/widgets/model_thumbnail.dart').readAsStringSync();
    expect(source.contains('asset.hasLod1'), isTrue);
    expect(source.contains('ZamerModelLod.lod1'), isTrue);
    expect(source.contains("'3D'"), isTrue);
  });
}
