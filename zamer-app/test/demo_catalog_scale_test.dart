import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/renderer3d/model_asset_catalog.dart';
import 'package:zamer_app/services/demo_project_factory.dart';

void main() {
  test('demo uses actual R3.1 sizes including the mixer and cooktop', () {
    final objects = DemoProjectFactory.create().floors.single.planObjects;
    final byId = {for (final object in objects) object.id: object};
    for (final id in [
      'bed', 'bed-wardrobe', 'sofa', 'living-tv', 'kitchen-sink',
      'kitchen-oven', 'fridge', 'dining-table', 'toilet', 'sink', 'shower',
      'chair-1', 'chair-2', 'chair-3', 'chair-4',
    ]) {
      final item = byId[id]!;
      final model = ZamerModelAssetCatalog.byId(item.catalogId)!;
      expect([item.widthMm, item.depthMm, item.heightMm],
          [model.nativeWidthMm, model.nativeDepthMm, model.nativeHeightMm],
          reason: id);
    }
    final sink = byId['kitchen-sink']!;
    final oven = byId['kitchen-oven']!;
    expect(sink.rotationDeg, 270);
    expect(oven.rotationDeg, 270);
    expect(sink.yMm + sink.widthMm / 2, oven.yMm - oven.widthMm / 2);
    expect(sink.xMm, oven.xMm);
    final bed = byId['bed']!;
    final wardrobe = byId['bed-wardrobe']!;
    expect(wardrobe.yMm - wardrobe.depthMm / 2 -
        (bed.yMm + bed.depthMm / 2), greaterThan(400));
    expect(byId['sink']!.elevationMm, 655);
  });
}
