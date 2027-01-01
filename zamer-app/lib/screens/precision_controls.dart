part of 'planning_objects_screen.dart';

extension _Precision on _PlanningObjectsScreenState {
  Widget _movementReadout(PlanObject? moving){
    final delta=moving==null||_dragWorld==null?Offset.zero:centerOf(moving)-_dragWorld!;
    String axis(double v)=>v.round()>0?'+${v.round()}':'${v.round()}';
    final prefix=_fine?(_blocked?'Предел':'Точно'):_onMagnet?'Привязка':'Сдвиг';
    final text=moving==null?(_picked.isNotEmpty||_held?.pinned==true?'Отпусти для выбора':'Веди точно · отпусти для выбора'):
        '$prefix   X ${axis(delta.dx)}   Y ${axis(delta.dy)} мм';
    return Positioned(top:12,left:12,right:12,child:IgnorePointer(child:Center(
      child:Material(color:const Color(0xf538302c),borderRadius:BorderRadius.circular(20),elevation:3,
        child:Padding(padding:const EdgeInsets.symmetric(horizontal:14,vertical:8),
          child:Text(text,key:const ValueKey('move-readout'),maxLines:1,overflow:TextOverflow.ellipsis,
            style:const TextStyle(color:Color(0xffffebce),fontSize:13,fontWeight:FontWeight.w600)))))));
  }

  Future<void> _assemble(PlanObject anchor)async{
    final group=ObjectCatalog.byId(anchor.catalogId).group;
    final options=ObjectCatalog.placeable.where((p)=>p.mount==CatalogMount.floor&&
      (p.group==group||group=='Кухня'&&{'zm_k07','zm_k07s','zm_k05'}.contains(p.id)));
    final parts=<PlanObject>[];
    final id='row-${DateTime.now().microsecondsSinceEpoch}';
    var left=false;
    await showModalBottomSheet<void>(context:context,isScrollControlled:true,showDragHandle:true,
      builder:(ctx)=>StatefulBuilder(builder:(ctx,refresh){
        final row=cabinetRun(anchor,parts,left,id);
        final length=row.fold<double>(anchor.widthMm,(a,p)=>a+p.widthMm);
        final blocked=row.any((p)=>SpaceCheckService.intersectsWall(widget.floor,p)||
          widget.floor.planObjects.any((q)=>q!=anchor&&SpaceCheckService.overlappingVolumePairs(p,q).isNotEmpty));
        return SafeArea(child:SizedBox(height:MediaQuery.sizeOf(ctx).height*.65,child:Column(children:[
          Text('$group · ${length.round()} мм',style:Theme.of(ctx).textTheme.titleLarge),
          Wrap(spacing:8,children:[for(final side in [true,false])ChoiceChip(
            label:Text(side?'Влево':'Вправо'),selected:left==side,onSelected:(_)=>refresh(()=>left=side))]),
          SizedBox(height:54,child:ListView(scrollDirection:Axis.horizontal,children:[
            for(final item in options)Padding(padding:const EdgeInsets.only(left:6),child:ActionChip(
              label:Text('+ ${item.name}'),onPressed:()=>refresh(()=>parts.add(PlanObject(
                id:item.id,type:item.type,catalogId:item.id,label:item.name,xMm:0,yMm:0,
                widthMm:item.widthMm,heightMm:item.heightMm,depthMm:item.depthMm)))))])),
          Expanded(child:ListView(children:[
            ListTile(title:Text(ObjectCatalog.byId(anchor.catalogId).name),subtitle:Text('Основа · ${anchor.widthMm.round()} мм')),
            for(final p in parts)ListTile(key:ObjectKey(p),title:Text(p.label),
              trailing:IconButton(icon:const Icon(Icons.remove_circle_outline),onPressed:()=>refresh(()=>parts.remove(p))),
              subtitle:Wrap(spacing:4,children:[for(final size in [300,400,450,600,800,900,1200,p.widthMm.round()].toSet())
                ChoiceChip(label:Text('$size'),selected:p.widthMm==size,onSelected:(_)=>refresh(()=>p.widthMm=size.toDouble()))]))])),
          if(blocked)const Text('Ряд упирается в стену или мебель'),
          FilledButton(onPressed:blocked||parts.isEmpty?null:(){
            anchor.bundle=id;
            widget.floor.planObjects.addAll(row);
            Navigator.pop(ctx);
            unawaited(_commitSet(anchor));
          },child:Text('Добавить модули · ${parts.length}')),
        ])));
      }));
  }

