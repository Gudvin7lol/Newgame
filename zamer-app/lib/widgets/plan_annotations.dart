import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/models.dart';

typedef DraftPoint=math.Point<double>;

class DraftOps {
  static const tools=['Выбор','Рамка','Линия','Полилиния','Прямоугольник','Штриховка','Окружность','Дуга','Текст','Выноска','Размер','Радиус','Угол'];
  final pending=<DraftPoint>[];
  final selected=<DraftEntity>{};
  String tool='',note='',layer='0';
  final hidden=<String>{};
  int pattern=0;
  bool editable(DraftEntity d)=>!d.frozen&&!hidden.contains(d.layer);
  bool hit(DraftEntity d,DraftPoint p,double tolerance){
    if(!editable(d)||d.points.isEmpty)return false;
    final a=d.points.first,b=d.points.last,u=b-a;
    if(d.tool=='Окружность'||d.tool=='Радиус')return (p.distanceTo(a)-u.magnitude).abs()<=tolerance;
    if(d.points.length==2&&!['Прямоугольник','Штриховка'].contains(d.tool)&&u.magnitude>0){
      final v=p-a,t=((u.x*v.x+u.y*v.y)/(u.x*u.x+u.y*u.y)).clamp(0.0,1.0).toDouble();
      return p.distanceTo(a+u*t)<=tolerance;
    }
    return bounds(d.points).inflate(tolerance).contains(Offset(p.x,p.y));
  }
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
        if(!hit(d,p,tolerance))continue;
        final group=all.where((v)=>editable(v)&&(v==d||d.group.isNotEmpty&&v.group==d.group));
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
        if(editable(d)&&d.points.every((a)=>r.contains(Offset(a.x,a.y))))selected.addAll(all.where((v)=>editable(v)&&(v==d||d.group.isNotEmpty&&d.group==v.group)));
      }
      pending.clear();tool='Выбор';return false;
    }
    all.add(DraftEntity(tool,List.of(pending),note:note,color:color,weight:weight,layer:layer,pattern:pattern));
    pending.clear();
    if(tool=='Полилиния')pending.add(p);
    return true;
  }

  static const offsettable={'Линия','Прямоугольник','Штриховка','Окружность','Дуга'};
  void offset(List<DraftEntity> all,double distance){
    if(locked||!distance.isFinite||distance.abs()<.01||distance.abs()>100000)throw StateError('Введите в поле X ненулевой отступ до 100 м');
    final copies=<DraftEntity>[];
    for(final d in selected){
      if(!all.contains(d)||!editable(d)||!offsettable.contains(d.tool))throw StateError('Выберите линии, прямоугольники, дуги или окружности');
      final copy=DraftEntity.fromJson(d.toJson())..group='';
      final p=copy.points,a=p.first,b=p.last;
      if(d.tool=='Прямоугольник'||d.tool=='Штриховка'){
        final rect=bounds(p).inflate(distance);
        if(rect.isEmpty)throw StateError('Слишком большой внутренний отступ');
        p[0]=DraftPoint(rect.left,rect.top);p[1]=DraftPoint(rect.right,rect.bottom);
      }else if(d.tool=='Линия'){
        final v=b-a;
        if(v.magnitude<.01)throw StateError('Отрезок нулевой длины');
        final n=DraftPoint(-v.y,v.x)*(distance/v.magnitude);
        p[0]=a+n;p[1]=b+n;
      }else{
        final arc=d.tool=='Дуга';
        final center=arc?p[1]:a;
        final r=center.distanceTo(arc?a:b);
        if(r<.01||r+distance<.01||center.distanceTo(b)<.01)throw StateError('Отступ больше радиуса');
        if(arc)p[0]=center+(a-center)*((r+distance)/r);
        p[p.length-1]=center+(b-center)*((r+distance)/center.distanceTo(b));
      }
      copies.add(copy);
    }
    all.addAll(copies);
  }

  void join(List<DraftEntity> all,String action,double radius){
    selected.removeWhere((d)=>!all.contains(d)||!editable(d));
    if(locked||selected.length!=2||selected.any((d)=>!['Линия','Полилиния'].contains(d.tool)))throw StateError('Выберите два отрезка');
    final a=selected.first,b=selected.last;
    final p=a.points.first,q=b.points.first,u=a.points.last-p,v=b.points.last-q;
    double cross(DraftPoint x,DraftPoint y)=>x.x*y.y-x.y*y.x;
    final den=cross(u,v);
    if(den.abs()<.00001)throw StateError('Отрезки параллельны');
    final t=cross(q-p,v)/den,s=cross(q-p,u)/den;
    final c=p+u*t;
    if(!c.x.isFinite||!c.y.isFinite||c.magnitude>2000000)throw StateError('Пересечение слишком далеко');
    if(action=='Обрезать'||action=='Удлинить'){
      if(action=='Обрезать'&&(t<=0||t>=1)||action=='Удлинить'&&t>=0&&t<=1)throw StateError('Поменяйте порядок выбора или операцию');
      a.points[t<.5?0:1]=c;
      return;
    }
    final i=t<.5?0:1,j=s<.5?0:1;
    final x=a.points[1-i]-c,y=b.points[1-j]-c;
    final m=x*(1/x.magnitude),n=y*(1/y.magnitude);
    final half=math.acos((m.x*n.x+m.y*n.y).clamp(-1.0,1.0))*.5;
    final round=action=='Скруглить';
    final cut=round?radius/math.tan(half):radius;
    if(!cut.isFinite||cut<=0||cut>=math.min(x.magnitude,y.magnitude))throw StateError('Уменьшите размер в поле X');
    final e=c+m*cut,f=c+n*cut;
    final mid=c+(m+n)*(radius/(2*math.cos(half)*math.sin(half)));
    a.points[i]=e;b.points[j]=f;
    all.add(DraftEntity(round?'Дуга':'Линия',[e,if(round)mid,f],layer:a.layer,color:a.color,weight:a.weight,pattern:a.pattern));
  }

  void transform(List<DraftEntity> all,String action,double dx,double dy,int count){
    selected.removeWhere((d)=>!all.contains(d));
    selected.removeWhere((d)=>!editable(d));
    if(locked||selected.isEmpty)return;
    if(action=='Блокировать'){for(final d in selected)d.frozen=true;selected.clear();return;}
    if(action=='Удалить'){all.removeWhere(selected.contains);selected.clear();return;}
    final c=bounds(selected.expand((d)=>d.points)).center;
    final id=DateTime.now().microsecondsSinceEpoch.toString();
    for(final d in selected){
      if(action=='Группа'||action=='Разгруппировать'){d.group=action=='Группа'?id:'';continue;}
      if(action=='Стиль'){d.weight=weight;d.color=color;d.pattern=pattern;d.layer=layer;continue;}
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
      if(d.points.isEmpty||ops.hidden.contains(d.layer))continue;
      final p=d.points.map(at).toList(),a=p.first,b=p.last;
      final paint=Paint()..color=ops.selected.contains(d)?Colors.cyanAccent:Color(d.color)..strokeWidth=d.weight/z..style=PaintingStyle.stroke;
      final rect=Rect.fromPoints(a,b);
      String label=d.note;
      Offset anchor=b;
      final r=(b-a).distance;
      void segment(Offset x,Offset y){
        if(d.pattern==0){canvas.drawLine(x,y,paint);return;}
        final len=(y-x).distance;
        if(len==0)return;
        final step=math.max(10/z,len/800),u=(y-x)/len;
        for(double k=0;k<len;k+=step)canvas.drawLine(x+u*k,x+u*math.min(len,k+step*(d.pattern==1 ? .62:.18)),paint);
      }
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
          segment(a,b);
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
