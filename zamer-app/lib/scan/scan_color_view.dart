import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

class ColorPoint {
  final double x,y,z;
  final int rgb;
  const ColorPoint(this.x,this.y,this.z,this.rgb);
}
/// Only accepts the fixed S8 vertex layout. Downsamples preview, not exported PLY.
List<ColorPoint> parseColorPly(Uint8List bytes){
  const marker='end_header\n';
  final header=String.fromCharCodes(bytes.take(math.min(1024,bytes.length)));
  final end=header.indexOf(marker);
  if(end<0||!header.startsWith('ply\nformat binary_little_endian 1.0\n'))throw const FormatException('Неверный PLY');
  final n=int.parse(RegExp(r'element vertex (\d+)').firstMatch(header)!.group(1)!);
  final offset=end+marker.length;
  if(n<1||n>120000||bytes.length!=offset+n*15)throw const FormatException('Неверный размер PLY');
  final data=ByteData.sublistView(bytes);
  final step=math.max(1,(n/12000).ceil());
  final points=<ColorPoint>[];
  for(var i=0;i<n;i+=step){
    final p=offset+i*15,x=data.getFloat32(p,Endian.little),y=data.getFloat32(p+4,Endian.little),z=data.getFloat32(p+8,Endian.little);
    if(!x.isFinite||!y.isFinite||!z.isFinite)continue;
    points.add(ColorPoint(x,y,z,0xff000000|(bytes[p+12]<<16)|(bytes[p+13]<<8)|bytes[p+14]));
  }
  return points;
}
Future<List<ColorPoint>> loadColorPly(String path)async=>parseColorPly(await File(path).readAsBytes());

class ScanColorView extends StatefulWidget {
  final String path;
  final int count;
  const ScanColorView({super.key,required this.path,required this.count});
  @override
  State<ScanColorView> createState()=>_ScanColorViewState();
}
class _ScanColorViewState extends State<ScanColorView>{
  late final Future<List<ColorPoint>> points;
  double yaw=0.5,pitch=0.45,zoom=1,baseZoom=1;
  @override
  void initState(){super.initState();points=compute(loadColorPly,widget.path);}
  @override
  Widget build(BuildContext context)=>Scaffold(
    backgroundColor:const Color(0xff11191c),
    appBar:AppBar(title:const Text('Цветной скан'),actions:[
      IconButton(tooltip:'Экспорт PLY',onPressed:()=>Share.shareXFiles([XFile(widget.path)]),icon:const Icon(Icons.share)),
      IconButton(tooltip:'Сброс вида',onPressed:()=>setState((){yaw=0.5;pitch=0.45;zoom=1;}),icon:const Icon(Icons.refresh)),
    ]),
    body:FutureBuilder<List<ColorPoint>>(future:points,builder:(ctx,snap){
      if(snap.hasError)return Center(child:Text('Ошибка: ${snap.error}'));
      if(!snap.hasData)return const Center(child:CircularProgressIndicator());
      final data=snap.data!;
      return Column(children:[
        Padding(padding:const EdgeInsets.all(12),child:Text('${widget.count} точек · предпросмотр ${data.length}\nВращение пальцем, масштаб двумя пальцами',textAlign:TextAlign.center)),
        Expanded(child:GestureDetector(behavior:HitTestBehavior.opaque,
          onScaleStart:(_)=>baseZoom=zoom,
          onScaleUpdate:(d)=>setState((){
            if(d.pointerCount>1){zoom=(baseZoom*d.scale).clamp(0.5,6.0).toDouble();}
            else{yaw+=d.focalPointDelta.dx*0.008;pitch=(pitch+d.focalPointDelta.dy*0.008).clamp(-1.5,1.5).toDouble();}
          }),
          child:CustomPaint(painter:_ColorPainter(data,yaw,pitch,zoom),child:const SizedBox.expand()))),
      ]);
    }));
}
class _ColorPainter extends CustomPainter{
  final List<ColorPoint> points;final double yaw,pitch,zoom;
  _ColorPainter(this.points,this.yaw,this.pitch,this.zoom);
  @override
  void paint(Canvas canvas,Size size){
    if(points.isEmpty)return;
    final minX=points.map((p)=>p.x).reduce(math.min),maxX=points.map((p)=>p.x).reduce(math.max);
    final minY=points.map((p)=>p.y).reduce(math.min),maxY=points.map((p)=>p.y).reduce(math.max);
    final minZ=points.map((p)=>p.z).reduce(math.min),maxZ=points.map((p)=>p.z).reduce(math.max);
    final extent=math.max(0.1,math.sqrt(math.pow(maxX-minX,2)+math.pow(maxY-minY,2)+math.pow(maxZ-minZ,2)));
    final scale=math.min(size.width,size.height)*0.88/extent*zoom;
    final c=math.cos(yaw),s=math.sin(yaw),cp=math.cos(pitch),sp=math.sin(pitch);
    final projected=< (double,double,double,int)>[];
    for(final p in points){
      final x=p.x-(minX+maxX)/2,y=p.y-(minY+maxY)/2,z=p.z-(minZ+maxZ)/2;
      final xx=x*c-z*s,zz=x*s+z*c,yy=y*cp-zz*sp,depth=y*sp+zz*cp;
      projected.add((xx,yy,depth,p.rgb));
    }
    projected.sort((a,b)=>a.$3.compareTo(b.$3));
    final paint=Paint()..isAntiAlias=false;
    final radius=(scale*0.014).clamp(1.0,5.0).toDouble();
    canvas.save();canvas.clipRect(Offset.zero&size);
    for(final p in projected){
      paint.color=Color(p.$4);
      canvas.drawCircle(Offset(size.width/2+p.$1*scale,size.height/2-p.$2*scale),radius,paint);
    }
    canvas.restore();
  }
  @override
  bool shouldRepaint(covariant _ColorPainter old)=>old.points!=points||old.yaw!=yaw||old.pitch!=pitch||old.zoom!=zoom;
}
