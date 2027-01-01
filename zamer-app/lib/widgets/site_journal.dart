part of 'element_attachments.dart';

String _date(DateTime t)=>'${t.day.toString().padLeft(2,'0')}.${t.month.toString().padLeft(2,'0')}.${t.year} · ${t.toString().substring(11,16)}';

class SiteJournal extends StatefulWidget {
  const SiteJournal(this.project,this.onChanged,{super.key});
  final MeasureProject project;
  final Future<void> Function() onChanged;
  @override
  State<SiteJournal> createState()=>_SiteJournalState();
}
class _SiteJournalState extends State<SiteJournal>{
  String query='',room='';
  @override
  Widget build(BuildContext context){
    final entries=<Widget>[];
    final rooms=<String,String>{};
    for(final f in widget.project.floors){
      final faces=GeometryService.roomFaces(f);
      final paths=<String,Path>{};
      for(final face in faces){
        final meta=f.roomMetaByKey(face.key);
        if(meta==null)continue;
        paths[meta.id]=Path()..addPolygon([for(final p in face.innerPolygon) Offset(p.x,p.y)],true);
      }
      final labels=<String,String>{};
      final locations=<String,Set<String>>{};
      void locate(String key,String label,double x,double y){
        labels[key]=label;
        (locations[key]??=<String>{}).addAll([for(final e in paths.entries)if(e.value.contains(Offset(x,y)))e.key]);
      }
      for(final v in f.planObjects){locate('object:${v.id}',v.label.isEmpty?v.type.label:v.label,v.xMm,v.yMm);}
      for(final v in f.electricalPoints){locate('point:${v.id}',v.label.isEmpty?'Электроточка':v.label,v.xMm,v.yMm);}
      for(final v in f.serviceRuns){if(!f.attachments.containsKey('run:${v.id}'))continue;
        for(final (i,p) in v.points.indexed){
          locate('run:${v.id}',v.type.label,p.xMm,p.yMm);
          if(i>0){
            final a=v.points[i-1];
            locate('run:${v.id}',v.type.label,(p.xMm+a.xMm)/2,(p.yMm+a.yMm)/2);
          }
        }}
      for(final n in f.nodes){labels['node:${n.id}']='Узел стены';}
      for(final w in f.walls){
        final names={for(final face in faces)if(face.edges.any((e)=>e.wallId==w.id)) f.roomMetaByKey(face.key)?.id}.whereType<String>().toSet();
        final title='Стена ${f.walls.indexOf(w)+1}';
        locations['wall:${w.id}']=names;
        for(final id in [w.startNodeId,w.endNodeId]){
          (locations['node:$id']??=<String>{}).addAll(names);
        }
        labels['wall:${w.id}']=title;
        for(final v in w.openings){
          locations['opening:${v.id}']=names;
          labels['opening:${v.id}']='${v.type==OpeningType.window?'Окно':'Проём'} · $title';
        }
      }
      for(final p in f.electricalPoints){
        final ids=locations['point:${p.id}']!;
        if(ids.isEmpty&&p.wallId!=null)ids.addAll(locations['wall:${p.wallId}']??const <String>{});
      }
      final net=f.electricalNetwork;
      if(net!=null)for(final c in net.cables){
        final key='cable:${c.id}';
        if(!f.attachments.containsKey(key))continue;
        final name='Кабель ${c.cableSpec??""} · ${labels["point:${c.fromPointId}"]??"?"} → ${labels["point:${c.toPointId}"]??"?"}';
        labels[key]=name;
        locations[key]={...?locations['point:${c.fromPointId}'],...?locations['point:${c.toPointId}']};
        for(final path in net.routes3d.where((v)=>v.id==c.route3dId)){
          for(final p in path.vertices){locate(key,name,p.xMm,p.yMm);}
        }
      }
      for(final meta in f.roomMetas){
        for(final zone in meta.ceiling.zones){
          locations['zone:${zone.id}']={meta.id};
          labels['zone:${zone.id}']='Зона потолка · ${meta.name}';
        }
        rooms['${f.id}/${meta.id}']='${f.name} · ${meta.name}';
        for(final tag in ['room','ceiling','heat']){locations['$tag:${meta.id}']={meta.id};}
        labels['room:${meta.id}']=meta.name;
        labels['ceiling:${meta.id}']='Потолок · ${meta.name}';
        labels['heat:${meta.id}']='Тёплый пол · ${meta.name}';
      }
      for(final key in {...f.attachments.keys,for(final m in f.roomMetas)'room:${m.id}'}){
        final meta=f.roomMetas.where((v)=>'room:${v.id}'==key).firstOrNull;
        final files=f.attachments[key];
        final photos=meta?.photoPaths??files?.photoPaths??const <String>[];
        final notes=meta?.notes??files?.notes??'';
        final captions=meta?.photoCaptions??files?.captions??const <String>[];
        final audio=files?.audio.length??0;
        if(photos.isEmpty&&notes.isEmpty&&audio==0)continue;
        final ids=locations[key]??<String>{};
        if(room.isNotEmpty&&!ids.any((id)=>room=='${f.id}/$id'))continue;
        final title=labels[key]??(key.startsWith('cable:')?'Кабель':key.startsWith('zone:')?'Зона потолка':'Архив элемента');
        final place=[f.name,for(final v in f.roomMetas)if(ids.contains(v.id)&&v!=meta)v.name].join(' · ');
        if(![place,title,notes,...captions].join(' ').toLowerCase().contains(query))continue;
        entries.add(Card(child:Padding(padding:const EdgeInsets.all(13),child:Column(
          crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Text(place,style:Theme.of(context).textTheme.labelSmall),
            Text(title,style:Theme.of(context).textTheme.titleMedium),
            if(notes.isNotEmpty)Text(notes,maxLines:4,overflow:TextOverflow.ellipsis),
            if(audio>0)Text('Аудиозаписей · $audio'),
            if(photos.isNotEmpty)SizedBox(height:110,child:ListView.builder(scrollDirection:Axis.horizontal,itemCount:photos.length,
              itemBuilder:(_,i)=>Padding(padding:const EdgeInsets.only(right:6,top:6),child:SizedBox(width:126,child:Column(children:[
                Image.file(File(photos[i]),height:76,width:126,fit:BoxFit.cover,cacheWidth:320,
                  errorBuilder:(_,__,___)=>const Icon(Icons.broken_image)),
                if(i<captions.length)Text(captions[i],maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:11)),
              ]))))),
            ElementAttachments(f,key,title,()async{await widget.onChanged();if(mounted)setState((){});},room:meta)
          ]))));
      }
    }
    return Scaffold(appBar:AppBar(title:const Text('Журнал объекта')),body:SafeArea(child:Column(children:[
      Padding(padding:const EdgeInsets.all(12),child:TextField(onChanged:(s)=>setState(()=>query=s.trim().toLowerCase()),
        decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'Помещение, заметка или подпись'))),
      SizedBox(height:48,child:ListView(scrollDirection:Axis.horizontal,children:[
        for(final e in {'':'Вся квартира',...rooms}.entries)Padding(padding:const EdgeInsets.only(left:8),child:ChoiceChip(
          selected:room==e.key,label:Text(e.value),onSelected:(_)=>setState(()=>room=e.key)))
      ])),
      if(entries.isEmpty)const Expanded(child:Center(child:Text('Нет записей по этому запросу')))
      else Expanded(child:ListView(padding:const EdgeInsets.all(10),children:entries))
    ])));
  }
}

