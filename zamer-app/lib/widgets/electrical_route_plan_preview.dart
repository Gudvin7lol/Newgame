import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/models.dart';
import '../models/electrical_route_3d.dart';
import '../services/electrical_route_zone_search.dart';

/// Stable world coordinate transform shared by paint and touch.
class ElectricalRoutePlanTransform {
  ElectricalRoutePlanTransform(Size size,Iterable<ElectricalRouteVertex> positions){
    final all=positions.where((v)=>v.finite).toList();
    if(all.isEmpty){scale=1;origin=Offset(size.width/2,size.height/2);return;}
    final minX=all.map((v)=>v.xMm).reduce(math.min);
    final maxX=all.map((v)=>v.xMm).reduce(math.max);
    final minY=all.map((v)=>v.yMm).reduce(math.min);
    final maxY=all.map((v)=>v.yMm).reduce(math.max);
    scale=math.min(math.max(1,size.width-52)/math.max(200,maxX-minX),
      math.max(1,size.height-52)/math.max(200,maxY-minY));
    origin=Offset(size.width/2-(minX+maxX)/2*scale,size.height/2-(minY+maxY)/2*scale);
  }
  late final double scale;
  late final Offset origin;
  Offset screen(ElectricalRouteVertex v)=>origin+Offset(v.xMm,v.yMm)*scale;
  ElectricalRouteVertex world(Offset pos,double z,{double snap=10}){
    final mm=(pos-origin)/scale;
    return ElectricalRouteVertex(xMm:(mm.dx/snap).round()*snap,
      yMm:(mm.dy/snap).round()*snap,zMm:z);
  }
}

class ElectricalRoutePlanPreview extends StatelessWidget {
  const ElectricalRoutePlanPreview({super.key,required this.vertices,required this.target,
    this.height=170,this.floor,this.methods=const [],this.onWaypoint,this.waypoints=const [],
    this.allowedZone,this.excludedZones=const [],this.pendingCorner});
  final List<ElectricalRouteVertex> vertices,waypoints;
  final ElectricalRouteVertex target;
  final FloorPlan? floor;
  final List<ElectricalInstallationMethod> methods;
  final double height;
  final ValueChanged<ElectricalRouteVertex>? onWaypoint;
  final ElectricalRouteZone? allowedZone;
  final List<ElectricalRouteZone> excludedZones;
  final ElectricalRouteVertex? pendingCorner;
  @override
  Widget build(BuildContext context)=>SizedBox(height:height,child:LayoutBuilder(builder:(context,c){
    final size=Size(c.maxWidth,c.maxHeight);
    final anchors=<ElectricalRouteVertex>[
      if(floor!=null)for(final n in floor!.nodes)ElectricalRouteVertex(xMm:n.xMm,yMm:n.yMm,zMm:0),
      if(onWaypoint==null||floor==null||floor!.nodes.isEmpty)...vertices,
      if(vertices.isNotEmpty)vertices.first,target,
    ];
    final transform=ElectricalRoutePlanTransform(size,anchors);
    return GestureDetector(key:const ValueKey('route-plan-touch'),behavior:HitTestBehavior.opaque,
      onTapUp:onWaypoint==null?null:(d)=>onWaypoint!(transform.world(d.localPosition,0)),
      child:CustomPaint(painter:_RoutePainter(transform,vertices,target,methods,floor,waypoints,
        Theme.of(context).colorScheme.surfaceContainerHighest,Theme.of(context).colorScheme.onSurface,
        allowedZone,excludedZones,pendingCorner),
        child:const SizedBox.expand()));
  }));
}

