import 'dart:ui' show Offset;
import '../models/models.dart';
import '../models/electrical_network.dart';
import '../models/electrical_route_3d.dart';
import 'electrical_route_service.dart';

typedef _Step = ({ElectricalRoute3d route,int leg});

/// A detached edit. Every drag is recomputed from its starting geometry.
class RouteBend {
  RouteBend(FloorPlan live,this.cableId,this.pointId)
      : preview=FloorPlan.fromJson(live.toJson()) {
    final net=preview.electricalNetwork;
    if(net==null || net.cables.where((c)=>c.id==cableId).length!=1) {
      throw const FormatException('Кабель не найден.');
    }
    cable=net.cables.singleWhere((c)=>c.id==cableId);
    if(net.routes3d.where((r)=>r.id==cable.route3dId).length!=1){
      throw const FormatException('Проверь геометрию кабеля.');
    }
    if(net.cables.any((c)=>c.id!=cableId && c.route3dId==cable.route3dId)){
      throw const FormatException('Общая трасса. Сначала раздели пути кабелей.');
    }
    original=ElectricalRouteService.measureCable(preview,cable).geometricMm;
    if(route.source==ElectricalPathSource.measured){
      throw const FormatException('Обмеренная трасса защищена от сдвига.');
    }
    if(route.fromPointId!=cable.fromPointId){
      throw const FormatException('Проверь направление трассы.');
    }
    if(legs.isEmpty) throw const FormatException('Здесь только вертикальный участок.');
    leg=legs.reduce((a,b)=>length(a)>=length(b)?a:b);
  }

  final FloorPlan preview;
  final String cableId,pointId;
  late final ElectricalCableRecord cable;
  late final double original;
  late int leg;
  int grid=50;
  String? warning;
  _Step? _base;
  Offset? _anchor;
  final _undo=<_Step>[],_redo=<_Step>[];
  bool get dragging=>_base!=null;
  bool get changed=>_undo.isNotEmpty;
  bool get canRedo=>_redo.isNotEmpty;
  ElectricalRoute3d get route=>preview.electricalNetwork!.routes3d.singleWhere((r)=>r.id==cable.route3dId);
  double get total=>ElectricalRouteService.measureCable(preview,cable).geometricMm;
  double length(int i)=>route.vertices[i].distanceTo(route.vertices[i+1]);
  List<int> get legs=>[for(var i=0;i<route.methods.length;i++)
    if((route.vertices[i].zMm-route.vertices[i+1].zMm).abs()<=.001)i];
  static Offset xy(ElectricalRouteVertex v)=>Offset(v.xMm,v.yMm);
  Offset mid(int i)=>(xy(route.vertices[i])+xy(route.vertices[i+1]))/2;
  bool get horizontal=>(route.vertices[leg].xMm-route.vertices[leg+1].xMm).abs()>.001;

  int? hit(Offset p,double radius){
    int? best;
    for(final i in legs){
      final a=xy(route.vertices[i]),b=xy(route.vertices[i+1]),v=b-a;
      if(v.distanceSquared==0)continue;
      final t=(((p.dx-a.dx)*v.dx+(p.dy-a.dy)*v.dy)/v.distanceSquared).clamp(0.0,1.0).toDouble();
      final distance=(p-a-v*t).distance;
      if(distance<radius){best=i;radius=distance;}
    }
    return best;
  }
  void select(int i){
    if(dragging||!legs.contains(i))return;
    leg=i;warning=null;
  }
  _Step get _now=>(route:route,leg:leg);
  void _show(_Step s){
    ElectricalRouteService.upsertForCable(preview,preview.electricalNetwork!,cableId,
      s.route,reserveMm:cable.explicitReserveMm);
    leg=s.leg;
  }
  void undo(){
    if(!changed||dragging)return;
    _redo.add(_now);_show(_undo.removeLast());warning=null;
  }
  void redo(){
    if(!canRedo||dragging)return;
    _undo.add(_now);_show(_redo.removeLast());warning=null;
  }
  void begin(int index,Offset pos){
    if(dragging||!legs.contains(index)) return;
    select(index);
    _base=_now;_anchor=pos;
  }
  void move(Offset pos){
    final base=_base;
    if(base==null)return;
    final delta=pos-_anchor!;
    final mm=(((horizontal?delta.dy:delta.dx)/grid).round()*grid).toDouble();
    _preview(mm);
  }
  void nudge(int direction){
    if(dragging)return;
    begin(leg,mid(leg));
    _preview(grid*direction.toDouble());
    end();
  }
  bool _moved=false;
  void _preview(double mm){
    final start=_base!;
    warning=null;_moved=false;
    try{
      if(mm==0){_show(start);return;}
      _show(_shift(start,mm));_moved=true;
    }on FormatException catch(e){
      _show(start);warning=e.message;
    }
  }
  void end({bool cancel=false}){
    if(_base==null)return;
    if(cancel){_show(_base!);warning=null;}
    else if(_moved){_undo.add(_base!);_redo.clear();}
    _base=null;_anchor=null;_moved=false;
  }

  _Step _shift(_Step base,double mm){
    final r=base.route,i=base.leg,v=r.vertices,m=r.methods;
    final horiz=(v[i].xMm-v[i+1].xMm).abs()>.001;
    ElectricalRouteVertex translated(ElectricalRouteVertex p)=>ElectricalRouteVertex(
      xMm:p.xMm+(horiz?0:mm),yMm:p.yMm+(horiz?mm:0),zMm:p.zMm);
    final a=translated(v[i]),b=translated(v[i+1]);
    // Extend neighbouring perpendicular runs, or insert two returns if
    // the selected segment terminates at a fixed point or vertical riser.
    bool perpendicular(int j)=>j>=0 && j<m.length &&
      (v[j].zMm-v[j+1].zMm).abs()<=.001 &&
      (horiz?(v[j].xMm-v[j+1].xMm).abs():(v[j].yMm-v[j+1].yMm).abs())<=.001;
    final left=perpendicular(i-1),right=perpendicular(i+1);
    final vertices=v.take(i+(left?0:1)).toList();
    final methods=m.take(vertices.length-1).toList();
    void add(ElectricalRouteVertex next,ElectricalInstallationMethod method){
      if(vertices.last.distanceTo(next)<.001)return;
      if(vertices.length>1){
        final prev=vertices[vertices.length-2],cur=vertices.last;
        final dot=(cur.xMm-prev.xMm)*(next.xMm-cur.xMm)+(cur.yMm-prev.yMm)*(next.yMm-cur.yMm)
          +(cur.zMm-prev.zMm)*(next.zMm-cur.zMm);
        if(dot<-.01 && ((xy(cur)-xy(prev)).dx*(xy(next)-xy(cur)).dy-
            (xy(cur)-xy(prev)).dy*(xy(next)-xy(cur)).dx).abs()<.001){
          throw const FormatException('Получается обратный ход. Выбери меньший сдвиг.');
        }
      }
      vertices.add(next);methods.add(method);
    }
    add(a,left?m[i-1]:m[i]);
    final nextIndex=vertices.length-1;
    add(b,m[i]);
    if(!right)add(v[i+1],m[i]);
    for(var n=i+2;n<v.length;n++){add(v[n],m[n-1]);}
    final path=ElectricalRoute3d(id:r.id,fromPointId:r.fromPointId,toPointId:r.toPointId,
      methods:methods,vertices:vertices,source:ElectricalPathSource.drawing,note:r.note);
    return (route:path,leg:nextIndex);
  }
}
