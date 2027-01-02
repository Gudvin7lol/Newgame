import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/renderer3d/scene_commit.dart';
import 'package:zamer_app/renderer3d/catalog_bytes.dart';

void main() {
  test('failed attachment restores all previous nodes in order', () {
    final active=['wall','sofa'];
    final previous=active.toList();
    expect(()=>commitScene<String>(previous,['floor','bad'],active.clear,(item){
      if(item=='bad') throw StateError('failed');
      active.add(item);
    }),throwsStateError);
    expect(active,previous);
    commitScene<String>(previous,['chair'],active.clear,active.add);
    expect(active,['chair']);
  });
  test('shared image insertion reconstructs bytes without changing source',() async {
    final source=Uint8List.fromList([
      90,77,80,49, 7,0,0,0, 1,0,0,0, 2,0,0,0, 3,0,0,0, 8,0,0,0, 1,2,6,7,
    ]);
    final data=await CatalogBytes.unpack(source,(name)async{
      expect(name,'t8.bin');
      return Uint8List.fromList([3,4,5]);
    });
    expect(data,[1,2,3,4,5,6,7]);
    expect(CatalogBytes.applyPatch(data,Uint8List.fromList([2,0,0,0,2,0,0,0,9,8])),[1,2,9,8,5,6,7]);
    expect(data,[1,2,3,4,5,6,7]);
  });
}
