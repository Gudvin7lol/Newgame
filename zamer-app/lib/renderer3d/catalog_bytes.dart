import 'dart:typed_data';
import 'package:flutter/services.dart';

/// Shared images are copied into their exact original GLB byte ranges.
/// Unpacked developer builds go through unchanged.
class CatalogBytes {
  static const shared = 'assets/zamer157/shared/';
  static Future<Uint8List> _read(String path) async {
    final data = await rootBundle.load(path);
    return Uint8List.sublistView(data);
  }

  static Future<Uint8List> unpack(Uint8List data,
      Future<Uint8List> Function(String) read) async {
    final src = ByteData.sublistView(data);
    int word(int pos) => src.getUint32(pos,Endian.little);
    if (word(0) == 0x46546c67) return data;
    if (word(0) != 0x31504d5a || word(4)>64*1024*1024 || word(8)>4096) {
      throw const FormatException('Неверный пакет модели');
    }
    final result=Uint8List(word(4));
    final count=word(8);
    var pos=12+count*12, dst=0;
    for(int i=0;i<count;i++){
      final off=12+i*12;
      final start=word(off), length=word(off+4);
      final texture=await read('t${word(off+8)}.bin');
      if(texture.length!=length) throw const FormatException('Повреждена текстура');
      result.setRange(dst,start,data,pos);
      pos+=start-dst;
      result.setRange(start,start+length,texture);
      dst=start+length;
    }
    if(data.length-pos!=result.length-dst) throw const FormatException('Размер модели');
    result.setRange(dst,result.length,data,pos);
    return result;
  }

  static Uint8List applyPatch(Uint8List original, Uint8List patch){
    final result=Uint8List.fromList(original);
    final src=ByteData.sublistView(patch);
    int pos=0, end=0;
    while(pos<patch.length){
      final start=src.getUint32(pos,Endian.little);
      final size=src.getUint32(pos+4,Endian.little);
      if(start<end || size==0) throw const FormatException('Неверный диапазон LOD');
      end=start+size;
      result.setRange(start,end,patch,pos+8);
      pos+=size+8;
    }
    return result;
  }

  static Future<Uint8List> load(String path, int level) async {
    final bytes=await unpack(await _read(path),(name)=>_read('$shared$name'));
    if(level==0) return bytes;
    final id=path.split('/').last.split('.').first;
    return applyPatch(bytes,await _read('$shared$id.$level.bin'));
  }
}
