part of 'planning_objects_screen.dart';

extension _Precision on _PlanningObjectsScreenState {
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

  Iterable<Widget> _handles(Size size,PlanObject o)sync*{
    final tx=_tx(size);
    final c=tx.origin+centerOf(o)*tx.scale;
    if(!(Offset.zero&size).contains(c))return;
    final occupied=<Rect>[];
    final radius=math.max(41.0,reach(o,const Offset(0,1))*tx.scale+27);
    final handle=c+Offset(0,c.dy>radius+22?-radius:radius);
    occupied.add(Rect.fromCenter(center:handle,width:46,height:46));
    yield Positioned(left:handle.dx-22,top:handle.dy-22,width:44,height:44,
      child:GestureDetector(key:const ValueKey('rotation-handle'),behavior:HitTestBehavior.opaque,
        onTap:o.pinned?()=>_pin(o):()=>_rotateSelected(15),
        onPanStart:o.pinned?null:(d){
          _dialStart=d.globalPosition;
          _dialAngle=o.rotationDeg;
          _dialOffset=handle-c;
        },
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
        },onPanCancel:(){turnSet(widget.floor,o,_dialAngle-o.rotationDeg);setState(()=>_gestureSnapAngleDeg=null);},
        onPanEnd:(_){setState(()=>_gestureSnapAngleDeg=null);if(_dialAngle!=o.rotationDeg)_commitSet(o);},
        child:Center(child:Material(elevation:3,color:const Color(0xff352a23),shape:const CircleBorder(),
          child:Padding(padding:const EdgeInsets.all(8),child:Icon(o.pinned?Icons.lock_outline:Icons.rotate_right,size:19,color:const Color(0xffffd6a4)))))));
    if(o.pinned||_gestureSnapAngleDeg!=null)return;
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

