import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import '../models/models.dart';

/// Orthographic X/Z renders of the actual catalogue meshes, in local axes.
/// The small bit masks exclude the baked contact shadows from hit testing.
class IvoryProjections extends ChangeNotifier with WidgetsBindingObserver {
  static final instance = IvoryProjections._();
  IvoryProjections._();
  @override
  void didHaveMemoryPressure(){
    for(final image in _images.values){image.dispose();}
    _images.clear();
    _requested.clear();
  }
  final _images=<String,ui.Image>{};
  final _bytes=<String,Uint8List>{};
  final _masks=<String,Uint8List>{};
  final _requested=<String>{};
  Future<void>? _ready;
  Future<void> _load() async {
    final data=await rootBundle.load('assets/zamer157/ivory.bin');
    WidgetsBinding.instance.addObserver(this);
    var i=0;
    while(i<data.lengthInBytes){
      final n=data.getUint8(i), size=data.getUint32(i+1,Endian.little);
      i+=5;
      final id=ascii.decode(Uint8List.sublistView(data,i,i+n));
      i+=n;
      _masks[id]=Uint8List.sublistView(data,i,i+288);
      i+=288;
      _bytes[id]=Uint8List.sublistView(data,i,i+size);
      i+=size;
    }
  }
  Future<void> prepare(String id) async {
    try {
      await (_ready??=_load());
      final bytes=_bytes[id];
      if(bytes==null||_images.containsKey(id))return;
      final codec=await ui.instantiateImageCodec(bytes);
      try {
        final image=(await codec.getNextFrame()).image;
        if(_images.containsKey(id)){image.dispose();return;}
        _images[id]=image;
      } finally {codec.dispose();}
      notifyListeners();
    } catch(e) {
      // The legacy vector symbols also cover missing optional artwork.
      debugPrint('CAD projection $id: $e');
    }
  }
  bool contains(String id,double x,double y){
    final mask=_masks[id];
    if(mask==null)return true;
    final col=(x*48).floor().clamp(0,47).toInt();
    final row=(y*48).floor().clamp(0,47).toInt();
    for(var r=row-1;r<=row+1;r++){
      for(var c=col-1;c<=col+1;c++){
        if(c<0||c>=48||r<0||r>=48)continue;
        if((mask[r*6+(c>>3)] & (128>>(c&7))) != 0)return true;
      }
    }
    return false;
  }
  final _paint=ui.Paint()..filterQuality=ui.FilterQuality.medium;
  bool draw(ui.Canvas canvas,PlanObject object,double w,double h){
    final id=object.catalogId;
    if(!id.startsWith('zm_'))return false;
    final image=_images[id];
    if(image==null){
      if(_requested.add(id))unawaited(prepare(id));
      return false;
    }
    const pad=24.0;
    final dx=w*pad/(image.width-2*pad),dy=h*pad/(image.height-2*pad);
    final tint=const {'oak':0xffdfb985,'linen':0xffffedd6,'slate':0xff878482}[object.finish];
    _paint.colorFilter=tint==null?null:ui.ColorFilter.mode(ui.Color(tint),ui.BlendMode.modulate);
    canvas.drawImageRect(image,ui.Rect.fromLTWH(0,0,image.width.toDouble(),image.height.toDouble()),
        ui.Rect.fromLTRB(-dx,-dy,w+dx,h+dy),_paint);
    return true;
  }
}
