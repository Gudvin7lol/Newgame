import 'dart:math' as math;
import '../models/models.dart';
import 'survey_geometry.dart';

/// ASCII DXF ENTITIES, millimetres, positive Y up.
class PlanDxf{
  static String write(FloorPlan f){
    final out=StringBuffer();
    void pair(int code,Object value){out.writeln(code);out.writeln(value);}
    void entity(String name,String layer){
      pair(0,name);pair(8,layer.replaceAll(RegExp(r'[^a-zA-Z0-9_а-яА-Я .-]'),'_'));
    }
    void point(Vertex p,[int index=0]){pair(10+index,p.x);pair(20+index,-p.y);}
    void line(Vertex a,Vertex b,String layer){entity('LINE',layer);point(a);point(b,1);}
    pair(0,'SECTION');pair(2,'HEADER');pair(9,r'$INSUNITS');pair(70,4);pair(0,'ENDSEC');
    pair(0,'SECTION');pair(2,'ENTITIES');
    for(final w in f.walls){
      final a=SurveyGeometry.node(f,w.startNodeId),b=SurveyGeometry.node(f,w.endNodeId);
      if(a==b)continue;
      final layer='WALL_${w.demolition?"demolition":w.projectLayer.name}';
      final u=(b-a)*(1/a.distanceTo(b)),v=Vertex(-u.y,u.x)*(w.thicknessMm*.5);
      Vertex start=a;
      for(final o in w.openings.toList()..sort((x,y)=>x.offsetFromStartMm.compareTo(y.offsetFromStartMm))){
        final end=a+u*o.offsetFromStartMm;
        for(final k in [-1.0,1.0])line(start+v*k,end+v*k,layer);
        start=end+u*o.widthMm;
        for(final p in [end,start])line(p-v,p+v,layer);
        line(end,start,o.type.name);
      }
      for(final k in [-1.0,1.0])line(start+v*k,b+v*k,layer);
    }
    for(final d in f.drafts){
      if(d.points.isEmpty)continue;
      final a=d.points.first,b=d.points.last,l=d.layer;
      if(d.tool=='Окружность'||d.tool=='Радиус'){
        entity('CIRCLE',l);point(a);pair(40,a.distanceTo(b));
      }else if(d.tool=='Прямоугольник'||d.tool=='Штриховка'){
        final c=Vertex(a.x,b.y),e=Vertex(b.x,a.y);
        line(a,c,l);line(c,b,l);line(b,e,l);line(e,a,l);
      }else if(d.tool=='Дуга'&&d.points.length==3){
        final c=d.points[1],t=math.atan2(a.y-c.y,a.x-c.x),r=a.distanceTo(c);
        final sweep=(math.atan2(b.y-c.y,b.x-c.x)-t+math.pi)%(2*math.pi)-math.pi;
        entity('ARC',l);point(c);pair(40,r);pair(50,(-math.max(t,t+sweep)*180/math.pi)%360);pair(51,(-math.min(t,t+sweep)*180/math.pi)%360);
      }else{
        for(int i=1;i<d.points.length;i++)line(d.points[i-1],d.points[i],l);
      }
      if(d.note.isNotEmpty){entity('TEXT',l);point(b);pair(40,100);pair(1,d.note.replaceAll(RegExp(r'[\r\n]'),' '));}
    }
    pair(0,'ENDSEC');pair(0,'EOF');
    return out.toString();
  }

  static List<DraftEntity> read(String data){
    if(data.length>8000000)throw const FormatException('Файл больше 8 МБ');
    final lines=data.replaceAll('\r','').split('\n');
    final result=<DraftEntity>[];
    bool active=false;
    double factor=1;
    for(int i=0;i+1<lines.length;){
      final code=lines[i].trim(),value=lines[i+1].trim();i+=2;
      if(code=='9'&&value==r'$INSUNITS'&&i+1<lines.length){
        factor=switch(lines[i+1].trim()){'0'||'4'=>1.0,'1'=>25.4,'2'=>304.8,'5'=>10.0,'6'=>1000.0,_=>throw const FormatException('Неподдерживаемые единицы')};
      }
      if(code=='2'&&value=='ENTITIES'){active=true;continue;}
      if(!active||code!='0')continue;
      if(value=='ENDSEC')break;
      final attrs=<String,String>{};
      final vertices=<Vertex>[];
      while(i+1<lines.length&&lines[i].trim()!='0'){
        final k=lines[i].trim(),v=lines[i+1].trim();i+=2;
        attrs[k]=v;
        if(value=='LWPOLYLINE'&&k=='20')vertices.add(Vertex(double.parse(attrs['10']??'')*factor,-double.parse(v)*factor));
      }
      final layer=attrs['8']??'0';
      double numAt(String k)=>double.parse(attrs[k]??'')*factor;
      void put(String tool,List<Vertex> pts,{String note=''}){
        if(result.length>=5000||pts.any((p)=>!p.x.isFinite||!p.y.isFinite||p.magnitude>10000000))throw const FormatException('Проверьте размер и координаты чертежа');
        result.add(DraftEntity(tool,pts,layer:layer,note:note));
      }
      if(value=='LWPOLYLINE'){
        if((int.tryParse(attrs['70']??'0')??0).isOdd&&vertices.isNotEmpty)vertices.add(vertices.first);
        for(int j=1;j<vertices.length;j++)put('Линия',[vertices[j-1],vertices[j]]);
        continue;
      }
      if(!['LINE','CIRCLE','ARC','TEXT'].contains(value))continue;
      final p=Vertex(numAt('10'),-numAt('20'));
      if(value=='LINE')put('Линия',[p,Vertex(numAt('11'),-numAt('21'))]);
      if(value=='TEXT')put('Текст',[p],note:attrs['1']??'');
      if(value=='CIRCLE')put('Окружность',[p,p+Vertex(numAt('40'),0)]);
      if(value=='ARC'){
        final r=numAt('40'),a=double.parse(attrs['50']??''),sweep=(double.parse(attrs['51']??'')-a)%360;
        Vertex arc(double deg)=>p+Vertex(math.cos(deg*math.pi/180),-math.sin(deg*math.pi/180))*r;
        if(sweep>179){put('Дуга',[arc(a),p,arc(a+sweep/2)]);put('Дуга',[arc(a+sweep/2),p,arc(a+sweep)]);}
        else{put('Дуга',[arc(a),p,arc(a+sweep)]);}
      }
    }
    if(result.isEmpty)throw const FormatException('Нет поддерживаемой 2D-графики');
    return result;
  }
}
