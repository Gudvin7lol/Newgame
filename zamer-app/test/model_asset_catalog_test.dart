import 'dart:io';


import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/renderer3d/model_asset_catalog.dart';
import 'package:zamer_app/services/object_catalog.dart';

void main() {
  test('every current catalog item has a safe bundled GLB asset', () {
    for (final item in ObjectCatalog.items) {
      final model = ZamerModelAssetCatalog.byId(item.id);
      expect(model, isNotNull, reason: 'No safe model mapping for ${item.id}');
      expect(
        File(model!.assetPath).existsSync(),
        isTrue,
        reason: 'Missing GLB file for ${item.id}: ${model.assetPath}',
      );
      expect(model.hasRenderableDimensions, isTrue);
      if (!ZamerModelAssetCatalog.productionLodIds.contains(item.id)) {
        expect(model.nativeWidthMm, item.widthMm);
        expect(model.nativeDepthMm, item.depthMm);
        expect(model.nativeHeightMm, item.heightMm);
      }
    }
  });

  test('R3.1 contains only current assets and safe saved-project aliases', () {
    expect(ObjectCatalog.items, hasLength(157));
    expect(ObjectCatalog.items.map((e) => e.id).toSet(), hasLength(157));
    expect(ObjectCatalog.replacements, hasLength(92));
    for (final item in ObjectCatalog.items) {
      expect(item.id, startsWith('zm_'));
      final model = ZamerModelAssetCatalog.byId(item.id)!;
      expect(model.yawCorrectionRad, 0);
      for (final level in ZamerModelLod.values) {
        expect(model.pathForLod(level), 'assets/models/zamer_catalog/${item.id}.glb');
      }
    }
    for (final alias in ObjectCatalog.replacements.entries) {
      final current = ZamerModelAssetCatalog.byId(alias.value);
      expect(current, isNotNull);
      expect(ZamerModelAssetCatalog.byId(alias.key), same(current));
      expect(ObjectCatalog.byId(alias.key).id, alias.key);
    }
    for (final id in ['column-400','beam-2000','duct-box-600']) {
      expect(ObjectCatalog.byId(id).id, id);
      expect(ZamerModelAssetCatalog.byId(id), isNull);
    }
  });

  test('legacy assets fall back safely when an LOD is unavailable', () {
    const model = ZamerModelAsset(
      catalogId: 'legacy',
      assetPath: 'legacy.glb',
      nativeWidthMm: 500,
      nativeDepthMm: 500,
      nativeHeightMm: 500,
    );
    expect(model.hasCompleteLodChain, isFalse);
    expect(model.pathForLod(ZamerModelLod.lod0), 'legacy.glb');
    expect(model.pathForLod(ZamerModelLod.lod1), 'legacy.glb');
    expect(model.pathForLod(ZamerModelLod.lod2), 'legacy.glb');
    expect(model.yawCorrectionRad, 0);
  });

  test('unknown catalogue id does not produce a GLB asset', () {
    expect(ZamerModelAssetCatalog.byId('missing-model-id'), isNull);
  });

  test('dimension guard rejects invalid values before GPU scaling', () {
    const zero = ZamerModelAsset(
      catalogId: 'zero',
      assetPath: 'zero.glb',
      nativeWidthMm: 0,
      nativeDepthMm: 500,
      nativeHeightMm: 500,
    );
    const negative = ZamerModelAsset(
      catalogId: 'negative',
      assetPath: 'negative.glb',
      nativeWidthMm: 500,
      nativeDepthMm: -1,
      nativeHeightMm: 500,
    );
    const infinite = ZamerModelAsset(
      catalogId: 'infinite',
      assetPath: 'infinite.glb',
      nativeWidthMm: 500,
      nativeDepthMm: double.infinity,
      nativeHeightMm: 500,
    );

    expect(zero.hasRenderableDimensions, isFalse);
    expect(negative.hasRenderableDimensions, isFalse);
    expect(infinite.hasRenderableDimensions, isFalse);
  });
}
