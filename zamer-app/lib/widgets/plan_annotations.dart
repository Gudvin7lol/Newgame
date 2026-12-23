import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/models.dart';

typedef DraftPoint=math.Point<double>;

class DraftOps {
  static const tools=['Выбор','Рамка','Линия','Полилиния','Прямоугольник','Штриховка','Окружность','Дуга','Текст','Выноска','Размер','Радиус','Угол'];
  final pending=<DraftPoint>[];
  final selected=<DraftEntity>{};
  String tool='',note='';
  bool visible=true,locked=false;
  double weight=1.6;
  int color=0xffedc697;
  void finish(){pending.clear();tool='';selected.clear();}
  static Rect bounds(Iterable<DraftPoint> p){
    final a=p.map((v)=>v.x),b=p.map((v)=>v.y);
    return Rect.fromLTRB(a.reduce(math.min),b.reduce(math.min),a.reduce(math.max),b.reduce(math.max));
  }
  bool tap(List<DraftEntity> all,DraftPoint p,double tolerance){
    if(locked||!visible||tool.isEmpty)return false;
    selected.removeWhere((d)=>!all.contains(d));
    if(tool=='Выбор'){
      for(final d in all.reversed){
        if(!bounds(d.points).inflate(tolerance).contains(Offset(p.x,p.y)))continue;
        final group=all.where((v)=>v==d||d.group.isNotEmpty&&v.group==d.group);
        if(selected.contains(d)){selected.removeAll(group);}else{selected.addAll(group);}
        return false;
      }
      selected.clear();return false;
    }
    if(pending.isNotEmpty&&pending.last==p)return false;
    pending.add(p);
    if(pending.length<(tool=='Текст'?1:tool=='Угол'||tool=='Дуга'?3:2))return false;
    if(tool=='Рамка'){
      final r=bounds(pending).inflate(1);
      selected.clear();
      for(final d in all){
        if(d.points.every((a)=>r.contains(Offset(a.x,a.y))))selected.addAll(all.where((v)=>v==d||d.group.isNotEmpty&&d.group==v.group));
      }
      pending.clear();tool='Выбор';return false;
    }
    all.add(DraftEntity(tool,List.of(pending),note:note,color:color,weight:weight));
    pending.clear();
    if(tool=='Полилиния')pending.add(p);
    return true;
  }

  void transform(List<DraftEntity> all,String action,double dx,double dy,int count){
    selected.removeWhere((d)=>!all.contains(d));
    if(locked||selected.isEmpty)return;
    if(action=='Удалить'){all.removeWhere(selected.contains);selected.clear();return;}
    final c=bounds(selected.expand((d)=>d.points)).center;
    final id=DateTime.now().microsecondsSinceEpoch.toString();
    for(final d in selected){
      if(action=='Группа'||action=='Разгруппировать'){d.group=action=='Группа'?id:'';continue;}
      if(action=='Стиль'){d.weight=weight;d.color=color;continue;}
      for(int n=1;n<=(action=='Массив'?count:1);n++){
        final copy=action=='Копия'||action=='Массив';
        final dest=copy?DraftEntity.fromJson(d.toJson()):d;
        if(copy){
          if(dest.group.isNotEmpty)dest.group='$id/$n/${d.group}';
          all.add(dest);
        }
        for(int i=0;i<dest.points.length;i++){
          final p=dest.points[i];
          dest.points[i]=switch(action){
            '90°'=>DraftPoint(c.dx-(p.y-c.dy),c.dy+(p.x-c.dx)),
            'Зеркало'=>DraftPoint(2*c.dx-p.x,p.y),
            _=>DraftPoint(p.x+n*dx,p.y+n*dy),
          };
        }
      }
    }
  }
}

class AnnotationPainter extends CustomPainter{
  AnnotationPainter(this.drafts,this.ops,this.origin,this.scale,this.zoom);
  final List<DraftEntity> drafts;
  final DraftOps ops;
  final Offset origin;
  final double scale,zoom;
  Offset at(DraftPoint p)=>origin+Offset(p.x,p.y)*scale;
  @override void paint(Canvas canvas,Size size){
    if(!ops.visible)return;
    final z=zoom.clamp(.15,12);
    for(final d in drafts){
      if(d.points.isEmpty)continue;
      final p=d.points.map(at).toList(),a=p.first,b=p.last;
      final paint=Paint()..color=ops.selected.contains(d)?Colors.cyanAccent:Color(d.color)..strokeWidth=d.weight/z..style=PaintingStyle.stroke;
      final rect=Rect.fromPoints(a,b);
      String label=d.note;
      Offset anchor=b;
      final r=(b-a).distance;
      switch(d.tool){
        case 'Прямоугольник':case 'Штриховка':
          canvas.drawRect(rect,paint);
          if(d.tool=='Штриховка'){
            canvas.save();canvas.clipRect(rect);
            for(double x=rect.left-rect.height;x<rect.right;x+=math.max(9/z,(rect.width+rect.height)/300)){
              canvas.drawLine(Offset(x,rect.bottom),Offset(x+rect.height,rect.top),paint);
            }
            canvas.restore();
          }
          break;
        case 'Окружность':case 'Радиус':
          canvas.drawCircle(a,r,paint);
          if(d.tool=='Радиус'){canvas.drawLine(a,b,paint);label='R ${(r/scale).round()}';}
          break;
        case 'Дуга':case 'Угол':
          if(p.length!=3)continue;
          final v=p[1],start=(a-v).direction,sweep=((b-v).direction-start+math.pi)%(2*math.pi)-math.pi;
          final arc=d.tool=='Дуга';
          canvas.drawArc(Rect.fromCircle(center:v,radius:arc?(a-v).distance:math.min(r,30/z)),start,sweep,false,paint);
          if(!arc){
            canvas.drawLine(v,a,paint);canvas.drawLine(v,b,paint);
            label='${(sweep.abs()*180/math.pi).toStringAsFixed(1)}°';anchor=v;
          }
          break;
        case 'Текст':break;
        default:
          canvas.drawLine(a,b,paint);
          if(d.tool=='Размер'&&r>0){
            final n=Offset(a.dy-b.dy,b.dx-a.dx)*(6/z/r);
            for(final e in [a,b])canvas.drawLine(e-n,e+n,paint);
            label='${(r/scale).round()} мм';anchor=(a+b)*.5;
          }
      }
      if(label.isNotEmpty){
        final t=TextPainter(text:TextSpan(text:' $label ',style:TextStyle(fontSize:13/z,color:paint.color,backgroundColor:const Color(0xe6201b18))),textDirection:TextDirection.ltr)..layout();
        t.paint(canvas,anchor-Offset(0,t.height));
      }
    }
    for(final p in ops.pending)canvas.drawCircle(at(p),5/z,Paint()..color=Colors.orange);
  }
  @override bool shouldRepaint(AnnotationPainter old)=>true;
}
