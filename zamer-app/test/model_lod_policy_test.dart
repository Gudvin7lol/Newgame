import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/renderer3d/model_asset_catalog.dart';
import 'package:zamer_app/renderer3d/model_lod_policy.dart';

void main() {
  const fixture = ZamerModelAsset(catalogId: 'fixture', assetPath: 'full.glb',
    nativeWidthMm: 800, nativeDepthMm: 800, nativeHeightMm: 850,
    lod1AssetPath: 'mid.glb', lod2AssetPath: 'low.glb');
  test(
    'photo render uses LOD0 while dense interactive scenes use lower LODs',
    () {
      const ZamerModelAsset? asset = fixture;
      expect(asset, isNotNull);
      final model = asset!;
      expect(model.hasCompleteLodChain, isTrue);

      expect(
        ZamerModelLodPolicy.pathFor(
          asset: model,
          visibleObjectCount: 40,
          photoQuality: true,
          walkMode: false,
        ),
        model.assetPath,
      );
      expect(
        ZamerModelLodPolicy.pathFor(
          asset: model,
          visibleObjectCount: 40,
          photoQuality: false,
          walkMode: false,
        ),
        model.lod2AssetPath,
      );
      expect(
        ZamerModelLodPolicy.pathFor(
          asset: model,
          visibleObjectCount: 16,
          photoQuality: false,
          walkMode: false,
        ),
        model.lod1AssetPath,
      );
      expect(
        ZamerModelLodPolicy.pathFor(
          asset: model,
          visibleObjectCount: 12,
          photoQuality: false,
          walkMode: false,
        ),
        model.assetPath,
      );
    },
  );

  test('walk mode never changes the realtime model path', () {
    const ZamerModelAsset? asset = fixture;
    expect(asset, isNotNull);
    final model = asset!;

    for (final count in <int>[1, 16, 40]) {
      final overview = ZamerModelLodPolicy.pathFor(
        asset: model,
        visibleObjectCount: count,
        photoQuality: false,
        walkMode: false,
      );
      final walk = ZamerModelLodPolicy.pathFor(
        asset: model,
        visibleObjectCount: count,
        photoQuality: false,
        walkMode: true,
      );
      expect(walk, overview, reason: 'object count $count must keep one realtime LOD');
    }
  });

  test('performance mode always chooses LOD2 while photo still wins', () {
    const ZamerModelAsset? asset = fixture;
    expect(asset, isNotNull);
    final model = asset!;

    expect(
      ZamerModelLodPolicy.pathFor(
        asset: model,
        visibleObjectCount: 1,
        photoQuality: false,
        walkMode: true,
        performanceMode: true,
      ),
      model.lod2AssetPath,
    );
    expect(
      ZamerModelLodPolicy.pathFor(
        asset: model,
        visibleObjectCount: 1,
        photoQuality: true,
        walkMode: true,
        performanceMode: true,
      ),
      model.assetPath,
    );
  });
}
