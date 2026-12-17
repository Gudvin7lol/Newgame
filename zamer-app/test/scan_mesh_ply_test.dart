import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import '../lib/scan/scan_mesh_view.dart';
void main(){
  test('reads triangle and rejects invalid indices',(){
    final header=utf8.encode('ply\nformat binary_little_endian 1.0\nelement vertex 3\nproperty float x\nproperty float y\nproperty float z\nproperty uchar red\nproperty uchar green\nproperty uchar blue\nelement face 1\nproperty list uchar int vertex_indices\nend_header\n');
    final d=ByteData(58);
    d.setFloat32(15,1,Endian.little);d.setFloat32(34,1,Endian.little);
    d.setUint8(45,3);d.setInt32(46,0,Endian.little);d.setInt32(50,1,Endian.little);d.setInt32(54,2,Endian.little);
    Uint8List payload()=>Uint8List.fromList([...header,...d.buffer.asUint8List()]);
    expect(parseScanMesh(payload()).faces.single,(0,1,2));
    d.setInt32(54,3,Endian.little);
    expect(()=>parseScanMesh(payload()),throwsFormatException);
  });
}