  void _hint(String text){
    ScaffoldMessenger.of(context)..hideCurrentSnackBar()..showSnackBar(SnackBar(content:Text(text),duration:const Duration(seconds:2)));
  }
  Future<void> _commitSet(PlanObject o)async{
    for(final v in members(widget.floor,o)){_syncLightingElectricalPoint(v);}
    if(mounted)setState((){});
    await widget.onChanged();
  }
  Future<void> _distance(PlanObject o,WallGap gap)async{
    var value=gap.mm.round().toString();
    final edit=TextEditingController(text:value)..selection=TextSelection(baseOffset:0,extentOffset:value.length);
    final mm=await showDialog<double>(context:context,builder:(ctx){
      void apply(String input){
        final n=double.tryParse(input.replaceAll(',','.'));
        if(n!=null&&n.isFinite&&n>=0)Navigator.pop(ctx,n);
      }
      return AlertDialog(title:const Text('Отступ от стены'),content:TextFormField(
        controller:edit,autofocus:true,onChanged:(s)=>value=s,
        onFieldSubmitted:apply,
        keyboardType:TextInputType.number,decoration:const InputDecoration(suffixText:'мм',labelText:'До грани предмета')),
        actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Отмена')),
          FilledButton(onPressed:()=>apply(value),child:const Text('Применить'))]);
    });
    Future<void>.delayed(const Duration(milliseconds:500),edit.dispose);
    if(!mounted||mm==null||!widget.floor.planObjects.contains(o))return;
    if(!setGap(widget.floor,o,gap,mm)){_hint('На пути стена или предмет закреплён');return;}
    await _commitSet(o);
  }

  Future<void> _editGroup(PlanObject o)async{
    final floor=widget.floor;
    final chosen=members(floor,o).toSet();
    final items=floor.planObjects.where((v)=>v!=o&&!v.pinned&&(v.bundle.isEmpty||v.bundle==o.bundle)).toList()
      ..sort((a,b)=>(centerOf(a)-centerOf(o)).distance.compareTo((centerOf(b)-centerOf(o)).distance));
    final action=await showModalBottomSheet<String>(context:context,showDragHandle:true,isScrollControlled:true,
      builder:(ctx)=>StatefulBuilder(builder:(ctx,refresh)=>SizedBox(height:MediaQuery.sizeOf(ctx).height*.65,
      child:SafeArea(child:Column(children:[
        Text('Группа · ${chosen.length}',style:Theme.of(ctx).textTheme.titleLarge),
        const Text('Выравнивание по выбранному предмету'),
        Expanded(child:ListView.builder(itemCount:items.length,itemBuilder:(_,i){
          final v=items[i];
          return CheckboxListTile(value:chosen.contains(v),title:Text(v.label.isEmpty?v.type.label:v.label),
            subtitle:Text('${(centerOf(v)-centerOf(o)).distance.round()} мм · ${v.widthMm.round()} × ${v.depthMm.round()}'),
            onChanged:(yes)=>refresh((){if(yes==true){chosen.add(v);}else{chosen.remove(v);}}));
        })),
        Wrap(alignment:WrapAlignment.center,children:[
          for(final q in const [('left',Icons.align_horizontal_left,'По левому краю'),('top',Icons.align_vertical_top,'По верху'),
            ('row',Icons.align_vertical_center,'В ряд'),('col',Icons.align_horizontal_center,'В колонку')])
            IconButton(tooltip:q.$3,onPressed:chosen.length<2?null:()=>Navigator.pop(ctx,q.$1),icon:Icon(q.$2)),
        ]),
        Wrap(spacing:8,children:[
          if(o.bundle.isNotEmpty)TextButton(onPressed:()=>Navigator.pop(ctx,'clear'),child:const Text('Разобрать')),
          FilledButton(onPressed:chosen.length<2?null:()=>Navigator.pop(ctx,'link'),child:const Text('Сгруппировать')),
        ])
      ])))));
    if(!mounted||action==null)return;
    if(action=='link'||action=='clear'){
      for(final v in members(floor,o)){v.bundle='';}
      if(action=='link'){
        final key='set-${_id()}';
        for(final v in chosen){v.bundle=key;}
      }
    }else{
      final axis=action=='left'||action=='col'?const Offset(1,0):const Offset(0,1);
      final edge=action=='left'||action=='top';
      if(!transformSet(floor,chosen.toList(),(v)=>centerOf(v)+axis*(dot(centerOf(o)-centerOf(v),axis)+(edge?reach(v,axis)-reach(o,axis):0)))){
        _hint('Выравниванию мешает стена');return;
      }
    }
    for(final v in chosen){_syncLightingElectricalPoint(v);}
    setState((){});
    await widget.onChanged();
  }

  void _toggleMember(PlanObject o){
    final list=members(widget.floor,o);
    if(list.any((v)=>v.pinned)){_hint('Сначала открепи предмет');return;}
    HapticFeedback.selectionClick();
    setState((){
      if(_picked.contains(o.id)){_picked.removeAll(list.map((v)=>v.id));}
      else{_picked.addAll(list.map((v)=>v.id));}
      _selectedId=null;
    });
    _notifySelection();
  }
  List<PlanObject> get _batchItems=>widget.floor.planObjects.where((v)=>_picked.contains(v.id)).toList();
  Future<void> _copyPicked()=>_insertCopies(_batchItems);
  Future<void> _insertCopies(List<PlanObject> list)async{
    final copies=copySet(widget.floor,list,_id());
    if(copies.isEmpty){_hint('Нет места для копии');return;}
    widget.floor.planObjects.addAll(copies);
    for(final item in copies){_syncLightingElectricalPoint(item);}
    setState((){_selectedId=copies.first.id;_picked.clear();});
    _notifySelection();
    await widget.onChanged();
  }
  Iterable<Widget> _multiUi(Size size)sync*{
    final tx=_tx(size);
    final list=_batchItems;
    for(final (i,item) in list.indexed){
      final c=tx.origin+centerOf(item)*tx.scale;
      yield Positioned(left:c.dx-12,top:c.dy-12,child:IgnorePointer(child:CircleAvatar(radius:12,
        backgroundColor:const Color(0xff9a5c32),child:Text('${i+1}',style:const TextStyle(color:Colors.white,fontSize:12)))));
    }
    yield Positioned(left:10,top:61,child:Material(elevation:4,color:const Color(0xff322923),
      borderRadius:BorderRadius.circular(20),child:Row(mainAxisSize:MainAxisSize.min,children:[
        IconButton(tooltip:'Снять выделение',onPressed:()=>setState(_picked.clear),icon:const Icon(Icons.close)),
        Text('${list.length}'),
        IconButton(tooltip:'Копировать выделенное',onPressed:_copyPicked,icon:const Icon(Icons.copy_rounded)),
        IconButton(tooltip:'Сгруппировать',icon:const Icon(Icons.group_work_outlined),onPressed:list.length<2?null:()async{
          final id='set-${_id()}';
          for(final v in list){v.bundle=id;}
          setState((){_picked.clear();_selectedId=list.first.id;});
          _notifySelection();
          await widget.onChanged();
        }),
      ])));
  }

  Iterable<Widget> _corners(PlanObject o,Offset c,double scale,List<Rect> occupied)sync*{
    if(o.pinned||o.bundle.isNotEmpty||o.type!=PlanObjectType.furniture||
        (!_sizing&&math.min(o.widthMm,o.depthMm)*scale<48))return;
    final a=o.rotationDeg*math.pi/180;
    for(final x in [-1.0,1.0]){
      for(final y in [-1.0,1.0]){
        final at=c+Offset.fromDirection(a,x*scale*o.widthMm/2)+Offset.fromDirection(a+math.pi/2,y*scale*o.depthMm/2);
        final rect=Rect.fromCenter(center:at,width:34,height:34);
        if(!_sizing&&occupied.any((b)=>b.overlaps(rect)))continue;
        occupied.add(rect);
        yield Positioned.fromRect(key:ValueKey('grip-$x-$y'),rect:rect,
          child:GestureDetector(behavior:HitTestBehavior.opaque,
            onPanStart:(d){
              _seed=PlanObject.fromJson(o.toJson());_grip=d.globalPosition;
              setState(()=>_sizing=true);HapticFeedback.selectionClick();
            },onPanUpdate:(d){
              if(_seed!=null&&resizeCorner(widget.floor,o,_seed!,Offset(x,y),(d.globalPosition-_grip)/scale))setState((){});
            },onPanCancel:(){
              final s=_seed;
              if(s!=null){o..xMm=s.xMm..yMm=s.yMm..widthMm=s.widthMm..depthMm=s.depthMm;}
              setState((){_sizing=false;_seed=null;});
            },onPanEnd:(_){setState((){_sizing=false;_seed=null;});_commitSet(o);},
            child:Center(child:Container(width:14,height:14,decoration:BoxDecoration(
              color:const Color(0xfffff8eb),shape:BoxShape.circle,border:Border.all(width:2,color:const Color(0xffac622e)))))));
      }
    }
    if(_sizing)yield Positioned(left:64,top:58,child:IgnorePointer(child:Chip(label:Text('${o.widthMm.round()} × ${o.depthMm.round()} мм'))));
  }
  Iterable<Widget> _handles(Size size,PlanObject o)sync*{
    final tx=_tx(size);
    final c=tx.origin+centerOf(o)*tx.scale;
    if(!_sizing&&!(Offset.zero&size).contains(c))return;
    final occupied=<Rect>[];
    final radius=math.max(41.0,reach(o,const Offset(0,1))*tx.scale+27);
    final handle=_gestureSnapAngleDeg==null
        ? c+Offset(0,c.dy>radius+22?-radius:radius)
        : c+Offset.fromDirection(_dialOffset.direction+(o.rotationDeg-_dialAngle)*math.pi/180,_dialOffset.distance);
    occupied.add(Rect.fromCenter(center:handle,width:46,height:46));
    yield Positioned(left:handle.dx-22,top:handle.dy-22,width:44,height:44,
      child:GestureDetector(key:const ValueKey('rotation-handle'),behavior:HitTestBehavior.opaque,
        onTap:o.pinned?()=>_pin(o):()=>_rotateSelected(15),
        onPanDown:o.pinned?null:(d){
          _dialStart=d.globalPosition;
          _dialAngle=o.rotationDeg;
          _dialOffset=handle-c;
        },
        onPanStart:o.pinned?null:(_)=>setState(()=>_gestureSnapAngleDeg=_dialAngle),
        onPanUpdate:o.pinned?null:(d){
          final v=_dialOffset+(d.globalPosition-_dialStart);
          if(v.distance<10)return;
          final raw=_dialAngle+(v.direction-_dialOffset.direction)*180/math.pi;
          final magnet=(raw/15).round()*15.0;
          final angle=(raw-magnet).abs()<3?magnet:raw.roundToDouble();
          if(angle%360==o.rotationDeg)return;
          if(turnSet(widget.floor,o,angle-o.rotationDeg)){
            if(angle==magnet)HapticFeedback.selectionClick();
            setState(()=>_gestureSnapAngleDeg=angle);
          }
        },onPanCancel:(){
          if(_gestureSnapAngleDeg==null)return;
          turnSet(widget.floor,o,_dialAngle-o.rotationDeg);
          setState(()=>_gestureSnapAngleDeg=null);
        },
        onPanEnd:(_){setState(()=>_gestureSnapAngleDeg=null);if(_dialAngle!=o.rotationDeg)_commitSet(o);},
        child:Center(child:Material(elevation:3,color:const Color(0xff352a23),shape:const CircleBorder(),
          child:Padding(padding:const EdgeInsets.all(8),child:Icon(o.pinned?Icons.lock_outline:Icons.rotate_right,size:19,color:const Color(0xffffd6a4)))))));
    if(_gestureSnapAngleDeg==null)yield* _corners(o,c,tx.scale,occupied);
    if(_sizing||o.pinned||_gestureSnapAngleDeg!=null)return;
    for(final g in clearances(widget.floor,o)){
      final pos=tx.origin+g.face*tx.scale+g.normal*(g.mm*tx.scale/2);
      final r=Rect.fromCenter(center:pos,width:58,height:36);
      if(r.left<0||r.top<0||r.bottom>size.height||r.right>size.width||
        occupied.any((v)=>v.overlaps(r))||(pos-c).distance<30)continue;
      occupied.add(r);
      yield Positioned.fromRect(rect:r,child:GestureDetector(behavior:HitTestBehavior.opaque,
        onTap:()=>_distance(o,g),child:Center(child:Material(elevation:2,borderRadius:BorderRadius.circular(9),
          color:const Color(0xfffff7ea),child:Padding(padding:const EdgeInsets.symmetric(horizontal:6,vertical:3),
            child:Text('${g.mm.round()}',style:const TextStyle(color:Color(0xff704622),fontSize:12,fontWeight:FontWeight.w700)))))));
    }
  }
  Future<void> _pin(PlanObject o)async{
    final pin=!o.pinned;
    setState((){for(final v in members(widget.floor,o)){v.pinned=pin;}});
    _hint(pin?'Положение закреплено':'Можно перемещать');
    await widget.onChanged();
  }
}

