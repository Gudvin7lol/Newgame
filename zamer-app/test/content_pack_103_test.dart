import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/renderer3d/model_asset_catalog.dart';

void main() {
  test('up/down sconce resolves to R3.1 wall fixture', () {
    final asset = ZamerModelAssetCatalog.byId('wall-sconce-updown')!;
    expect(asset.catalogId, 'zm_lt05');
    expect(asset.nativeWidthMm, 164);
    expect(asset.nativeDepthMm, 215);
    expect(asset.nativeHeightMm, 252);
    for(final lod in ZamerModelLod.values) {
      expect(File(asset.pathForLod(lod)).existsSync(), isTrue);
    }
  });

  test('3D page consumes shared master UI header', () {
    final source = File('lib/screens/floor_3d_screen.dart').readAsStringSync();
    expect(source, contains('ZMasterPageHeader('));
    expect(source, isNot(contains('class _ThreeDMasterHeader')));
    expect(source, contains("title: '3D'"));
  });
}
