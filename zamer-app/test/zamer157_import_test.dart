import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/services/object_catalog.dart';
import '../lib/renderer3d/model_asset_catalog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Zamer 157 model, size and image paths', () async {
    final data = jsonDecode(await rootBundle.loadString('assets/zamer157/catalog.json')) as Map;
    final items = data['items'] as List;
    expect(items.length, 157);
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final paths = manifest.listAssets().toSet();
    for (final m in items) {
      final item = ObjectCatalog.byId(m['id'] as String);
      expect(item.id, m['id']);
      expect([item.widthMm, item.depthMm, item.heightMm],
        [m['widthMm'], m['depthMm'], m['heightMm']]);
      expect(ZamerModelAssetCatalog.byId(item.id)?.assetPath, m['assetPath']);
      for (final key in ['assetPath','thumbnail','photo']) {
        expect(paths.contains(m[key]), isTrue, reason: m[key].toString());
      }
    }
  });
}
