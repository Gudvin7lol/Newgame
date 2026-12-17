import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'scan_color_view.dart';

class ScanMesh {
  final List<ColorPoint> vertices;
  final List<(int,int,int)> faces;
  final int fullFaceCount;
  const ScanMesh(this.vertices,this.faces,this.fullFaceCount);
}
ScanMesh parseScanMesh(Uint8List bytes){
  const marker='end_header\n';
  final header=String.fromCharCodes(bytes.take(math.min(2048,bytes.length)));
  final end=header.indexOf(marker);
  if(end<0||!header.startsWith('ply\nformat binary_little_endian 1.0\n')||
    !header.contains('property list uchar int vertex_indices'))throw const FormatException('Неверная сетка PLY');
  int count(String name)=>int.parse(RegExp('element $name (\\d+)').firstMatch(header)!.group(1)!);
  final n=count('vertex'),m=count('face'),offset=end+marker.length;
  if(n<3||n>120000||m<1||m>180000||bytes.length!=offset+n*15+m*13)throw const FormatException('Неверный размер сетки');
  final d=ByteData.sublistView(bytes);
  final points=<ColorPoint>[];
  for(var i=0;i<n;i++){
    final p=offset+i*15,x=d.getFloat32(p,Endian.little),y=d.getFloat32(p+4,Endian.little),z=d.getFloat32(p+8,Endian.little);
    if(!x.isFinite||!y.isFinite||!z.isFinite)throw const FormatException('Неверная вершина');
    points.add(ColorPoint(x,y,z,0xff000000|(bytes[p+12]<<16)|(bytes[p+13]<<8)|bytes[p+14]));
  }
  final faces=<(int,int,int)>[];
  // Retain every face; subsampling individual triangles creates artificial holes.
  for(var i=0;i<m;i++){
    final p=offset+n*15+i*13;
    final a=d.getInt32(p+1,Endian.little),b=d.getInt32(p+5,Endian.little),c=d.getInt32(p+9,Endian.little);
    if(bytes[p]!=3||[a,b,c].any((j)=>j<0||j>=n)||a==b||b==c||a==c)throw const FormatException('Неверный треугольник');
    faces.add((a,b,c));
  }
  return ScanMesh(points,faces,m);
}
Future<ScanMesh> loadScanMesh(String path)async=>parseScanMesh(await File(path).readAsBytes());

