import 'dart:math' as math;
import '../models/models.dart';
import '../models/electrical_network.dart';
import '../models/electrical_route_3d.dart';
import 'electrical_route_service.dart';

/// Explicit axis-aligned planning region, in project-world mm.
/// These zones describe only the selected horizontal plane.
class ElectricalRouteZone {
  const ElectricalRouteZone(this.left,this.top,this.right,this.bottom);
  factory ElectricalRouteZone.corners(ElectricalRouteVertex a,ElectricalRouteVertex b)=>
    ElectricalRouteZone(math.min(a.xMm,b.xMm),math.min(a.yMm,b.yMm),
      math.max(a.xMm,b.xMm),math.max(a.yMm,b.yMm));
  final double left,top,right,bottom;
  bool get valid=>[left,top,right,bottom].every((v)=>v.isFinite&&v.abs()<=10000000)
    &&right-left>=1&&bottom-top>=1;
  bool contains(double x,double y)=>x>=left&&x<=right&&y>=top&&y<=bottom;
  bool interior(double x,double y)=>x>left&&x<right&&y>top&&y<bottom;
  ElectricalRouteZone expanded(double n)=>ElectricalRouteZone(left-n,top-n,right+n,bottom+n);
  /// Boundaries of a padded exclusion are allowed, preserving the requested gap.
  bool blocks(double ax,double ay,double bx,double by){
    if(ax==bx){
      return ax>left&&ax<right&&math.max(ay,by)>top&&math.min(ay,by)<bottom;
    }
    if(ay==by){
      return ay>top&&ay<bottom&&math.max(ax,bx)>left&&math.min(ax,bx)<right;
    }
    return true;
  }
  String get description=>'[$left,$top → $right,$bottom]';
}

/// Exact shortest orthogonal path within a single rectangular permitted zone
/// with explicit rectangular exclusions, using a coordinate-compressed A*.
/// Does not infer penetrations, structural openings or legal mounting zones.
class ElectricalRouteZoneSearch {
  static ElectricalRoute3d candidate(FloorPlan floor,ElectricalCableRecord cable,{
    required ElectricalRouteZone allowed,required List<ElectricalRouteZone> excluded,
    required double clearanceMm,required double planeZMm,
    required ElectricalInstallationMethod planeMethod,required String routeId,
  }){
    if(!allowed.valid||excluded.length>20||excluded.any((r)=>!r.valid)||
      !clearanceMm.isFinite||clearanceMm<1||clearanceMm>10000){
      throw const FormatException('Укажи корректную разрешённую область, до 20 препятствий и отступ от 1 до 10000 мм.');
    }
    final start=floor.electricalPoints.where((p)=>p.id==cable.fromPointId).toList();
    final finish=floor.electricalPoints.where((p)=>p.id==cable.toPointId).toList();
    if(start.length!=1||finish.length!=1)throw const FormatException('Концы кабеля не найдены.');
    final a=ElectricalRouteService.endpoint(start.single),b=ElectricalRouteService.endpoint(finish.single);
    final obstacles=excluded.map((r)=>r.expanded(clearanceMm)).toList();
    bool free(double x,double y)=>allowed.contains(x,y)&&!obstacles.any((r)=>r.interior(x,y));
    if(!a.finite||!b.finite||!free(a.xMm,a.yMm)||!free(b.xMm,b.yMm)){
      throw const FormatException('Один из концов кабеля вне области или внутри запретной зоны с отступом.');
    }
    final xSet=<double>{allowed.left,allowed.right,a.xMm,b.xMm};
    final ySet=<double>{allowed.top,allowed.bottom,a.yMm,b.yMm};
    for(final r in obstacles){
      for(final x in [r.left,r.right]){if(x>=allowed.left&&x<=allowed.right)xSet.add(x);}
      for(final y in [r.top,r.bottom]){if(y>=allowed.top&&y<=allowed.bottom)ySet.add(y);}
    }
    final xs=xSet.toList()..sort(),ys=ySet.toList()..sort();
    final nx=xs.length,ny=ys.length,count=nx*ny;
    int index(int x,int y)=>y*nx+x;
    double x(int id)=>xs[id%nx];
    double y(int id)=>ys[id~/nx];
    final from=index(xs.indexOf(a.xMm),ys.indexOf(a.yMm));
    final to=index(xs.indexOf(b.xMm),ys.indexOf(b.yMm));
    double heuristic(int id)=>(x(id)-b.xMm).abs()+(y(id)-b.yMm).abs();
    final distance=List<double>.filled(count,double.infinity);
    final prev=List<int>.filled(count,-1);
    final open=<int>{from};final visited=<int>{};
    distance[from]=0;
    while(open.isNotEmpty){
      var current=open.first;
      for(final id in open){
        final score=distance[id]+heuristic(id);
        final best=distance[current]+heuristic(current);
        if(score<best||(score==best&&id<current))current=id;
      }
      open.remove(current);
      if(current==to)break;
      visited.add(current);
      final ix=current%nx,iy=current~/nx;
      for(final (dx,dy) in const [(1,0),(-1,0),(0,1),(0,-1)]){
        final cx=ix+dx,cy=iy+dy;
        if(cx<0||cx>=nx||cy<0||cy>=ny)continue;
        final next=index(cx,cy);
        if(visited.contains(next)||!free(x(next),y(next))||
           obstacles.any((r)=>r.blocks(x(current),y(current),x(next),y(next))))continue;
        final cost=distance[current]+(x(current)-x(next)).abs()+(y(current)-y(next)).abs();
        if(cost<distance[next]){
          distance[next]=cost;prev[next]=current;open.add(next);
        }
      }
    }
    if(!distance[to].isFinite)throw const FormatException('В заданных зонах нет маршрута.');
    final reverse=<int>[to];
    while(reverse.last!=from){
      final next=prev[reverse.last];
      if(next<0)throw const FormatException('Не удалось восстановить маршрут.');
      reverse.add(next);
    }
    final ids=reverse.reversed.toList();
    final corners=<ElectricalRouteVertex>[];
    for(var i=1;i<ids.length-1;i++){
      final u=ids[i-1],v=ids[i],w=ids[i+1];
      if((x(u)==x(v)&&x(v)==x(w))||(y(u)==y(v)&&y(v)==y(w)))continue;
      corners.add(ElectricalRouteVertex(xMm:x(v),yMm:y(v),zMm:planeZMm));
    }
    final result=ElectricalRouteService.planeCandidate(floor,cable,planeZMm:planeZMm,
      planeMethod:planeMethod,xFirst:true,routeId:routeId,waypoints:corners);
    // Verify every horizontal segment against the same constraints after reconstruction.
    for(var i=1;i<result.vertices.length;i++){
      final u=result.vertices[i-1],v=result.vertices[i];
      if(u.xMm==v.xMm&&u.yMm==v.yMm)continue;
      if(!free(u.xMm,u.yMm)||!free(v.xMm,v.yMm)||
         obstacles.any((r)=>r.blocks(u.xMm,u.yMm,v.xMm,v.yMm))){
        throw const FormatException('Восстановленная трасса пересекает запретную зону.');
      }
    }
    result.note='Черновик A*: Z=$planeZMm мм; область ${allowed.description}; '
      'запретные зоны ${excluded.map((r)=>r.description).join("; ")}; отступ $clearanceMm мм. '
      'Проверены только отмеченные прямоугольники в горизонтальной плоскости. '
      'Вертикали, стены, проходки и нормативы не проверены.';
    return result;
  }
}