class _Ink extends CustomPainter{
  _Ink(this.marks,this.picture);
  final ui.Image picture;
  final List<(String,List<Offset>,String)> marks;
  @override
  void paint(Canvas canvas,Size size){
    final k=size.width/picture.width;
    canvas.scale(k);
    canvas.drawImage(picture,Offset.zero,Paint()..filterQuality=FilterQuality.medium);
    final u=picture.width/360;
    final pen=Paint()..color=const Color(0xffff5525)..strokeWidth=3*u..strokeCap=StrokeCap.round..style=PaintingStyle.stroke;
    for(final (mode,points,txt) in marks){
      final a=points.first,b=points.last;
      if(mode=='Перо'){canvas.drawPoints(ui.PointMode.polygon,points,pen);continue;}
      if(mode!='Текст'){
        canvas.drawLine(a,b,pen);
        for(final d in [-.5,.5]){
          canvas.drawLine(b,b-Offset.fromDirection((b-a).direction+d,12*u),pen);
          if(mode=='Размер')canvas.drawLine(a,a+Offset.fromDirection((b-a).direction+d,12*u),pen);
        }
      }
      if(txt.isNotEmpty){
        final tp=TextPainter(textDirection:TextDirection.ltr,text:TextSpan(text:' $txt ',style:TextStyle(
          fontSize:15*u,fontWeight:FontWeight.bold,backgroundColor:const Color(0xe628211e),color:Colors.white)))..layout(maxWidth:picture.width*.85);
        final mid=(a+b)/2;
        tp.paint(canvas,Offset((mid.dx-tp.width/2).clamp(0.0,picture.width-tp.width).toDouble(),(mid.dy-tp.height/2).clamp(0.0,math.max(0.0,picture.height-tp.height)).toDouble()));
        tp.dispose();
      }
    }
  }
  @override
  bool shouldRepaint(_Ink old)=>true;
}