class ScanMeshView extends StatefulWidget{
  final String path;
  const ScanMeshView({super.key,required this.path});
  @override
  State<ScanMeshView> createState()=>_ScanMeshViewState();
}
class _ScanMeshViewState extends State<ScanMeshView>{
  late final Future<ScanMesh> mesh;
  double yaw=0.5,pitch=0.45,zoom=1,baseZoom=1;
  bool wire=false;
  @override
  void initState(){super.initState();mesh=compute(loadScanMesh,widget.path);}
  @override
  Widget build(BuildContext context)=>Scaffold(
    backgroundColor:const Color(0xff11191c),
    appBar:AppBar(title:const Text('Поверхности'),actions:[
      IconButton(tooltip:'Каркас',onPressed:()=>setState(()=>wire=!wire),icon:Icon(wire?Icons.grid_on:Icons.grid_off)),
      IconButton(tooltip:'Экспорт PLY',onPressed:()=>Share.shareXFiles([XFile(widget.path)]),icon:const Icon(Icons.share)),
      IconButton(tooltip:'Сброс вида',onPressed:()=>setState((){yaw=0.5;pitch=0.45;zoom=1;}),icon:const Icon(Icons.refresh)),
    ]),
    body:FutureBuilder<ScanMesh>(future:mesh,builder:(ctx,snap){
      if(snap.hasError)return Center(child:Text('Ошибка: ${snap.error}'));
      if(!snap.hasData)return const Center(child:CircularProgressIndicator());
      final data=snap.data!;
      return Column(children:[
        Padding(padding:const EdgeInsets.all(12),child:Text('${data.vertices.length} вершин · ${data.fullFaceCount} граней\nВсе грани · цвет вершин',textAlign:TextAlign.center)),
        Expanded(child:GestureDetector(behavior:HitTestBehavior.opaque,
          onScaleStart:(_)=>baseZoom=zoom,
          onScaleUpdate:(d)=>setState((){
            if(d.pointerCount>1){zoom=(baseZoom*d.scale).clamp(0.5,6.0).toDouble();}
            else{yaw+=d.focalPointDelta.dx*0.008;pitch=(pitch+d.focalPointDelta.dy*0.008).clamp(-1.5,1.5).toDouble();}
          }),
          child:CustomPaint(painter:_MeshPainter(data,yaw,pitch,zoom,wire),child:const SizedBox.expand()))),
      ]);
    }));
}
class _MeshPainter extends CustomPainter{
  final ScanMesh mesh;final double yaw,pitch,zoom;final bool wire;
  _MeshPainter(this.mesh,this.yaw,this.pitch,this.zoom,this.wire);
  @override
  void paint(Canvas canvas,Size size){
    final p=mesh.vertices;if(p.isEmpty)return;
    final minX=p.map((v)=>v.x).reduce(math.min),maxX=p.map((v)=>v.x).reduce(math.max);
    final minY=p.map((v)=>v.y).reduce(math.min),maxY=p.map((v)=>v.y).reduce(math.max);
    final minZ=p.map((v)=>v.z).reduce(math.min),maxZ=p.map((v)=>v.z).reduce(math.max);
    final extent=math.max(0.1,math.sqrt(math.pow(maxX-minX,2)+math.pow(maxY-minY,2)+math.pow(maxZ-minZ,2)));
    final scale=math.min(size.width,size.height)*0.88/extent*zoom;
    final c=math.cos(yaw),s=math.sin(yaw),cp=math.cos(pitch),sp=math.sin(pitch);
    final projected=<(Offset,double)>[];
    for(final v in p){
      final x=v.x-(minX+maxX)/2,y=v.y-(minY+maxY)/2,z=v.z-(minZ+maxZ)/2;
      final xx=x*c-z*s,zz=x*s+z*c,yy=y*cp-zz*sp,depth=y*sp+zz*cp;
      projected.add((Offset(size.width/2+xx*scale,size.height/2-yy*scale),depth));
    }
    double depth((int,int,int) f)=>projected[f.$1].$2+projected[f.$2].$2+projected[f.$3].$2;
    final faces=List<(int,int,int)>.of(mesh.faces)..sort((a,b)=>depth(a).compareTo(depth(b)));
    final paint=Paint()..strokeWidth=0.7;
    canvas.save();canvas.clipRect(Offset.zero&size);
    if(wire){
      paint.style=PaintingStyle.stroke;paint.color=const Color(0xff83cbb9);
      final path=Path();
      final step=math.max(1,(faces.length/30000).ceil());
      for(var i=0;i<faces.length;i+=step){
        final f=faces[i],a=projected[f.$1].$1,b=projected[f.$2].$1,c=projected[f.$3].$1;
        path.moveTo(a.dx,a.dy);path.lineTo(b.dx,b.dy);path.lineTo(c.dx,c.dy);path.close();
      }
      canvas.drawPath(path,paint);
    }else{
      // Batch rasterization with interpolated vertex RGB, instead of flat
      // triangle averages and 30k individual drawPath calls.
      for(var start=0;start<faces.length;start+=16000){
        final end=math.min(faces.length,start+16000),n=(end-start)*3;
        final xy=Float32List(n*2),colors=Int32List(n);
        var index=0;
        for(var i=start;i<end;i++){
          final f=faces[i];
          for(final j in [f.$1,f.$2,f.$3]){
            final pos=projected[j].$1;
            xy[index*2]=pos.dx;xy[index*2+1]=pos.dy;colors[index]=p[j].rgb;
            index++;
          }
        }
        final batch=ui.Vertices.raw(ui.VertexMode.triangles,xy,colors:colors);
        canvas.drawVertices(batch,BlendMode.src,paint);
        batch.dispose();
      }
    }
    canvas.restore();
  }
  @override
  bool shouldRepaint(covariant _MeshPainter old)=>old.mesh!=mesh||old.yaw!=yaw||old.pitch!=pitch||old.zoom!=zoom||old.wire!=wire;
}