class _RoutePainter extends CustomPainter {
  _RoutePainter(this.tx,this.vertices,this.target,this.methods,this.floor,this.waypoints,this.background,this.textColor,
    this.allowedZone,this.excludedZones,this.pendingCorner);
  final ElectricalRoutePlanTransform tx;
  final List<ElectricalRouteVertex> vertices,waypoints;
  final ElectricalRouteVertex target;
  final List<ElectricalInstallationMethod> methods;
  final FloorPlan? floor;
  final Color background,textColor;
  final ElectricalRouteZone? allowedZone;
  final List<ElectricalRouteZone> excludedZones;
  final ElectricalRouteVertex? pendingCorner;
  Color colorFor(ElectricalInstallationMethod? m)=>switch(m){
    ElectricalInstallationMethod.inFloor=>const Color(0xFF59BDD9),
    ElectricalInstallationMethod.aboveCeiling=>const Color(0xFFF4AE78),
    _=>const Color(0xFFBDA5FF),
  };
  @override
  void paint(Canvas canvas,Size size){
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero&size,const Radius.circular(14)),Paint()..color=background);
    canvas.save();canvas.clipRect(Offset.zero&size);
    Offset p(ElectricalRouteVertex v)=>tx.screen(v);
    if(floor!=null)for(final wall in floor!.walls){
      if(wall.demolition)continue;
      final a=floor!.nodeById(wall.startNodeId),b=floor!.nodeById(wall.endNodeId);
      if(a==null||b==null)continue;
      canvas.drawLine(tx.origin+Offset(a.xMm,a.yMm)*tx.scale,tx.origin+Offset(b.xMm,b.yMm)*tx.scale,
        Paint()..color=textColor.withValues(alpha:.28)..strokeWidth=math.max(2,wall.thicknessMm*tx.scale));
    }
    void zone(ElectricalRouteZone r,Color color){
      final rect=Rect.fromPoints(tx.origin+Offset(r.left,r.top)*tx.scale,tx.origin+Offset(r.right,r.bottom)*tx.scale);
      canvas.drawRect(rect,Paint()..color=color.withValues(alpha:.16));
      canvas.drawRect(rect,Paint()..color=color..style=PaintingStyle.stroke..strokeWidth=1.5);
    }
    if(allowedZone!=null)zone(allowedZone!,const Color(0xFF7ED7AD));
    for(final r in excludedZones){zone(r,const Color(0xFFFF967C));}
    if(pendingCorner!=null)canvas.drawCircle(p(pendingCorner!),5,Paint()..color=const Color(0xFFFFDF9D));
    for(var i=1;i<vertices.length;i++){
      final a=p(vertices[i-1]),b=p(vertices[i]);
      final vertical=(a-b).distance<.01;
      final color=vertical?const Color(0xFFBDA5FF):colorFor(i-1<methods.length?methods[i-1]:null);
      final ink=Paint()..color=color..strokeWidth=2.8..strokeCap=StrokeCap.round..style=PaintingStyle.stroke;
      if(vertical){
        canvas.drawCircle(b,7,ink);
        canvas.drawCircle(b,3,ink);
      }else{
        canvas.drawLine(a,b,ink);
        canvas.drawCircle(b,2.5,Paint()..color=color);
      }
    }
    for(final v in waypoints){
      canvas.drawCircle(p(v),6,Paint()..color=const Color(0xFFEFE6DA));
      canvas.drawCircle(p(v),3,Paint()..color=const Color(0xFF393633));
    }
    if(vertices.isNotEmpty)canvas.drawCircle(p(vertices.first),5,Paint()..color=const Color(0xFF7ED7AD));
    canvas.drawCircle(p(target),7,Paint()..color=const Color(0xFFFF967C)..strokeWidth=2..style=PaintingStyle.stroke);
    canvas.restore();
    final text=TextPainter(text:TextSpan(text:'Вид сверху · кольцо = вертикальный участок',style:TextStyle(color:textColor,fontSize:10)),
      textDirection:TextDirection.ltr)..layout(maxWidth:math.max(1,size.width-20));
    text.paint(canvas,const Offset(10,7));
  }
  @override
  bool shouldRepaint(covariant _RoutePainter old)=>true;
}
