import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import '../lib/scan/scan_color_view.dart';
void main(){
  test('reads binary xyz and actual RGB',(){
    final header=utf8.encode('ply\nformat binary_little_endian 1.0\nelement vertex 1\nproperty float x\nproperty float y\nproperty float z\nproperty uchar red\nproperty uchar green\nproperty uchar blue\nend_header\n');
    final payload=ByteData(15)..setFloat32(0,1.25,Endian.little)..setFloat32(4,2,Endian.little)..setFloat32(8,-3,Endian.little);
    payload.setUint8(12,120);payload.setUint8(13,40);payload.setUint8(14,230);
    final bytes=Uint8List.fromList([...header,...payload.buffer.asUint8List()]);
    final p=parseColorPly(bytes).single;
    expect(p.x,1.25);expect(p.z,-3);expect(p.rgb,0xff7828e6);
    expect(()=>parseColorPly(bytes.sublist(0,bytes.length-1)),throwsFormatException);
  });
}
