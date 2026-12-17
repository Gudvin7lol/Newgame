import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'scan_apartment.dart';
import 'scan_room.dart';
import 'scan_opening.dart';

class ScanApartmentScreen extends StatefulWidget {
  final ScanRoom? current;
  final List<ScanOpening> openings;
  const ScanApartmentScreen({super.key,this.current,this.openings=const []});
  @override
  State<ScanApartmentScreen> createState()=>_ScanApartmentScreenState();
}
class _ScanApartmentScreenState extends State<ScanApartmentScreen>{
  static const key='zamer.scan.apartment.v1';
  ScanApartment project=ScanApartment();
  bool loading=true,saving=false,added=false,iso=false,loadFailed=false;
  @override
  void initState(){super.initState();load();}
  Future<void> load()async{
    try{
      final prefs=await SharedPreferences.getInstance(),raw=prefs.getString(key);
      final result=raw==null?ScanApartment():ScanApartment.fromJson(jsonDecode(raw) as Map<String,dynamic>);
      if(mounted)setState(()=>project=result);
    }catch(e){if(mounted){setState(()=>loadFailed=true);message('Не удалось прочитать проект: $e');}}
    finally{if(mounted)setState(()=>loading=false);}
  }
  void message(String s)=>ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(s)));
  Future<bool> persist(ScanApartment next)async{
    if(saving||loadFailed)return false;
    setState(()=>saving=true);
    try{
      final prefs=await SharedPreferences.getInstance();
      if(!await prefs.setString(key,jsonEncode(next.toJson())))throw StateError('Запись не выполнена');
      if(mounted)setState(()=>project=next);
      return true;
    }catch(e){if(mounted)message('Ошибка сохранения: $e');return false;}
    finally{if(mounted)setState(()=>saving=false);}
  }
  Future<void> addCurrent()async{
    var name='Комната ${project.rooms.length+1}';
    final answer=await showDialog<String>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Сохранить помещение'),
      content:TextFormField(initialValue:name,onChanged:(v)=>name=v,decoration:const InputDecoration(labelText:'Название')),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Отмена')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,name),child:const Text('Сохранить'))]));
    if(!mounted||answer==null||widget.current==null)return;
    try{if(await persist(project.add(answer,widget.current!,widget.openings))&&mounted)setState(()=>added=true);}
    catch(e){if(mounted)message(e.toString());}
  }
  List<(int,int)> get availableDoors=>[
    for(var i=0;i<project.rooms.length;i++)if(project.rooms[i].placement!=null)
      for(var j=0;j<project.rooms[i].openings.length;j++)
        if(project.rooms[i].openings[j].kind==OpeningKind.door&&!project.doorUsed(i,j))(i,j)
  ];
  String doorLabel(int room,int door){
    final r=project.rooms[room],o=r.openings[door];
    return '${r.name} · ст. ${o.wallIndex+1} · ${o.offsetMm.round()} / ${o.widthMm.round()} мм';
  }
  Future<void> connect(int child)async{
    final parents=availableDoors;
    final own=[for(var j=0;j<project.rooms[child].openings.length;j++)if(project.rooms[child].openings[j].kind==OpeningKind.door)j];
    if(parents.isEmpty||own.isEmpty){message('Нужны отмеченные двери с обеих сторон перехода');return;}
    var selected=0,door=own.first;var gap='';
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,local)=>AlertDialog(
      title:Text('Соединить: ${project.rooms[child].name}'),
      content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        const Text('Выберите одну и ту же дверь с двух сторон. Измерьте расстояние между внутренними плоскостями стен.'),
        DropdownButtonFormField<int>(initialValue:selected,isExpanded:true,decoration:const InputDecoration(labelText:'Дверь в проекте'),
          items:[for(var i=0;i<parents.length;i++)DropdownMenuItem(value:i,child:Text(doorLabel(parents[i].$1,parents[i].$2),overflow:TextOverflow.ellipsis))],
          onChanged:(v)=>local(()=>selected=v!)),
        DropdownButtonFormField<int>(initialValue:door,isExpanded:true,decoration:const InputDecoration(labelText:'Дверь новой комнаты'),
          items:[for(final j in own)DropdownMenuItem(value:j,child:Text(doorLabel(child,j),overflow:TextOverflow.ellipsis))],
          onChanged:(v)=>local(()=>door=v!)),
        TextField(keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Расстояние между стенами, мм'),onChanged:(v)=>gap=v),
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Отмена')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Соединить'))])));
    if(!mounted||yes!=true)return;
    final distance=double.tryParse(gap.replaceAll(',','.'));
    if(distance==null){message('Введите измеренную толщину в мм, 0 если зазора нет');return;}
    try{final p=parents[selected];await persist(project.join(p.$1,p.$2,child,door,distance));}
    catch(e){if(mounted)message(e.toString());}
  }
  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('Квартира · Scan')),
    body:loading?const Center(child:CircularProgressIndicator()):ListView(padding:const EdgeInsets.all(16),children:[
      Text('${project.rooms.length} помещений · ${project.totalArea.toStringAsFixed(2)} м²',style:Theme.of(context).textTheme.titleLarge),
      const Text('Проект хранится на телефоне. Несоединённые комнаты не входят в общий план.'),
      if(widget.current!=null&&!added)FilledButton.icon(onPressed:saving||loadFailed?null:addCurrent,icon:const Icon(Icons.save),label:const Text('Сохранить текущую комнату')),
      if(project.rooms.any((r)=>r.placement!=null))...[
        SegmentedButton<bool>(segments:const [ButtonSegment(value:false,label:Text('План')),ButtonSegment(value:true,label:Text('Объём'))],selected:{iso},onSelectionChanged:(v)=>setState(()=>iso=v.first)),
        SizedBox(height:340,child:InteractiveViewer(minScale:0.8,maxScale:5,child:CustomPaint(painter:_ApartmentPainter(project,iso),size:const Size(320,340)))),
      ],
      for(var i=0;i<project.rooms.length;i++)
        ListTile(title:Text(project.rooms[i].name),
          subtitle:Text('${project.rooms[i].room.areaM2.toStringAsFixed(2)} м² · ${project.rooms[i].openings.where((o)=>o.kind==OpeningKind.door).length} дверей · ${project.rooms[i].placement==null?"не соединена":"на плане"}'),
          trailing:project.rooms[i].placement==null?TextButton(onPressed:saving||loadFailed?null:()=>connect(i),child:const Text('Соединить')):const Icon(Icons.check_circle_outline)),
      if(project.rooms.isNotEmpty)OutlinedButton.icon(onPressed:()async{
        await Clipboard.setData(ClipboardData(text:jsonEncode(project.toJson())));
        if(mounted)message('JSON проекта скопирован');
      },icon:const Icon(Icons.copy),label:const Text('Копировать JSON проекта')),
      const Text('Стыковка приблизительная. Толщина между помещениями вводится вручную.'),
    ]));
}
class _ApartmentPainter extends CustomPainter{
  final ScanApartment project;final bool iso;
  _ApartmentPainter(this.project,this.iso);
  @override
  void paint(Canvas canvas,Size size){
    final rooms=project.rooms.where((r)=>r.placement!=null).toList();
    if(rooms.isEmpty)return;
    Offset projectPoint(ScanPoint p,double y)=>iso?Offset((p.x-p.z)*0.866,(p.x+p.z)*0.5-y):Offset(p.x,p.z);
    final all=[for(final r in rooms)for(final p in r.world)...[projectPoint(p,0),if(iso)projectPoint(p,r.room.heightMm)]];
    final x0=all.map((p)=>p.dx).reduce(math.min),x1=all.map((p)=>p.dx).reduce(math.max);
    final y0=all.map((p)=>p.dy).reduce(math.min),y1=all.map((p)=>p.dy).reduce(math.max);
    final scale=math.min((size.width-36)/math.max(1.0,x1-x0),(size.height-36)/math.max(1.0,y1-y0));
    Offset fit(Offset p)=>Offset(size.width/2+(p.dx-(x0+x1)/2)*scale,size.height/2+(p.dy-(y0+y1)/2)*scale);
    Path poly(List<Offset> ps)=>Path()..addPolygon(ps.map(fit).toList(),true);
    final edge=Paint()..color=const Color(0xff73d6b1)..style=PaintingStyle.stroke..strokeWidth=1.5;
    for(final r in rooms){
      final world=r.world,floor=world.map((p)=>projectPoint(p,0)).toList();
      final shape=poly(floor);
      canvas.drawPath(shape,Paint()..color=const Color(0xff27423c));canvas.drawPath(shape,edge);
      for(var i=0;i<world.length;i++){
        final j=(i+1)%world.length,a=world[i],b=world[j],len=a.distanceTo(b);
        Offset at(double t,double y)=>projectPoint(ScanPoint(a.x+(b.x-a.x)*t/len,a.z+(b.z-a.z)*t/len),y);
        final holes=r.openings.where((o)=>o.wallIndex==i);
        if(iso){
          var wall=poly([floor[i],floor[j],projectPoint(b,r.room.heightMm),projectPoint(a,r.room.heightMm)]);
          for(final o in holes){wall=Path.combine(PathOperation.difference,wall,poly([at(o.offsetMm,o.bottomMm),at(o.endMm,o.bottomMm),at(o.endMm,o.topMm),at(o.offsetMm,o.topMm)]));}
          canvas.drawPath(wall,Paint()..color=const Color(0x3373d6b1));canvas.drawPath(wall,edge);
        }else{
          for(final o in holes){canvas.drawLine(fit(at(o.offsetMm,0)),fit(at(o.endMm,0)),Paint()..color=(o.kind==OpeningKind.door?const Color(0xffefb36c):const Color(0xff76baff))..strokeWidth=4);}
        }
      }
      final center=fit(Offset(floor.map((p)=>p.dx).reduce((a,b)=>a+b)/floor.length,floor.map((p)=>p.dy).reduce((a,b)=>a+b)/floor.length));
      final text=TextPainter(text:TextSpan(text:r.name,style:const TextStyle(color:Colors.white,fontSize:11)),textDirection:TextDirection.ltr,maxLines:1)..layout(maxWidth:100);
      text.paint(canvas,center-Offset(text.width/2,text.height/2));
    }
  }
  @override
  bool shouldRepaint(covariant _ApartmentPainter old)=>old.project!=project||old.iso!=iso;
}