Future<String?> _annotate(BuildContext context,String path)async{
  final pic=await decodeImageFromList(await File(path).readAsBytes());
  if(!context.mounted){pic.dispose();return null;}
  final marks=<(String,List<Offset>,String)>[];
  var mode='Перо',label='';
  var saving=false;
  return Navigator.push<String>(context,MaterialPageRoute(builder:(ctx)=>StatefulBuilder(builder:(ctx,refresh)=>
    Scaffold(appBar:AppBar(title:const Text('Разметка'),actions:[
      IconButton(onPressed:marks.isEmpty?null:()=>refresh(marks.removeLast),icon:const Icon(Icons.undo)),
      TextButton(onPressed:marks.isEmpty||saving?null:()async{
        refresh(()=>saving=true);
        try{
          final rec=ui.PictureRecorder();
          _Ink(marks,pic).paint(Canvas(rec),Size(pic.width.toDouble(),pic.height.toDouble()));
          final picture=rec.endRecording();
          final result=await picture.toImage(pic.width,pic.height);
          picture.dispose();
          final bytes=await result.toByteData(format:ui.ImageByteFormat.png);
          result.dispose();
          final dir=await getTemporaryDirectory();
          final tmp=File('${dir.path}/mark-${DateTime.now().microsecondsSinceEpoch}.png');
          await tmp.writeAsBytes(bytes!.buffer.asUint8List());
          if(ctx.mounted)Navigator.pop(ctx,tmp.path);
        }catch(_){if(ctx.mounted){refresh(()=>saving=false);ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content:Text('Ошибка записи фото')));}}
      },child:const Text('Готово'))
    ]),body:SafeArea(child:Column(children:[
      Wrap(spacing:4,children:[for(final s in const ['Перо','Стрелка','Размер','Текст'])
        ChoiceChip(label:Text(s),selected:mode==s,onSelected:(_)=>refresh(()=>mode=s))]),
      if(mode=='Размер'||mode=='Текст')Padding(padding:const EdgeInsets.all(8),child:TextFormField(initialValue:label,onChanged:(s)=>label=s,
        decoration:InputDecoration(labelText:mode=='Размер'?'Введи размер с единицами':'Текст подписи'))),
      Expanded(child:Center(child:AspectRatio(aspectRatio:pic.width/pic.height,child:LayoutBuilder(builder:(_,box){
        Offset at(Offset p)=>p*(pic.width/box.maxWidth);
        void begin(Offset p){
          FocusScope.of(ctx).unfocus();
          if((mode=='Размер'||mode=='Текст')&&label.trim().isEmpty)return;
          refresh(()=>marks.add((mode,[at(p)],mode=='Размер'||mode=='Текст'?label:'')));
        }
        return GestureDetector(onTapUp:(d){if(mode=='Текст')begin(d.localPosition);},
          onPanStart:(d)=>begin(d.localPosition),onPanUpdate:(d){
            if(marks.isNotEmpty&&marks.last.$1==mode&&mode!='Текст'&&(mode!='Размер'||label.trim().isNotEmpty)){
              refresh(()=>marks.last.$2.add(at(d.localPosition)));
            }
          },child:CustomPaint(painter:_Ink(marks,pic),size:box.biggest));
      }))))
    ]))))));
}

