import 'dart:math' as math;
import 'scan_room.dart';
import 'scan_opening.dart';

class RoomPlacement {
  final double angle,x,z;
  const RoomPlacement(this.angle,this.x,this.z);
  ScanPoint map(ScanPoint p)=>ScanPoint(x+p.x*math.cos(angle)-p.z*math.sin(angle),
    z+p.x*math.sin(angle)+p.z*math.cos(angle));
  Map<String,Object> toJson()=>{'angle':angle,'x':x,'z':z};
}
class SavedScan {
  final String name;
  final ScanRoom room;
  final List<ScanOpening> openings;
  final RoomPlacement? placement;
  final int? parent,parentDoor,ownDoor;
  final double? gapMm;
  SavedScan(this.name,this.room,List<ScanOpening> openings,{this.placement,
    this.parent,this.parentDoor,this.ownDoor,this.gapMm}):openings=List.unmodifiable(openings){
    if(name.trim().isEmpty||name.length>80)throw ArgumentError('Некорректное имя');
    for(final o in openings){
      if(o.wallIndex<0||o.wallIndex>=room.walls.length||
        ![o.offsetMm,o.widthMm,o.bottomMm,o.heightMm].every((v)=>v.isFinite)||
        o.offsetMm<0||o.widthMm<=0||o.endMm>room.walls[o.wallIndex].lengthMm+0.001||
        o.bottomMm<0||o.heightMm<=0||o.topMm>room.heightMm+0.001)throw ArgumentError('Некорректный проём');
    }
    if(placement!=null&&![placement!.angle,placement!.x,placement!.z].every((v)=>v.isFinite))throw ArgumentError('Некорректная позиция');
  }
  List<ScanPoint> get world=>room.corners.map(placement!.map).toList();
  Map<String,Object?> toJson()=>{'name':name,'room':room.toJson(),
    'openings':openings.map((o)=>o.toJson()).toList(),'placement':placement?.toJson(),
    'parent':parent,'parentDoor':parentDoor,'ownDoor':ownDoor,'gapMm':gapMm};
  factory SavedScan.fromJson(Map<String,dynamic> j){
    double n(dynamic v)=>(v as num).toDouble();
    final r=j['room'] as Map<String,dynamic>;
    final room=ScanRoom((r['corners'] as List).map((p)=>ScanPoint(n(p['xMm']),n(p['zMm']))).toList(),heightMm:n(r['heightMm']));
    final os=(j['openings'] as List).map((o)=>ScanOpening(o['wallIndex'] as int,
      OpeningKind.values.byName(o['kind'] as String),n(o['offsetMm']),n(o['widthMm']),n(o['bottomMm']),n(o['heightMm']))).toList();
    final t=j['placement'];
    return SavedScan(j['name'] as String,room,os,placement:t==null?null:RoomPlacement(n(t['angle']),n(t['x']),n(t['z'])),
      parent:j['parent'] as int?,parentDoor:j['parentDoor'] as int?,ownDoor:j['ownDoor'] as int?,gapMm:j['gapMm']==null?null:n(j['gapMm']));
  }
}
double _cross(ScanPoint a,ScanPoint b,ScanPoint c)=>(b.x-a.x)*(c.z-a.z)-(b.z-a.z)*(c.x-a.x);
double _signed(List<ScanPoint> p){
  var area=0.0;
  for(var i=0;i<p.length;i++){final a=p[i],b=p[(i+1)%p.length];area+=a.x*b.z-b.x*a.z;}
  return area;
}
bool _inside(ScanPoint p,List<ScanPoint> poly){
  var inside=false;
  for(var i=0;i<poly.length;i++){
    final a=poly[i],b=poly[(i+1)%poly.length],len=a.distanceTo(b);
    final along=((p.x-a.x)*(b.x-a.x)+(p.z-a.z)*(b.z-a.z))/len;
    if(_cross(a,b,p).abs()/len<0.01&&along>=-0.01&&along<=len+0.01)return false;
    if((a.z>p.z)!=(b.z>p.z)&&p.x<(b.x-a.x)*(p.z-a.z)/(b.z-a.z)+a.x)inside=!inside;
  }
  return inside;
}
/// Interior overlap only: touching boundaries are permitted.
bool footprintsOverlap(List<ScanPoint> a,List<ScanPoint> b){
  for(var i=0;i<a.length;i++){
    final p=a[i],q=a[(i+1)%a.length];
    for(var j=0;j<b.length;j++){
      final r=b[j],s=b[(j+1)%b.length];
      final x=_cross(p,q,r),y=_cross(p,q,s),u=_cross(r,s,p),v=_cross(r,s,q);
      if(x*y<0&&u*v<0&&[x,y,u,v].every((n)=>n.abs()>0.01))return true;
    }
  }
  bool penetrates(List<ScanPoint> p,List<ScanPoint> q){
    final sign=_signed(p).sign;
    for(var i=0;i<p.length;i++){
      final a=p[i],b=p[(i+1)%p.length],len=a.distanceTo(b);
      if(_inside(a,q))return true;
      for(final t in [0.25,0.5,0.75]){
        final x=a.x+(b.x-a.x)*t,z=a.z+(b.z-a.z)*t;
        if(_inside(ScanPoint(x,z),q)||_inside(ScanPoint(x-(b.z-a.z)/len*sign*0.1,z+(b.x-a.x)/len*sign*0.1),q))return true;
      }
    }
    return false;
  }
  return penetrates(a,b)||penetrates(b,a);
}
class _Door {
  final ScanPoint center;
  final double nx,nz;
  final double width;
  const _Door(this.center,this.nx,this.nz,this.width);
}
_Door _door(SavedScan s,int index){
  if(index<0||index>=s.openings.length)throw ArgumentError('Выберите дверь');
  final o=s.openings[index];
  if(o.kind!=OpeningKind.door)throw ArgumentError('Можно соединять только двери');
  final w=s.room.walls[o.wallIndex],len=w.lengthMm;
  final dx=(w.end.x-w.start.x)/len,dz=(w.end.z-w.start.z)/len;
  final sign=_signed(s.room.corners).sign;
  final t=o.offsetMm+o.widthMm/2;
  final center=ScanPoint(w.start.x+dx*t,w.start.z+dz*t);
  final nx=-dz*sign,nz=dx*sign;
  final placement=s.placement;
  if(placement==null)return _Door(center,nx,nz,o.widthMm);
  final a=placement.angle;
  return _Door(placement.map(center),nx*math.cos(a)-nz*math.sin(a),
    nx*math.sin(a)+nz*math.cos(a),o.widthMm);
}
class ScanApartment {
  final List<SavedScan> rooms;
  ScanApartment([List<SavedScan> rooms=const []]):rooms=List.unmodifiable(rooms);
  ScanApartment add(String name,ScanRoom room,List<ScanOpening> openings){
    if(rooms.length>=40)throw ArgumentError('Лимит 40 помещений');
    if(rooms.any((r)=>r.name.toLowerCase()==name.trim().toLowerCase()))throw ArgumentError('Такое имя уже есть');
    return ScanApartment([...rooms,SavedScan(name.trim(),room,openings,
      placement:rooms.isEmpty?const RoomPlacement(0,0,0):null)]);
  }
  bool doorUsed(int room,int door)=>rooms.asMap().entries.any((e)=>
    (e.value.parent==room&&e.value.parentDoor==door)||(e.key==room&&e.value.ownDoor==door));
  /// Match door centers and opposing inward normals, no scaling or mirroring.
  ScanApartment join(int parent,int parentDoor,int child,int childDoor,double gapMm){
    if(parent<0||child<0||parent>=rooms.length||child>=rooms.length||parent==child||
       rooms[parent].placement==null||rooms[child].placement!=null)throw ArgumentError('Выберите соединённую и новую комнаты');
    if(!gapMm.isFinite||gapMm<0||gapMm>1000)throw ArgumentError('Толщина между плоскостями: 0–1000 мм');
    if(doorUsed(parent,parentDoor))throw ArgumentError('Эта дверь уже соединена');
    final a=_door(rooms[parent],parentDoor),b=_door(rooms[child],childDoor);
    if((a.width-b.width).abs()>100)throw ArgumentError('Ширина дверей отличается более чем на 100 мм');
    final angle=math.atan2(-a.nz,-a.nx)-math.atan2(b.nz,b.nx);
    final rotated=RoomPlacement(angle,0,0).map(b.center);
    final pos=RoomPlacement(angle,a.center.x-a.nx*gapMm-rotated.x,a.center.z-a.nz*gapMm-rotated.z);
    final old=rooms[child];
    final placed=SavedScan(old.name,old.room,old.openings,placement:pos,parent:parent,parentDoor:parentDoor,ownDoor:childDoor,gapMm:gapMm);
    if(rooms.where((r)=>r.placement!=null).any((r)=>footprintsOverlap(placed.world,r.world)))throw ArgumentError('Помещения пересекаются. Проверьте двери и толщину стены.');
    final next=List<SavedScan>.of(rooms);next[child]=placed;
    return ScanApartment(next);
  }
  double get totalArea=>rooms.fold(0.0,(s,r)=>s+r.room.areaM2);
  Map<String,Object> toJson()=>{'schemaVersion':1,'units':'mm','rooms':rooms.map((r)=>r.toJson()).toList()};
  factory ScanApartment.fromJson(Map<String,dynamic> j){
    if(j['schemaVersion']!=1||j['units']!='mm')throw const FormatException('Неизвестный формат проекта');
    final rows=j['rooms'] as List;
    if(rows.length>40)throw const FormatException('Слишком много комнат');
    return ScanApartment(rows.map((r)=>SavedScan.fromJson(r as Map<String,dynamic>)).toList());
  }
}
