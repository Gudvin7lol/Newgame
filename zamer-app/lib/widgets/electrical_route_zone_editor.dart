import 'package:flutter/material.dart';
import '../models/models.dart';
import '../models/electrical_network.dart';
import '../models/electrical_route_3d.dart';
import '../services/electrical_route_service.dart';
import '../services/electrical_route_zone_search.dart';
import 'electrical_route_plan_preview.dart';

/// User must explicitly mark the horizontal permitted region and exclusions.
class ElectricalRouteZoneEditor extends StatefulWidget {
  const ElectricalRouteZoneEditor({super.key,required this.floor,required this.cable,
    required this.initial,required this.z,required this.method});
  final FloorPlan floor;
  final ElectricalCableRecord cable;
  final ElectricalRoute3d initial;
  final double z;
  final ElectricalInstallationMethod method;
  @override
  State<ElectricalRouteZoneEditor> createState()=>_ElectricalRouteZoneEditorState();
}
class _ElectricalRouteZoneEditorState extends State<ElectricalRouteZoneEditor>{
  ElectricalRouteZone? allowed;
  final excluded=<ElectricalRouteZone>[];
  ElectricalRouteVertex? pending;
  bool markingAllowed=true;
  ElectricalRoute3d? result;
  String? error;
  final clearance=TextEditingController(text:'10');
  @override
  void dispose(){clearance.dispose();super.dispose();}
  void mark(ElectricalRouteVertex v){
    setState((){
      if(pending==null){pending=v;error=null;return;}
      final r=ElectricalRouteZone.corners(pending!,v);pending=null;
      if(!r.valid){error='Отметь два разных угла прямоугольника.';return;}
      if(markingAllowed){allowed=r;markingAllowed=false;}
      else if(excluded.length<20){excluded.add(r);}
      else{error='Не более 20 запретных зон.';return;}
      result=null;error=null;
    });
  }
  void compute(){
    final bounds=allowed;
    if(bounds==null)return;
    try{
      final gap=double.tryParse(clearance.text.replaceAll(',','.'));
      if(gap==null)throw const FormatException('Введи отступ в мм.');
      final next=ElectricalRouteZoneSearch.candidate(widget.floor,widget.cable,
        allowed:bounds,excluded:excluded,clearanceMm:gap,planeZMm:widget.z,
        planeMethod:widget.method,routeId:widget.initial.id);
      setState((){result=next;error=null;});
    }on FormatException catch(e){setState((){result=null;error=e.message;});}
  }
  @override
  Widget build(BuildContext context){
    final route=result??widget.initial;
    final target=ElectricalRouteService.endpoint(widget.floor.electricalPoints.firstWhere((p)=>p.id==widget.cable.toPointId));
    return Scaffold(appBar:AppBar(title:const Text('Обход зон трассы')),
      body:SafeArea(child:Column(children:[
        Padding(padding:const EdgeInsets.symmetric(horizontal:12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text(markingAllowed?'Отметь два угла разрешённой области':'Отметь два угла запретной зоны · ${excluded.length}/20'),
          const Text('Только горизонтальный слой. Стены и проходки автоматически не проверяются.',style:TextStyle(fontSize:11)),
          Wrap(spacing:6,children:[
            ChoiceChip(key:const ValueKey('route-zone-allowed'),label:const Text('Область'),selected:markingAllowed,
              onSelected:(_)=>setState((){markingAllowed=true;pending=null;})),
            ChoiceChip(key:const ValueKey('route-zone-excluded'),label:const Text('Препятствие'),selected:!markingAllowed,
              onSelected:allowed==null?null:(_)=>setState((){markingAllowed=false;pending=null;})),
            IconButton(tooltip:'Убрать последнюю зону',onPressed:excluded.isEmpty?null:()=>setState((){excluded.removeLast();result=null;pending=null;}),icon:const Icon(Icons.undo)),
          ]),
        ])),
        Expanded(child:Padding(padding:const EdgeInsets.symmetric(horizontal:12),child:LayoutBuilder(builder:(context,c)=>
          ElectricalRoutePlanPreview(height:c.maxHeight,floor:widget.floor,vertices:route.vertices,target:target,
            methods:route.methods,onWaypoint:mark,allowedZone:allowed,excludedZones:List.of(excluded),pendingCorner:pending)))),
        Padding(padding:const EdgeInsets.fromLTRB(12,6,12,10),child:Column(mainAxisSize:MainAxisSize.min,children:[
          Row(children:[
            Expanded(child:TextField(key:const ValueKey('route-zone-gap'),controller:clearance,
              keyboardType:const TextInputType.numberWithOptions(decimal:true),
              decoration:const InputDecoration(labelText:'Отступ от зон',suffixText:'мм',isDense:true),
              onChanged:(_)=>setState(()=>result=null))),
            const SizedBox(width:8),
            FilledButton(key:const ValueKey('route-zone-search'),onPressed:allowed==null||pending!=null?null:compute,child:const Text('Найти путь')),
          ]),
          if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
          if(result!=null)Text('Длина: ${(ElectricalRouteService.measure(widget.floor,result!).geometricMm/1000).toStringAsFixed(2)} м · черновик'),
          const SizedBox(height:6),
          SizedBox(width:double.infinity,child:FilledButton(key:const ValueKey('route-zone-use'),
            onPressed:result==null||pending!=null?null:()=>Navigator.pop(context,result),
            child:const Text('Использовать черновик'))),
        ])),
      ])));
  }
}
