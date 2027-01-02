import '../widgets/workspace_back.dart';
import '../services/furniture_slide.dart';
import '../services/placement.dart';
import '../widgets/element_attachments.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:share_plus/share_plus.dart';
import '../services/plan_dxf.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../renderer3d/native_project_scene.dart';
import '../renderer3d/zamer_scene_geometry.dart';
import 'native_project_screen.dart';

import '../design_system/zamer_measure_chrome.dart';
import '../design_system/zamer_tokens.dart';
import '../models/models.dart';
import '../models/work_board.dart';
import '../services/work_surface_service.dart';
import '../widgets/room_survey.dart';
import '../services/field_measure.dart';
import '../widgets/meter_input.dart';
import '../widgets/plan_annotations.dart';
import '../services/geometry_service.dart';
import '../services/precision_plan.dart';
import '../services/inside_chain.dart';
import '../services/wall_limits.dart';
import '../services/putty_takeoff.dart';
import '../services/spoken_dimension.dart';
import '../services/doorway_floor_service.dart';
import '../widgets/putty_sheet.dart';
import '../services/architectural_edit.dart';
import '../services/plan_batch.dart';
import '../services/wall_drawing_service.dart';
import '../services/measure_resize.dart';
import '../services/room_interior_dimensions_service.dart';
import '../services/material_catalog.dart';
import '../services/object_catalog.dart';
import '../services/plan_direct_interaction.dart';
import '../services/layout_service.dart';
import '../services/orthogonal_wall_edit_service.dart';
import '../services/node_move_constraint_service.dart';
import '../services/opening_alignment_service.dart';
import '../services/plan_visibility_service.dart';
import 'measure_plan_tool.dart';
import '../services/space_check_service.dart';
import '../services/plan_viewport_link.dart';
import '../services/wall_topology_diagnostics.dart';
import '../services/wall_topology_repair_service.dart';
import '../services/wall_drag_touch_policy.dart';
import '../widgets/cad_dimension_layout.dart';
import '../widgets/cad_focus.dart';
import '../widgets/ivory_projections.dart';
import '../services/plan_object_paint_order.dart';
import '../widgets/cad_plan_painter.dart';
import '../renderer3d/zamer_gpu_viewport.dart';
import '../renderer3d/scene_fingerprint.dart';
import '../widgets/wall_draft_guide_painter.dart';
import '../widgets/wall_topology_gap_painter.dart';

/// UI KIT 02 production editor rebuilt around the approved portrait concept.
/// +80 adds direct room selection and one-tap material application.
class PlanEditorMasterV4Screen extends StatefulWidget {
  const PlanEditorMasterV4Screen({
    super.key,
    required this.floor,
    this.projectFloors,
    this.projectWorkBoard,
    required this.onChanged,
    this.planTool = MeasurePlanTool.overview,
    this.preferredOpeningType,
    this.onSelectionChanged,
    this.propertyRequests,
    this.onEditObject,
    this.nativeKitV2 = false,
    this.sharedViewport,
    this.livePlan,
    this.onLivePlanChanged,
    this.viewportActive = true,
    required this.onOpenObjects,
    required this.onOpenReview,
    required this.onOpenGeometry,
    required this.onOpen3D,
    required this.onOpenFloors,
    required this.onOpenSettings,
    required this.onOpenMaterials,
    required this.onUndo,
    required this.onRedo,
    required this.canUndo,
    required this.canRedo,
  });

  final FloorPlan floor;
  final List<FloorPlan>? projectFloors;
  final WorkBoard? projectWorkBoard;
  final Future<void> Function() onChanged;
  final MeasurePlanTool planTool;
  final OpeningType? preferredOpeningType;
  final ValueChanged<String?>? onSelectionChanged;
  final ValueNotifier<int>? propertyRequests;
  final ValueChanged<String>? onEditObject;
  final bool nativeKitV2;
  final ValueNotifier<PlanViewportSnapshot?>? sharedViewport;
  final bool viewportActive;
  final bool? livePlan;
  final ValueChanged<bool>? onLivePlanChanged;
  final VoidCallback onOpenObjects;
  final VoidCallback onOpenReview;
  final VoidCallback onOpenGeometry;
  final VoidCallback onOpen3D;
  final VoidCallback onOpenFloors;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenMaterials;
  final VoidCallback? onUndo;
  final VoidCallback? onRedo;
  final bool canUndo;
  final bool canRedo;

  @override
  State<PlanEditorMasterV4Screen> createState() => _PlanEditorMasterV4ScreenState();
}

class _PlanEditorMasterV4ScreenState extends State<PlanEditorMasterV4Screen> with SingleTickerProviderStateMixin {
  late final AnimationController _flight=AnimationController(vsync:this)
    ..addListener(_flightTick);
  PlanViewportSnapshot? _fromCamera,_toCamera;
  void _flightTick(){
    if(!mounted||!widget.viewportActive||_fromCamera==null||_toCamera==null)return;
    final camera=_fromCamera!.towards(_toCamera!,Curves.easeInOutCubic.transform(_flight.value));
    final matrix=camera.toCanvasTransform(viewport:_viewport,origin:_origin,mmToPx:_mmToPx);
    if(matrix!=null)_transform.value=matrix;
  }

  void _goTo(Matrix4 matrix,int milliseconds){
    final from=PlanViewportSnapshot.capture(viewport:_viewport,origin:_origin,mmToPx:_mmToPx,transform:_transform.value);
    final to=PlanViewportSnapshot.capture(viewport:_viewport,origin:_origin,mmToPx:_mmToPx,transform:matrix);
    _flight.stop();
    if(from==null||to==null||milliseconds==0||MediaQuery.disableAnimationsOf(context)){
      _transform.value=matrix;
      return;
    }
    _fromCamera=from;_toCamera=to;
    _flight.duration=Duration(milliseconds:milliseconds);
    _flight.forward(from:0);
  }
  // Extended virtual CAD plane: no more short viewport edges cutting off
  // a 30–100 m run. Grid rendering is clipped to the visible camera region.
  static const _canvasSize = Size(32000, 32000);
  Offset _origin = const Offset(16000, 16000);
  static const _mmToPx = PlanViewportSnapshot.canvasMmToPx;

  final TransformationController _transform = TransformationController();
  final ValueNotifier<double> _paintZoom = ValueNotifier<double>(1.0);
  final Set<ProjectLayer> _visibleLayers = ProjectLayer.values.toSet();
  final Set<PlanDisplayLayer> _visibleCategories = PlanDisplayLayer.values.toSet()
    ..remove(PlanDisplayLayer.axisDimensions)
    ..remove(PlanDisplayLayer.dimensions);
  final Set<PlanCollisionKind> _collisionKinds = PlanCollisionKind.values.toSet();

  ZMeasureTool _tool = ZMeasureTool.walls;
  String? _selectedWallId;
  String? _selectedNodeId;
  String? _dragNodeId;
  FloorPlan? _nodeDragStartFloor;
  Set<String> _nodeDragAffected = <String>{};
  String? _nodeDragInvalid;
  NodeSnapResult? _dragSnap;
  math.Point<double> _fingerNodeOffsetMm = const math.Point(0, 0);
  bool _nodeDragChanged = false;
  int _angleSnapDegrees = 90;
  double _lastWallAngleDegrees = 0;
  String? _lastWallSnapLabel;
  WallDrawingTarget? _liveWallSnap;
  bool _showLiveWallFaces = true;
  bool _captureWallFace = true;
  // Drawing and viewport navigation are mutually exclusive. This prevents
  // accidental camera shifts while placing a wall on a phone.
  bool _moveCameraInsteadOfDrawing = false;
  Timer? _edgePanTimer;
  final Set<int> _activeCanvasPointers = <int>{};
  bool _pinchInProgress = false;
  int? _wallPointerId;
  Offset? _wallPointerStartGlobal;
  Offset? _wallPointerViewport;
  bool _wallPointerDragging = false;
  String? _dragOpeningWallId;
  String? _dragOpeningId;
  String? _selectedOpeningWallId;
  String? _selectedOpeningId;
  double _openingGrabOffsetMm = 0;
  bool _openingDragDirty = false;
  String? _openingSnapHint;
  String? _dragWallId;
  FloorPlan? _dragWallStartFloor;
  Offset? _dragWallStartFocalPx;
  bool _dragWallActivated = false;
  List<WallTopologyGap> _topologyGaps = const [];
  double _dragWallOffsetMm = 0;
  bool _dragWallModified = false;
  String? _dragWallRejected;
  Matrix4? _dragWallBaseTransform;
  math.Point<double>? _dragWallStartMm;
  ProjectLayer _drawingLayer = ProjectLayer.existing;
  String? _selectedRoomFaceKey;
  Offset? _selectionTap;
  String? _wallStartNodeId;
  String? _wallChainFirstNodeId;
  int _wallChainSegments = 0;
  bool _insideChain = true;

  // A saved open run may be resumed from either end. Older drawings are
  // always axis based, even when their last node looks like a free corner.
  void _startRun(PlanNode node) {
    _wallStartNodeId = _wallChainFirstNodeId = node.id;
    _wallChainSegments = 0;
    _lastWallAngleDegrees = 0;
    _insideChain = floor.nodeDegree(node.id) == 0;
    if (floor.nodeDegree(node.id) != 1) return;
    var current = node.id;
    final seen = <String>{};
    while (true) {
      final next = floor.walls.where((w) => !seen.contains(w.id) &&
        (w.startNodeId == current || w.endNodeId == current)).toList();
      if (next.isEmpty) break;
      if (next.length != 1 || !next.single.insideDraft) return;
      final w = next.single;
      seen.add(w.id);
      current = w.startNodeId == current ? w.endNodeId : w.startNodeId;
    }
    _insideChain = true;
    _wallChainFirstNodeId = current;
    _wallChainSegments = seen.length;
  }

  void _putty() {
    final floors = widget.projectFloors;
    final all = floors == null || floors.isEmpty ? [floor] : floors;
    final board = widget.projectWorkBoard ?? WorkBoard();
    final rooms = PuttyRoom.collect(all, board: board);
    final thresholds = all.fold<double>(0, (v,f) =>
        v + DoorwayFloorService.internalThresholdsM2(f, GeometryService.roomFaces(f)));
    final selected = rooms.where((r) =>
      r.floorId == floor.id && r.faceKey == _selectedRoomFaceKey).firstOrNull;
    showModalBottomSheet<void>(context: context, showDragHandle: true,
      isScrollControlled: true, useSafeArea: true,
      builder: (_) => SafeArea(child: PuttySheet(rooms, initialRoom: selected, floorId: floor.id, thresholds: thresholds,
        lockedFaces: WallPrepBatch.lockedFaces(floor, board),
        onBatch: (keys, recipe) => WallPrepBatch.apply(floor, board, keys, recipe, _changed),
        onApply: (room, settings, area) async {
          GeometryService.syncRoomMetadata(floor);
          final meta = floor.roomMetaByKey(room.faceKey);
          if (meta == null) throw StateError('Помещение изменилось');
          meta.materials = settings;
          meta.retainedTileM2 = area;
          final face = GeometryService.roomFaces(floor).firstWhere((f) => f.key == room.faceKey);
          WorkSurfaceService.refreshUnstartedFinishes(board, floor, face);
          await _changed();
        },
        onSaveTile: (room, area) async {
          GeometryService.syncRoomMetadata(floor);
          final meta = floor.roomMetaByKey(room.faceKey);
          if (meta == null || meta.retainedTileM2 == area) return;
          meta.retainedTileM2 = area;
          final face = GeometryService.roomFaces(floor)
              .firstWhere((f) => f.key == room.faceKey);
          WorkSurfaceService.refreshUnstartedFinishes(board, floor, face);
          await _changed();
        })));
  }
  String? _dimensionStartNodeId;
  math.Point<double>? _dimensionStartInterior;
  String? _dimensionStartInteriorNodeId;
  bool _measureRoomInterior = true;
  String? _dragObjectId;
  String? _selectedObjectId;
  Offset? _lastObjectDragGlobal;
  bool _dragObjectBlocked = false;
  bool _dragObjectDirty = false;
  Offset? _dragStartMm;
  Offset _dragRemainderMm = Offset.zero;
  final _planTouches = <int>{};
  bool _layoutDragDirty = false;
  bool _materialsExpanded = false;
  String _materialCategory = 'Пол';
  bool _materialPickMode = true;
  bool _grid = true;
  // Keep the user's choice while a drawing tool or layer filter requires CAD.
  double _cadStep=10;
  double _referenceOpacity=0;
  bool _smartDirections=true;
  bool _cadAxes=false;
  Future<void> _precise(PlanEdit edit) async {
    final wall=edit==PlanEdit.room?null:_selectedWall;
    final start=floor.nodeById(_wallStartNodeId??'');
    final camera=PlanViewportSnapshot.capture(viewport:_viewport, origin:_origin,mmToPx:_mmToPx,transform:_transform.value);
    final names=edit==PlanEdit.room?['Начало оси X','Начало оси Y','Ширина','Глубина','Толщина','Угол, °']:
      [switch(edit){PlanEdit.centre=>'Новая длина по оси',PlanEdit.divide=>'От начала стены',_=>'Смещение оси ±'}];
    final length=wall==null?0.0:floor.wallLengthMm(wall);
    final values=edit==PlanEdit.room?[
      (start?.xMm??(camera?.centerXMm??2000)-2000).round().toString(),
      (start?.yMm??(camera?.centerYMm??1500)-1500).round().toString(),
      '4000','3000','100','0']:[(edit==PlanEdit.divide?length/2:edit==PlanEdit.centre?length:1000).round().toString()];
    int ref=1;
    final title=switch(edit){PlanEdit.room=>'Прямоугольная комната',PlanEdit.divide=>'Разделить стену',
      PlanEdit.parallel=>'Параллельная стена',PlanEdit.centre=>'Длина от центра'};
    final result=await showModalBottomSheet<FloorPlan>(context:context,isScrollControlled:true,useSafeArea:true,
      showDragHandle:true,builder:(ctx)=>StatefulBuilder(builder:(ctx,refresh){
        FloorPlan? preview;
        String? error;
        final nums=values.map((v)=>double.tryParse(v.replaceAll(',','.'))??double.nan).toList();
        try{
          preview=PrecisionPlan.preview(floor,edit,nums,wallId:wall?.id,reference:ref,layer:_drawingLayer);
        }on StateError catch(e){error=e.message;}
        final data=preview;
        final affected=<int>[];
        if(edit==PlanEdit.centre&&data!=null){
          bool moved(String id){
            final before=floor.nodeById(id),after=data.nodeById(id);
            if(before==null||after==null)return false;
            return (before.xMm-after.xMm).abs()>.001||
                (before.yMm-after.yMm).abs()>.001;
          }
          for(final (index,w) in floor.walls.indexed){
            if(moved(w.startNodeId)||moved(w.endNodeId))affected.add(index+1);
          }
        }
        return SingleChildScrollView(padding:EdgeInsets.fromLTRB(16,0,16,14+MediaQuery.viewInsetsOf(ctx).bottom),
          child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Text(title,style:Theme.of(ctx).textTheme.titleLarge),
            if(edit==PlanEdit.room)Wrap(spacing:6,children:[for(final v in [1,0,-1])
              ChoiceChip(label:Text(v==1?'Внутри':v==0?'По осям':'Снаружи'),selected:ref==v,
                showCheckmark:false,onSelected:(_)=>refresh(()=>ref=v))]),
            if(data!=null && MediaQuery.viewInsetsOf(ctx).bottom==0)
              SizedBox(height:144,child:CustomPaint(painter:_PlanEditPreview(data,floor))),
            if(edit==PlanEdit.parallel)const Text('Без проёмов. Измените знак для другой стороны.'),
            if(edit==PlanEdit.room && data!=null)Text('Внутри ${(nums[2]+(ref-1)*nums[4]).toStringAsFixed(1)} × ${(nums[3]+(ref-1)*nums[4]).toStringAsFixed(1)} мм'),
            if(wall!=null)Text('Исходная длина ${length.toStringAsFixed(1)} мм'),
            if(edit==PlanEdit.centre&&data!=null)
              Text('Центр закреплён. Каждый конец: ${((nums[0]-length).abs()/2).toStringAsFixed(1)} мм. '
                'Затронутые стены: ${affected.isEmpty?'нет':affected.join(", ")}',
                key:const ValueKey('centre-resize-preview')),
            for(var i=0;i<names.length;i+=2)
              Padding(padding:const EdgeInsets.only(top:10),child:Row(children:[
                for(final j in [i,if(i+1<names.length)i+1])
                  Expanded(child:Padding(padding:const EdgeInsets.symmetric(horizontal:3),
                    child:TextFormField(initialValue:values[j],keyboardType:const TextInputType.numberWithOptions(decimal:true,signed:true),
                      decoration:InputDecoration(labelText:names[j],suffixText:j==5?'°':'мм',isDense:true),
                      onChanged:(v)=>refresh(()=>values[j]=v)))),
              ])),
            if(error!=null)Text(error,style:const TextStyle(color:Colors.orange)),
            const SizedBox(height:12),
            FilledButton(onPressed:data==null?null:()=>Navigator.pop(ctx,data),child:const Text('Применить построение')),
          ]));
      }));
    if(result==null||!mounted)return;
    setState((){
      floor.restoreFrom(result);
      _wallStartNodeId=null;_wallChainFirstNodeId=null;_wallChainSegments=0;_liveWallSnap=null;
      _selectedWallId=edit==PlanEdit.centre?wall?.id:null;
    });
    await _changed();
    if(mounted && edit==PlanEdit.room)_fit(animate:true);
  }

  Future<void> _dxf(bool export)async{
    try{
      if(export){
        final bytes=Uint8List.fromList(utf8.encode(PlanDxf.write(floor)));
        await Share.shareXFiles([XFile.fromData(bytes,mimeType:'application/dxf',name:'Zamer.dxf')],fileNameOverrides:['Zamer.dxf']);
        return;
      }
      final file=await FilePicker.pickFiles(type:FileType.custom,allowedExtensions:['dxf'],withData:true);
      if(file==null||!mounted)return;
      final bytes=file.files.single.bytes;
      if(bytes==null||bytes.length>8000000)throw const FormatException('Нужен текстовый DXF до 8 МБ');
      final items=PlanDxf.read(utf8.decode(bytes,allowMalformed:true));
      final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Импорт DXF'),content:Text('Добавить ${items.length} элементов как графику CAD? Блоки и 3D пропускаются. Полилинии переносятся прямыми отрезками.'),
        actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Добавить'))]));
      if(ok==true&&mounted){setState(()=>floor.drafts.addAll(items));await _changed();if(mounted)_fit(animate:true);}
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e is FormatException?e.message:'Не удалось обработать DXF')));}
  }

  Future<void> _batch()async{
    final entries=<String,String>{
      for(final w in floor.walls)'w/${w.id}':'Стена ${floor.walls.indexOf(w)+1} · ${floor.wallLengthMm(w).round()} мм',
      for(final w in floor.walls)for(final o in w.openings)'o/${o.id}':'${o.type==OpeningType.window?"Окно":"Дверь"} · стена ${floor.walls.indexOf(w)+1} · ${o.widthMm.round()} мм',
      for(final o in floor.planObjects)'p/${o.id}':'${o.label.isEmpty?o.type.label:o.label} · ${o.xMm.round()}, ${o.yMm.round()}',
    };
    final picked=<String>{};
    final values=['0','0','0'];
    var copy=false,query='';
    String? error;
    final result=await showModalBottomSheet<FloorPlan>(context:context,isScrollControlled:true,useSafeArea:true,showDragHandle:true,
      builder:(ctx)=>StatefulBuilder(builder:(ctx,refresh)=>Padding(padding:EdgeInsets.only(bottom:MediaQuery.viewInsetsOf(ctx).bottom),
        child:SizedBox(height:MediaQuery.sizeOf(ctx).height*.78,child:Column(children:[
          TextField(decoration:InputDecoration(prefixIcon:const Icon(Icons.search),hintText:'Стены, предметы, проёмы · ${picked.length}'),onChanged:(v)=>refresh(()=>query=v.toLowerCase())),
          Expanded(child:ListView(children:[for(final e in entries.entries.where((e)=>e.value.toLowerCase().contains(query)))
            CheckboxListTile(dense:true,title:Text(e.value),value:picked.contains(e.key),onChanged:(b)=>refresh((){if(b==true){picked.add(e.key);}else{picked.remove(e.key);}error=null;}))])),
          if(MediaQuery.viewInsetsOf(ctx).bottom==0)SwitchListTile(title:const Text('Копировать предметы'),value:copy,onChanged:(v)=>refresh(()=>copy=v)),
          Row(children:[for(int i=0;i<3;i++)Expanded(child:TextFormField(initialValue:values[i],keyboardType:const TextInputType.numberWithOptions(decimal:true,signed:true),
            decoration:InputDecoration(labelText:const ['X, мм','Y, мм','Проёмы ±'][i]),onChanged:(v)=>values[i]=v))]),
          if(error!=null)Text(error!,style:const TextStyle(color:Colors.orange)),
          FilledButton(onPressed:picked.isEmpty?null:(){
            try{
              final v=values.map((a)=>double.tryParse(a.replaceAll(',','.'))??double.nan).toList();
              Navigator.pop(ctx,PlanBatch.preview(floor,picked,v[0],v[1],v[2],copy));
            }on StateError catch(e){refresh(()=>error=e.message);}
          },child:Text('Применить · ${picked.length}')),
        ])))));
    if(!mounted||result==null)return;
    setState(()=>floor.restoreFrom(result));await _changed();
  }

  Future<void> _architecture({PlanWall? wall})async{
    final camera=PlanViewportSnapshot.capture(viewport:_viewport, origin:_origin,mmToPx:_mmToPx,transform:_transform.value);
    final labels=wall==null?['Центр X','Центр Y','Ширина / Ø','Глубина','Высота','Угол, °']:['От начала','Ширина','Вынос ±','Скос с края','Толщина'];
    int kind=0;
    final values=wall==null?[(camera?.centerXMm??0).round().toString(),(camera?.centerYMm??0).round().toString(),'400','400',floor.defaultHeightMm.round().toString(),'0']:
      [(floor.wallLengthMm(wall)*.25).round().toString(),(floor.wallLengthMm(wall)*.5).round().toString(),'300','0',wall.thicknessMm.round().toString()];
    final f=await showModalBottomSheet<FloorPlan>(context:context,isScrollControlled:true,useSafeArea:true,showDragHandle:true,
      builder:(ctx)=>StatefulBuilder(builder:(ctx,refresh){
        FloorPlan? preview;
        String? error;
        try{
          final v=values.map((a)=>double.tryParse(a.replaceAll(',','.'))??double.nan).toList();
          preview=wall==null?ArchitecturalEdit.insert(floor,kind,v):ArchitecturalEdit.profile(floor,wall.id,v);
        }on StateError catch(e){error=e.message;}
        final data=preview;
        return SingleChildScrollView(padding:EdgeInsets.fromLTRB(16,0,16,16+MediaQuery.viewInsetsOf(ctx).bottom),child:Column(mainAxisSize:MainAxisSize.min,children:[
          if(wall==null)Wrap(spacing:5,children:[for(int i=0;i<ArchitecturalEdit.items.length;i++)ChoiceChip(label:Text(ArchitecturalEdit.items[i]),selected:kind==i,
            onSelected:(_)=>refresh((){kind=i;values[4]=i==6||i==7?'100':i==5?'300':floor.defaultHeightMm.round().toString();}))])
          else const Text('Вынос ± для ниши или выступа. Скос для эркера. Нулевой вынос меняет толщину участка.'),
          if(data!=null)SizedBox(height:124,width:double.infinity,child:CustomPaint(painter:_PlanEditPreview(data,floor))),
          for(int i=0;i<labels.length;i+=2)Padding(padding:const EdgeInsets.only(top:10),child:Row(children:[
            for(int j=i;j<math.min(i+2,labels.length);j++)Expanded(child:TextFormField(key:ValueKey('$kind/$j'),
              enabled:wall!=null||kind!=1||j!=3,initialValue:values[j],keyboardType:const TextInputType.numberWithOptions(decimal:true,signed:true),
              decoration:InputDecoration(labelText:labels[j],isDense:true),onChanged:(v)=>refresh(()=>values[j]=v))),
          ])),
          if(error!=null)Text(error,style:const TextStyle(color:Colors.orange)),
          FilledButton(onPressed:data==null?null:()=>Navigator.pop(ctx,data),child:const Text('Применить к плану')),
        ]));
      }));
    if(f==null||!mounted)return;
    setState(()=>floor.restoreFrom(f));await _changed();
  }

  final _draft=DraftOps();
  String _dx='100',_dy='0',_copies='3';
  bool get _canDraft=>widget.planTool==MeasurePlanTool.select||widget.planTool==MeasurePlanTool.overview;
  bool get _drafting=>_canDraft&&!_liveProjection&&_draft.tool.isNotEmpty;

  Widget _draftMenu(BuildContext ctx,StateSetter refresh){
    final d=_draft;
    d.selected.removeWhere((e)=>!floor.drafts.contains(e));
    void change(VoidCallback f){setState(f);refresh((){});}
    Widget field(String name,String value,ValueChanged<String> set)=>Expanded(child:TextFormField(initialValue:value,
      keyboardType:const TextInputType.numberWithOptions(decimal:true,signed:true),
      decoration:InputDecoration(labelText:name),onChanged:set));
    return ExpansionTile(leading:const Icon(Icons.draw_outlined),title:const Text('Черчение'),
      subtitle:d.selected.isEmpty?null:Text('Выбрано · ${d.selected.length}'),
      initiallyExpanded:d.tool.isNotEmpty,childrenPadding:const EdgeInsets.symmetric(horizontal:14),children:[
        if(!d.locked&&d.visible)...[
          Wrap(spacing:6,children:[for(final name in DraftOps.tools)ActionChip(label:Text(name),onPressed:()async{
            String note='';
            if(name=='Выноска'||name=='Текст'){
              final input=await showDialog<String>(context:ctx,builder:(c)=>AlertDialog(title:Text(name),
                content:TextField(maxLength:80,autofocus:true,onChanged:(v)=>note=v),
                actions:[FilledButton(onPressed:()=>Navigator.pop(c,note.trim()),child:const Text('Готово'))]));
              if(input==null||input.isEmpty||!ctx.mounted)return;
              note=input;
            }
            setState((){d.hidden.remove(d.layer);d.tool=name;d.pending.clear();d.note=note;if(name!='Выбор')d.selected.clear();});
            Navigator.pop(ctx);
          })]),
          Wrap(spacing:6,children:[
            for(final layer in {'0',d.layer,...floor.drafts.map((v)=>v.layer)})InputChip(label:Text(layer),
              selected:layer==d.layer,onPressed:()=>change((){d.layer=layer;d.hidden.remove(layer);}),
              deleteIcon:Icon(d.hidden.contains(layer)?Icons.visibility_off:Icons.visibility),
              onDeleted:()=>change((){if(!d.hidden.remove(layer))d.hidden.add(layer);d.finish();})),
            ActionChip(label:const Text('+ Слой'),onPressed:()async{
              String name='';
              final result=await showDialog<String>(context:ctx,builder:(c)=>AlertDialog(title:const Text('Имя слоя'),
                content:TextField(maxLength:30,autofocus:true,onChanged:(v)=>name=v),
                actions:[FilledButton(onPressed:()=>Navigator.pop(c,name.trim()),child:const Text('Создать'))]));
              if(ctx.mounted&&result!=null&&result.isNotEmpty)change((){d.layer=result;d.hidden.remove(result);});
            }),
          ]),
          Wrap(spacing:6,children:[for(int i=0;i<3;i++)ChoiceChip(label:Text(const ['Сплошная','Штрих','Точки'][i]),selected:d.pattern==i,onSelected:(_)=>change(()=>d.pattern=i))]),
          if(floor.drafts.any((v)=>v.layer==d.layer&&v.frozen))TextButton(onPressed:()async{
            change((){for(final v in floor.drafts.where((v)=>v.layer==d.layer))v.frozen=false;});await _changed();
          },child:const Text('Разблокировать элементы слоя')),
          if(d.selected.isNotEmpty)...[
            if(d.selected.every((e)=>DraftOps.offsettable.contains(e.tool)))TextButton.icon(
              onPressed:()async{
                try{
                  d.offset(floor.drafts,double.tryParse(_dx.replaceAll(',','.'))??0);
                  setState(d.finish);Navigator.pop(ctx);await _changed();
                }on StateError catch(e){
                  if(ctx.mounted)await showDialog<void>(context:ctx,builder:(c)=>AlertDialog(content:Text(e.message),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Понятно'))]));
                }
              },icon:const Icon(Icons.layers_outlined),label:const Text('Сместить контур на X мм')),

            if(d.selected.length==2)...[
              const Text('Первый отрезок режется по второму. X — радиус или отступ фаски.'),
              Wrap(spacing:6,children:[for(final name in ['Обрезать','Удлинить','Фаска','Скруглить'])ActionChip(label:Text(name),onPressed:()async{
                try{
                  d.join(floor.drafts,name,double.tryParse(_dx.replaceAll(',','.'))??0);
                  setState(d.finish);Navigator.pop(ctx);await _changed();
                }on StateError catch(e){
                  if(ctx.mounted)await showDialog<void>(context:ctx,builder:(c)=>AlertDialog(content:Text(e.message),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Понятно'))]));
                }
              })]),
            ],
            Row(children:[field('X, мм',_dx,(v)=>_dx=v),field('Y, мм',_dy,(v)=>_dy=v),field('Копий',_copies,(v)=>_copies=v)]),
            Wrap(spacing:5,children:[for(final a in ['Сдвиг','Копия','Массив','90°','Зеркало','Стиль','Группа','Разгруппировать','Блокировать','Удалить'])
              ActionChip(label:Text(a),onPressed:()async{
                final x=double.tryParse(_dx.replaceAll(',','.')),y=double.tryParse(_dy.replaceAll(',','.')),n=int.tryParse(_copies);
                if(['Сдвиг','Копия','Массив'].contains(a)&&
                  (x==null||y==null||!x.isFinite||!y.isFinite||x.abs()>100000||y.abs()>100000||
                  a=='Массив'&&(n==null||n<1||n>50))){
                  await showDialog<void>(context:ctx,builder:(_)=>const AlertDialog(content:Text('Укажите сдвиг до 100 000 мм и от 1 до 50 копий')));return;
                }
                setState(()=>d.transform(floor.drafts,a,x??0,y??0,n??1));
                Navigator.pop(ctx);await _changed();
              })]),
          ],
          Wrap(children:[for(final c in [0xffedc697,0xff85c9dc,0xffef927c,0xffffffff])
            IconButton(onPressed:()=>change(()=>d.color=c),icon:Icon((d.color&0xffffff)==(c&0xffffff)?Icons.check_circle:Icons.circle,color:Color(c))),
            for(final w in [1.0,1.6,3.0])ChoiceChip(label:Text('$w'),selected:d.weight==w,onSelected:(_)=>change(()=>d.weight=w))]),
          Row(children:[const Text('Непрозрачность'),Expanded(child:Slider(min:32,max:255,value:(d.color>>24).toDouble(),
            onChanged:(v)=>change(()=>d.color=(v.round()<<24)|(d.color&0xffffff))))]),
        ],
        SwitchListTile(title:const Text('Показать графику'),value:d.visible,onChanged:(v)=>change((){d.visible=v;d.finish();})),
        SwitchListTile(title:const Text('Заблокировать'),value:d.locked,onChanged:(v)=>change((){d.locked=v;d.finish();})),
      ]);
  }

  String? _foldKey;
  String? get _pickedKey=>_selectedOpeningId??_selectedWallId??_selectedObjectId??_selectedRoomFaceKey;
  String _foldTitle='';
  Widget _foldButton(BuildContext sheet,String text)=>IconButton(
    tooltip:'Свернуть свойства',icon:const Icon(Icons.horizontal_rule_rounded),
    onPressed:(){setState((){_foldKey=_pickedKey;_foldTitle=text;});Navigator.pop(sheet);});
  bool _cadFurniture=true, _cadLabels=true, _cadDimensions=false;

  CadFocus get _focus => CadFocus(
    dimOthers: !_liveProjection&&widget.planTool!=MeasurePlanTool.dimensions,
    room: _selectedRoomFaceKey,
    object: _selectedObjectId,
    wall: _selectedOpeningId == null ? _selectedWallId : _selectedOpeningWallId,
    opening: _selectedOpeningId,
    all: widget.planTool == MeasurePlanTool.dimensions ||
        (!_liveProjection && _cadDimensions) ||
        (_liveProjection && _visibleCategories.contains(PlanDisplayLayer.dimensions)),
  );

  PlanObject? _pickModel(Offset point) {
    final world = _toMm(point);
    for (final o in PlanObjectPaintOrder.ordered(floor.planObjects).reversed) {
      if (!_visibleLayers.contains(o.layer) || o.widthMm <= 0 || o.depthMm <= 0 ||
          (o.elevationMm > 2300 && !o.catalogId.startsWith('architecture.'))) continue;
      final category = switch (o.type) {
        PlanObjectType.furniture => PlanDisplayLayer.furniture,
        PlanObjectType.sanitary || PlanObjectType.waterPoint ||
        PlanObjectType.drainPoint => PlanDisplayLayer.sanitary,
        PlanObjectType.radiator => PlanDisplayLayer.engineering,
        PlanObjectType.lighting => PlanDisplayLayer.electrical,
        _ => PlanDisplayLayer.structures,
      };
      if (!_visibleCategories.contains(category) ||
          (!_liveProjection && category == PlanDisplayLayer.furniture && !_cadFurniture)) continue;
      final dx = world.x - o.xMm, dy = world.y - o.yMm;
      final angle = o.rotationDeg * math.pi / 180;
      final u = .5 + (dx*math.cos(angle) + dy*math.sin(angle)) / o.widthMm;
      final v = .5 + (dy*math.cos(angle) - dx*math.sin(angle)) / o.depthMm;
      if (u < 0 || v < 0 || u > 1 || v > 1) continue;
      if (!_liveProjection && !IvoryProjections.instance.contains(o.catalogId, u, v)) continue;
      return o;
    }
    return null;
  }

  Future<void> _cadLayers() async {
    await showModalBottomSheet<void>(context:context,showDragHandle:true,isScrollControlled:true,useSafeArea:true,
      backgroundColor:ZamerColors.surface,builder:(ctx)=>SafeArea(child:StatefulBuilder(
        builder:(ctx,refresh){
          Widget command(IconData icon,String name,String description,VoidCallback run)=>Expanded(
            child:Padding(padding:const EdgeInsets.all(4),child:Semantics(label:description,button:true,
              onTap:(){Navigator.pop(ctx);run();},excludeSemantics:true,
              child:Material(color:ZamerColors.surfaceHigh,borderRadius:BorderRadius.circular(16),child:InkWell(
                borderRadius:BorderRadius.circular(16),onTap:(){Navigator.pop(ctx);run();},
                child:Padding(padding:const EdgeInsets.symmetric(vertical:13,horizontal:4),child:Column(children:[
                  Icon(icon,color:ZamerColors.accent),const SizedBox(height:5),
                  Text(name,style:const TextStyle(fontSize:13,fontWeight:FontWeight.w600)),
                ])))))));
          Widget option(String name, bool enabled, ValueChanged<bool> change)=>
            SwitchListTile.adaptive(title:Text(name),value:enabled,onChanged:(value){
              setState(()=>change(value)); refresh((){});
            });
          return SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
            Padding(padding:const EdgeInsets.symmetric(horizontal:12),child:Column(children:[
              Row(children:[
                command(Icons.calculate_outlined,'Объёмы','Объёмы · шпаклёвка',_putty),
                command(Icons.crop_square,'Комната','Прямоугольная комната',()=>_precise(PlanEdit.room)),
                command(Icons.straighten,'Обмер','Контрольный обмер',_survey),
              ]),
              Row(children:[
                command(Icons.view_in_ar,'Конструкции','Конструкции',()=>_architecture()),
                command(Icons.select_all,'Группы','Групповая правка',_batch),
              ]),
            ])),
            if(_canDraft)_draftMenu(ctx,refresh),
            ExpansionTile(leading:const Icon(Icons.layers_outlined),title:const Text('Слои и привязки'),children:[
            Wrap(spacing:6,children:[for(final mode in ['Обмер','Мебель','Все слои'])ActionChip(label:Text(mode),onPressed:(){
              setState((){_cadFurniture=mode!='Обмер';_cadDimensions=mode!='Мебель';_cadLabels=mode!='Мебель';_cadAxes=mode=='Все слои';});
              refresh((){});
            })]),
            option('Контуры мебели',_cadFurniture,(v)=>_cadFurniture=v),
            option('Названия и площади',_cadLabels,(v)=>_cadLabels=v),
            option('Размерные цепи всей квартиры',_cadDimensions,(v)=>_cadDimensions=v),
            option('Размеры по осям',_cadAxes,(v)=>_cadAxes=v),
            option('Сетка',_grid,(v)=>_grid=v),
            option('Привязки',_snapping,(v)=>_snapping=v),
            if(_snapping)option('Направляющие',_smartDirections,(v)=>_smartDirections=v),
            if(_snapping) ...[
              const Text('Шаг сдвига стены и мебели · мм'),
              Wrap(spacing:6,children:[for(final n in [1,5,10,25,50,100])
                ChoiceChip(label:Text('$n'),selected:_cadStep==n,showCheckmark:false,
                  onSelected:(_){setState(()=>_cadStep=n.toDouble());refresh((){});})]),
              Wrap(spacing:6,children:[for(final n in [0,1,5,15,30,45,90])
                ChoiceChip(label:Text(n==0?'Свободно':'$n°'),selected:_angleSnapDegrees==n,
                  showCheckmark:false,onSelected:(_){setState(()=>_angleSnapDegrees=n);refresh((){});})]),
            ],
            ListTile(leading:const Icon(Icons.layers_outlined),title:const Text('Подложка из 3D'),
              trailing:Text('${(_referenceOpacity*100).round()} %')),
            Slider(value:_referenceOpacity,max:.6,divisions:12,
              onChanged:(v){setState(()=>_referenceOpacity=v);refresh((){});}),
            ]),
            ExpansionTile(leading:const Icon(Icons.swap_vert),title:const Text('DXF'),children:[
              Row(mainAxisAlignment:MainAxisAlignment.spaceEvenly,children:[for(final save in [false,true])
                ActionChip(label:Text(save?'Экспорт DXF':'Импорт DXF'),onPressed:(){Navigator.pop(ctx);_dxf(save);})]),
            ]),
            const SizedBox(height:8),
          ]));
        })));
  }

  bool _localLivePlan = true;
  bool get _liveProjection => widget.livePlan ?? _localLivePlan;
  bool get _draggingScene {
    if (_dragWallId != null || _layoutDragDirty) return true;
    final id = _dragObjectId;
    if (id == null) return false;
    return !floor.planObjects.any((o) =>
        o.id == id && ZamerSceneFingerprint.movable(o));
  }

  bool get _layersSupportProjection =>
      _visibleLayers.length == ProjectLayer.values.length &&
      const [PlanDisplayLayer.walls, PlanDisplayLayer.openings,
        PlanDisplayLayer.floorFinishes, PlanDisplayLayer.furniture,
        PlanDisplayLayer.sanitary].every(_visibleCategories.contains);

  bool _cleanPlan = false;
  bool? _projectionReady;
  bool _openingNativePlan = false;

  Future<void> _previewNativePlan() async {
    if (_openingNativePlan) return;
    final camera = PlanViewportSnapshot.capture(
      viewport: _viewport, origin: _origin, mmToPx: _mmToPx,
      transform: _transform.value);
    if (camera == null) return;
    setState(() => _openingNativePlan = true);
    try {
      final packet = NativeProjectScene.encode(
        ZamerSceneGeometry.fromFloor(floor),
        topPlan: NativeProjectScene.topPlanCamera(camera, _viewport),
      );
      await const MethodChannel('ru.zamer/render_lab')
          .invokeMethod<dynamic>('openProjectPreview', packet);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось открыть GPU-план: $e')));
    } finally {
      if (mounted) setState(() => _openingNativePlan = false);
    }
  }

  void _projectionStatus(bool ready) {
    if (!mounted || !_liveProjection || _projectionReady == ready) return;
    setState(() => _projectionReady = ready);
  }

  void _toggleProjection() {
    setState(() {
      _draft.finish();
      _localLivePlan = !_liveProjection;
      _projectionReady = null;
    });
    widget.onLivePlanChanged?.call(_localLivePlan);
  }
  bool _snapping = true;
  bool _centered = false;
  Size _viewport = Size.zero;

  FloorPlan get floor => widget.floor;
  PlanWall? get _selectedWall =>
      _selectedWallId == null ? null : floor.wallById(_selectedWallId!);

  List<RoomFace> get _faces => GeometryService.roomFaces(floor);

  RoomFace? get _selectedRoomFace {
    final key = _selectedRoomFaceKey;
    if (key == null) return null;
    for (final face in _faces) {
      if (face.key == key) return face;
    }
    return null;
  }

  RoomMeta? get _selectedRoomMeta {
    final key = _selectedRoomFaceKey;
    if (key == null) return null;
    for (final meta in floor.roomMetas) {
      if (meta.faceKey == key) return meta;
    }
    return null;
  }

  String? get _selectedMaterialId {
    final meta = _selectedRoomMeta;
    if (meta == null) return null;
    return _materialCategory == 'Стены'
        ? meta.materials.wallMaterialId
        : meta.materials.floorMaterialId;
  }

  @override
  void initState() {
    super.initState();
    widget.propertyRequests?.addListener(_requestedAction);
    // Includes inertial motion after InteractiveViewer.onInteractionEnd.
    _transform.addListener(_viewportTransformChanged);
    GeometryService.syncRoomMetadata(floor);
    _topologyGaps = WallTopologyDiagnostics.findGaps(floor);
    _materialPickMode = widget.planTool == MeasurePlanTool.overview;
  }

  @override
  void didUpdateWidget(covariant PlanEditorMasterV4Screen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.propertyRequests != oldWidget.propertyRequests) {
      oldWidget.propertyRequests?.removeListener(_requestedAction);
      widget.propertyRequests?.addListener(_requestedAction);
    }
    if(!widget.viewportActive || oldWidget.planTool!=widget.planTool)_flight.stop();
    final wasProjectionTool = oldWidget.planTool == MeasurePlanTool.overview ||
        oldWidget.planTool == MeasurePlanTool.select;
    final isProjectionTool = widget.planTool == MeasurePlanTool.overview ||
        widget.planTool == MeasurePlanTool.select;
    if (oldWidget.livePlan != widget.livePlan ||
        oldWidget.viewportActive != widget.viewportActive ||
        wasProjectionTool != isProjectionTool) {
      _projectionReady = null;
    }
    if (!identical(widget.floor, oldWidget.floor)) {
      _topologyGaps = WallTopologyDiagnostics.findGaps(floor);
    }
    if (widget.viewportActive && (!oldWidget.viewportActive ||
        oldWidget.sharedViewport != widget.sharedViewport)) {
      _adoptViewport();
    }
    if (oldWidget.planTool != widget.planTool) {
      // Switching tools must not continue an unfinished wall/arc, dimension,
      // or vertex drag on the same shared canvas.
      _wallStartNodeId = null;
      _wallChainFirstNodeId = null;
      _wallChainSegments = 0;
      _lastWallSnapLabel = null;
      _liveWallSnap = null;
      _moveCameraInsteadOfDrawing = false;
      _stopEdgePan();
      _dimensionStartNodeId = null;
      _dimensionStartInterior = null;
      _dimensionStartInteriorNodeId = null;
      _dragNodeId = null;
      _nodeDragStartFloor = null;
      _nodeDragAffected.clear();
      _nodeDragInvalid = null;
      _dragSnap = null;
      _nodeDragChanged = false;
      _selectedNodeId = null;
      _selectedWallId = null;
      _selectedObjectId = null;
      _selectedRoomFaceKey = null;
      // Switching tools in the middle of a wall gesture is cancellation,
      // not approval of its last intermediate position.
      if (_dragWallStartFloor != null) {
        floor.restoreFrom(_dragWallStartFloor!);
      }
      _dragWallStartFloor = null;
      _dragWallStartFocalPx = null;
      _dragWallActivated = false;
      _dragWallId = null;
      _dragOpeningWallId = null;
      _dragOpeningId = null;
      _selectedOpeningWallId = null;
      _selectedOpeningId = null;
      _dragWallStartMm = null;
      _dragWallBaseTransform = null;
      _dragWallRejected = null;
      _dragWallModified = false;
      _dragWallOffsetMm = 0;
      _materialPickMode = widget.planTool == MeasurePlanTool.overview;
      _materialsExpanded = false;
    }
  }

  @override
  void dispose() {
    widget.propertyRequests?.removeListener(_requestedAction);
    _stopEdgePan();
    _flight.dispose();
    _transform.removeListener(_viewportTransformChanged);
    _paintZoom.dispose();
    _transform.dispose();
    super.dispose();
  }

  Future<void> _changed() async {
    GeometryService.syncRoomMetadata(floor);
    _topologyGaps = WallTopologyDiagnostics.findGaps(floor);
    if (_selectedRoomFaceKey != null && _selectedRoomFace == null) {
      _selectedRoomFaceKey = null;
    }
    await widget.onChanged();
    if (mounted) setState(() {});
  }

  double get _scale => math.max(PlanViewportSnapshot.minCanvasScale, PlanViewportSnapshot.canvasScale(_transform.value));

  Offset _toCanvas(PlanNode node) =>
      _origin + Offset(node.xMm * _mmToPx, node.yMm * _mmToPx);

  math.Point<double> _toMm(Offset p) => math.Point<double>(
        (p.dx - _origin.dx) / _mmToPx,
        (p.dy - _origin.dy) / _mmToPx,
      );

  bool _pointInPolygon(
    math.Point<double> point,
    List<math.Point<double>> polygon,
  ) {
    if (polygon.length < 3) return false;
    var inside = false;
    var j = polygon.length - 1;
    for (var i = 0; i < polygon.length; i++) {
      final a = polygon[i];
      final b = polygon[j];
      final crosses = (a.y > point.y) != (b.y > point.y);
      if (crosses) {
        final x = (b.x - a.x) * (point.y - a.y) /
                ((b.y - a.y).abs() < .000001 ? .000001 : b.y - a.y) +
            a.x;
        if (point.x < x) inside = !inside;
      }
      j = i;
    }
    return inside;
  }

  RoomFace? _roomAt(Offset canvasPoint) {
    final mm = _toMm(canvasPoint);
    for (final face in _faces) {
      if (_pointInPolygon(mm, face.innerPolygon)) return face;
    }
    return null;
  }

  void _selectRoomMode() {
    setState(() {
      _materialPickMode = true;
      _wallStartNodeId = null;
      _wallChainFirstNodeId = null;
      _wallChainSegments = 0;
      _dimensionStartNodeId = null;
      _selectedWallId = null;
    });
  }

  void _selectMaterialCategory(String category) {
    if (category != 'Пол' && category != 'Стены') {
      widget.onOpenMaterials();
      return;
    }
    setState(() {
      _materialCategory = category;
      _materialPickMode = true;
      _wallStartNodeId = null;
      _wallChainFirstNodeId = null;
      _wallChainSegments = 0;
      _dimensionStartNodeId = null;
      _selectedWallId = null;
    });
  }

  Future<void> _applyMaterial(VisualMaterialPreset material) async {
    GeometryService.syncRoomMetadata(floor);
    final meta = _selectedRoomMeta;
    if (meta == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Сначала нажмите на помещение.')),
        );
      }
      _selectRoomMode();
      return;
    }

    final settings = meta.materials;
    if (_materialCategory == 'Стены') {
      settings.wallMaterialId = material.id;
      if (material.pattern == 'tile') {
        settings.wallTile = true;
        settings.wallTileMaterialId = material.id;
      } else {
        settings.wallTile = false;
      }
    } else {
      settings.floorMaterialId = material.id;
      final tile = material.pattern == 'tile';
      settings.floorMode = tile ? 'tile' : 'laminate';
      settings.floorTile = tile;
    }

    await _changed();
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(milliseconds: 1100),
        content: Text('${material.name} • ${meta.name}'),
      ),
    );
  }

  double _distanceToSegment(Offset p, Offset a, Offset b) {
    final ab = b - a;
    final l2 = ab.dx * ab.dx + ab.dy * ab.dy;
    if (l2 <= 0) return (p - a).distance;
    final ap = p - a;
    final t = ((ap.dx * ab.dx + ap.dy * ab.dy) / l2).clamp(0.0, 1.0);
    return (p - (a + ab * t)).distance;
  }

  PlanWall? _wallNear(Offset point) {
    PlanWall? result;
    final precise = widget.nativeKitV2 && widget.planTool == MeasurePlanTool.select;
    var best = double.infinity;
    for (final wall in floor.walls) {
      if (!_visibleCategories.contains(PlanDisplayLayer.walls) ||
          !_visibleLayers.contains(
            wall.demolition ? ProjectLayer.demolition : wall.projectLayer,
          ) || wall.isCurved) continue;
      final a = floor.nodeById(wall.startNodeId);
      final b = floor.nodeById(wall.endNodeId);
      if (a == null || b == null) continue;
      final d = _distanceToSegment(point, _toCanvas(a), _toCanvas(b));
      final reach = precise ? math.max(7 / _scale, wall.thicknessMm * _mmToPx / 2 + 2 / _scale)
          : 34 / _scale;
      if (d <= reach && d < best) {
        best = d;
        result = wall;
      }
    }
    return result;
  }

  PlanNode? _nodeNear(Offset point) {
    PlanNode? result;
    var best = 28 / _scale;
    for (final node in floor.nodes) {
      final d = (_toCanvas(node) - point).distance;
      if (d < best) {
        best = d;
        result = node;
      }
    }
    return result;
  }

  void _movePlanObject(PlanObject object, DragUpdateDetails details) {
    if (_dragObjectId != object.id||object.pinned) return;
    final previousGlobal = _lastObjectDragGlobal;
    _lastObjectDragGlobal = details.globalPosition;
    if (previousGlobal == null) return;
    final screenDelta = details.globalPosition - previousGlobal;
    final deltaMm = screenDelta / (_mmToPx * _scale) + _dragRemainderMm;
    final oldX = object.xMm;
    final oldY = object.yMm;
    if(object.bundle.isNotEmpty){
      if(transformSet(floor,members(floor,object),(v)=>centerOf(v)+deltaMm)){
        _dragObjectDirty=true;
        setState((){});
      }
      return;
    }
    PlanDirectInteraction.moveObjectByMm(
      object,
      // Local delta is rotated by the hit target and affected by zoom.
      // Global screen delta divided by zoom follows the user's finger.
      dxMm: deltaMm.dx,
      dyMm: deltaMm.dy,
      snapMm: _snapping ? (_liveProjection?10.0:_cadStep) : 0,
    );
    // Retain sub-grid movement so slow drags at high zoom still advance.
    _dragRemainderMm = deltaMm - Offset(object.xMm - oldX, object.yMm - oldY);
    if(_snapping){
      final d=magnet(floor,object,(5/(_mmToPx*_scale)).clamp(8.0,65.0).toDouble());
      if(d.distance>.01){
        object.xMm+=d.dx;object.yMm+=d.dy;
        _dragRemainderMm-=d;
      }
    }
    if (SpaceCheckService.intersectsWall(floor, object)) {
      _dragRemainderMm = Offset.zero;
      slideToWall(floor, object, oldX, oldY, object.xMm, object.yMm);
      _dragObjectBlocked = object.xMm == oldX && object.yMm == oldY;
      _dragObjectDirty |= !_dragObjectBlocked;
    } else if (object.xMm != oldX || object.yMm != oldY) {
      _dragObjectBlocked = false;
      _dragObjectDirty = true;
    }
    setState(() {});
  }

  void _cancelObjectDrag() {
    final start = _dragStartMm;
    if (_dragObjectId == null || start == null) return;
    for (final item in floor.planObjects) {
      if (item.id != _dragObjectId) continue;
      final back=start-centerOf(item);
      for(final v in members(floor,item)){v..xMm+=back.dx..yMm+=back.dy;}
      break;
    }
    _dragObjectDirty = false;
    unawaited(_finishObjectDrag());
  }

  Future<void> _finishObjectDrag() async {
    if (_dragObjectId == null) return;
    final changed = _dragObjectDirty;
    setState(() {
      _dragObjectId = null;
      _lastObjectDragGlobal = null;
      _dragStartMm = null;
      _dragObjectBlocked = false;
      _dragObjectDirty = false;
    });
    if (changed) await _changed();
  }

  Iterable<Widget> _objectDragRegions() sync* {
    for (final object in floor.planObjects) {
      if (!_visibleLayers.contains(object.layer) ||
          (!_liveProjection && !_cadFurniture && object.type==PlanObjectType.furniture) ||
          !_visibleCategories.contains(switch (object.type) {
            PlanObjectType.furniture => PlanDisplayLayer.furniture,
            PlanObjectType.sanitary || PlanObjectType.waterPoint ||
            PlanObjectType.drainPoint => PlanDisplayLayer.sanitary,
            PlanObjectType.radiator => PlanDisplayLayer.engineering,
            PlanObjectType.lighting => PlanDisplayLayer.electrical,
            _ => PlanDisplayLayer.structures,
          })) continue;
      final catalog = ObjectCatalog.byId(object.catalogId);
      final mount = catalog.id == object.catalogId
          ? catalog.mount
          : CatalogMount.floor;
      if (mount != CatalogMount.floor) continue;
      if (widget.planTool == MeasurePlanTool.select && object.id != _selectedObjectId) continue;

      final width = math.max(26.0 / _scale, object.widthMm * _mmToPx);
      final depth = math.max(26.0 / _scale, object.depthMm * _mmToPx);
      final center = _origin + Offset(
        object.xMm * _mmToPx,
        object.yMm * _mmToPx,
      );
      yield Positioned(
        key: ValueKey('direct-object:${object.id}'),
        left: center.dx - width / 2,
        top: center.dy - depth / 2,
        width: width,
        height: depth,
        child: Transform.rotate(
          angle: object.rotationDeg * math.pi / 180,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () {
              if (_selectedObjectId == object.id) {
                widget.onEditObject?.call(object.id);
                return;
              }
              setState(() => _selectedObjectId = object.id);
              widget.onSelectionChanged?.call('object');
            },
            onPanStart: (details) => setState(() {
              _selectedObjectId = object.id;
              if (_planTouches.length > 1) return;
              _dragStartMm = Offset(object.xMm, object.yMm);
              _dragRemainderMm = Offset.zero;
              _dragObjectId = object.id;
              _lastObjectDragGlobal = details.globalPosition;
              _dragObjectBlocked = false;
              _dragObjectDirty = false;
            }),
            onPanUpdate: (details) => _movePlanObject(object, details),
            onPanEnd: (_) => _finishObjectDrag(),
            onPanCancel: _cancelObjectDrag,
            child: Container(
              decoration: BoxDecoration(
                color: _selectedObjectId == object.id
                    ? ZamerColors.accent.withValues(alpha: .065)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(4),
                border: _selectedObjectId == object.id
                    ? Border.all(
                        color: _dragObjectBlocked
                            ? ZamerColors.danger : ZamerColors.accent,
                        width: 1.5 / _scale,
                      )
                    : null,
              ),
            ),
          ),
        ),
      );
    }
  }

  void _syncGroupedFloorOffsets(RoomMaterialSettings source) {
    if (!floor.roomMetas.any((room) => identical(room.materials, source) &&
        floor.carpetRoomIds.contains(room.id))) return;
    for (final meta in floor.roomMetas) {
      if (!floor.carpetRoomIds.contains(meta.id) ||
          identical(meta.materials, source)) {
        continue;
      }
      final target = meta.materials;
      target.laminateOffsetXMm = source.laminateOffsetXMm;
      target.laminateOffsetYMm = source.laminateOffsetYMm;
      target.tileOffsetXMm = source.tileOffsetXMm;
      target.tileOffsetYMm = source.tileOffsetYMm;
      target.floorLayoutStartXMm = source.floorLayoutStartXMm;
      target.floorLayoutStartYMm = source.floorLayoutStartYMm;
    }
  }

  void _moveFloorLayout(
    RoomMaterialSettings settings,
    DragUpdateDetails details,
  ) {
    final face = _selectedRoomFace;
    if (face == null) return;
    PlanDirectInteraction.shiftFloorLayout(
      settings,
      anchor: LayoutService.floorPatternAnchor(floor, face),
      worldDxMm: details.delta.dx / _mmToPx,
      worldDyMm: details.delta.dy / _mmToPx,
    );
    _syncGroupedFloorOffsets(settings);
    _layoutDragDirty = true;
    setState(() {});
  }

  Future<void> _finishLayoutDrag() async {
    if (!_layoutDragDirty) return;
    _layoutDragDirty = false;
    await _changed();
  }

  Widget? _layoutDragRegion() {
    if (!_materialPickMode || _materialCategory != 'Пол') return null;
    final face = _selectedRoomFace;
    final meta = _selectedRoomMeta;
    if (face == null || meta == null || face.innerPolygon.length < 3) return null;

    final points = face.innerPolygon
        .map(
          (point) => _origin + Offset(
            point.x * _mmToPx,
            point.y * _mmToPx,
          ),
        )
        .toList(growable: false);
    final minX = points.map((p) => p.dx).reduce(math.min);
    final maxX = points.map((p) => p.dx).reduce(math.max);
    final minY = points.map((p) => p.dy).reduce(math.min);
    final maxY = points.map((p) => p.dy).reduce(math.max);
    final local = points
        .map((point) => point - Offset(minX, minY))
        .toList(growable: false);

    return Positioned(
      left: minX,
      top: minY,
      width: math.max(1.0, maxX - minX),
      height: math.max(1.0, maxY - minY),
      child: ClipPath(
        clipper: _RoomDragClipper(local),
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onPanStart: (_) => _layoutDragDirty = false,
          onPanUpdate: (details) => _moveFloorLayout(meta.materials, details),
          onPanEnd: (_) => _finishLayoutDrag(),
          onPanCancel: _finishLayoutDrag,
          child: const SizedBox.expand(),
        ),
      ),
    );
  }


  void _viewportTransformChanged() {
    // Scale changes must repaint screen-sized CAD labels even when the
    // parent editor is not rebuilt. Pure translations keep the same painter.
    _paintZoom.value = _scale;
    _publishViewport();
  }

  void _publishViewport() {
    if (!widget.viewportActive) return;
    final link = widget.sharedViewport;
    if (link == null) return;
    final snapshot = PlanViewportSnapshot.capture(
      viewport: _viewport, origin: _origin,
      mmToPx: _mmToPx, transform: _transform.value);
    if (snapshot == null) return;
    if (link.value case final existing?) {
      if (snapshot.nearlyEquals(existing)) return;
    }
    link.value = snapshot;
  }

  void _adoptViewport() {
    if (!mounted || !widget.viewportActive || _viewport.isEmpty) return;
    final saved = widget.sharedViewport?.value;
    if (saved == null) return;
    final matrix = saved.toCanvasTransform(
      viewport: _viewport, origin: _origin,
      mmToPx: _mmToPx);
    if (matrix == null) return;
    _transform.value = matrix;
    setState(() => _centered = true);
  }

  void _fit({bool animate=false}) {
    if (_viewport.isEmpty) return;
    final extent=<Offset>[for(final n in floor.nodes)Offset(n.xMm,n.yMm),
      if(!_liveProjection)for(final d in floor.drafts)if(!_draft.hidden.contains(d.layer))for(final p in d.points)Offset(p.x,p.y)];
    if (extent.isEmpty) {
      final center = Offset(_viewport.width / 2, _viewport.height / 2);
      _transform.value = Matrix4.identity()
        ..translate(center.dx - _origin.dx,
            center.dy - _origin.dy);
      if (mounted) setState(() {});
      _publishViewport();
      return;
    }
    final left = widget.nativeKitV2 ? 26.0 : 70.0;
    final right = widget.nativeKitV2 ? 26.0 : 70.0;
    final top = widget.nativeKitV2 ? math.min(102.0,_viewport.height*.2) : 18.0;
    final bottom = widget.nativeKitV2 ? math.min(92.0,_viewport.height*.18) : 18.0;
    final usableW = math.max(120.0, _viewport.width - left - right);
    final usableH = math.max(160.0, _viewport.height - top - bottom);
    final minX=extent.map((p)=>p.dx).reduce(math.min),maxX=extent.map((p)=>p.dx).reduce(math.max);
    final minY=extent.map((p)=>p.dy).reduce(math.min),maxY=extent.map((p)=>p.dy).reduce(math.max);
    final widthPx = math.max(1.0, (maxX - minX) * _mmToPx);
    final heightPx = math.max(1.0, (maxY - minY) * _mmToPx);
    final scale = math.min(
      2.8,
      math.max(PlanViewportSnapshot.minCanvasScale, math.min(usableW / widthPx, usableH / heightPx) * .96),
    );
    final center = _origin +
        Offset((minX + maxX) * .5 * _mmToPx, (minY + maxY) * .5 * _mmToPx);
    final target = Offset(left + usableW / 2, top + usableH / 2);
    _goTo(Matrix4.identity()
      ..translate(target.dx - center.dx * scale, target.dy - center.dy * scale)
      ..scale(scale),animate?400:0);
    if (mounted) setState(() {});
    _publishViewport();
  }

  void _zoom(double factor) {
    final current = PlanViewportSnapshot.canvasScale(_transform.value);
    final next = (current * factor).clamp(PlanViewportSnapshot.minCanvasScale, PlanViewportSnapshot.maxCanvasScale);
    if (_viewport.isEmpty) return;
    final center = Offset(_viewport.width / 2, _viewport.height / 2);
    final scene = _transform.toScene(center);
    _goTo(Matrix4.identity()
      ..translate(center.dx - scene.dx * next, center.dy - scene.dy * next)
      ..scale(next),180);
    setState(() {});
    _publishViewport();
  }

  // In Select mode a one-finger drag starting on an eligible straight wall
  // translates both endpoints together. An empty-space gesture still pans
  // the viewport; a two-finger gesture always remains a normal zoom.
  void _wallDragStart(ScaleStartDetails details) {
    _flight.stop();
    if ((widget.planTool != MeasurePlanTool.select &&
        (_liveProjection || widget.planTool!=MeasurePlanTool.overview)) ||
        details.pointerCount != 1) return;
    final point = _transform.toScene(details.localFocalPoint);
    final wall = _wallNear(point);
    if (wall == null || !OrthogonalWallEditService.preview(
      floor, wallId: wall.id, offsetMm: 0,
    ).isValid) return;
    setState(() {
      _selectedObjectId = _selectedRoomFaceKey = null;
      _selectedOpeningWallId = _selectedOpeningId = null;
      _selectedWallId = wall.id;
      _dragWallId = wall.id;
      _dragWallStartFloor = FloorPlan.fromJson(floor.toJson());
      _dragWallStartFocalPx = details.localFocalPoint;
      _dragWallActivated = false;
      _dragWallStartMm = _toMm(point);
      _dragWallBaseTransform = Matrix4.copy(_transform.value);
      _dragWallOffsetMm = 0;
      _dragWallModified = false;
      _dragWallRejected = null;
    });
  }

  void _wallDragUpdate(ScaleUpdateDetails details) {
    final id = _dragWallId;
    final originMm = _dragWallStartMm;
    final base = _dragWallBaseTransform;
    if (id == null || originMm == null || base == null) return;
    if (details.pointerCount != 1) {
      // Pinch/navigation should not commit a half-finished wall move.
      unawaited(_wallDragFinish(cancel: true));
      return;
    }
    // InteractiveViewer updates its matrix as part of the same gesture.
    // Undo ONLY that camera pan while an actual wall is being dragged.
    _transform.value = Matrix4.copy(base);
    final touch = _toMm(_transform.toScene(details.localFocalPoint));
    final wall = floor.wallById(id);
    if (wall == null) return;
    final a = floor.nodeById(wall.startNodeId);
    final b = floor.nodeById(wall.endNodeId);
    if (a == null || b == null) return;
    final vertical = (a.xMm - b.xMm).abs() < .5;
    final horizontal = (a.yMm - b.yMm).abs() < .5;
    if (!vertical && !horizontal) return;
    final originalTouch = _dragWallStartFocalPx;
    if (!_dragWallActivated) {
      if (originalTouch == null || !WallDragTouchPolicy.shouldStart(
        originalTouch, details.localFocalPoint,
        verticalWall: vertical,
      )) return;
      _dragWallActivated = true;
    }

    // Only the normal direction moves the wall; length and right angles
    // remain constrained by OrthogonalWallEditService.
    final rawOffset = vertical
        ? touch.x - originMm.x : touch.y - originMm.y;
    final step = _snapping ? (_liveProjection?10.0:_cadStep) : 1.0;
    final wanted = (rawOffset / step).round() * step;
    final change = wanted - _dragWallOffsetMm;
    if (change.abs() < .01) {
      // The finger has returned to a known-valid position after briefly
      // crossing a prohibited area. Remove the stale rejection warning.
      if (_dragWallRejected != null) {
        setState(() => _dragWallRejected = null);
      }
      return;
    }
    final result = OrthogonalWallEditService.move(
      floor, wallId: id, offsetMm: change,
    );
    if (!result.isValid) {
      setState(() => _dragWallRejected = result.message);
      return;
    }
    _dragWallOffsetMm = wanted;
    _dragWallRejected = null;
    _dragWallModified = true;
    setState(() {});
  }

  Future<void> _wallDragFinish({bool cancel = false}) async {
    if (_dragWallId == null) return;
    // Returning exactly to the original wall location is a no-op, not a
    // separate undo/history event.
    final changed = _dragWallActivated &&
        _dragWallModified && _dragWallOffsetMm.abs() >= .01;
    final rejected = _dragWallRejected;
    final beforeDrag = _dragWallStartFloor;
    final mustRollback = cancel || rejected != null;
    // One transaction for the entire drag: an invalid final position or
    // interrupted multitouch gesture never saves the last valid intermediate.
    if (mustRollback && beforeDrag != null) {
      floor.restoreFrom(beforeDrag);
    }
    setState(() {
      _dragWallId = null;
      _dragWallStartFloor = null;
      _dragWallStartFocalPx = null;
      _dragWallActivated = false;
      _dragWallBaseTransform = null;
      _dragWallStartMm = null;
      _dragWallModified = false;
      _dragWallRejected = null;
      _dragWallOffsetMm = 0;
    });
    if (mustRollback) {
      if (!cancel && rejected != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          duration: const Duration(milliseconds: 2200),
          content: Text('Сдвиг стены отменён: $rejected'),
        ));
      }
      return;
    }
    if (changed) await _changed(); // exactly one undo entry per valid drag
  }

  void _focusFirstTopologyGap() {
    if (_topologyGaps.isEmpty || _viewport.isEmpty) return;
    final node = floor.nodeById(_topologyGaps.first.sourceNodeId);
    if (node == null) return;
    final focus = _toCanvas(node);
    final scale = _scale;
    _transform.value = Matrix4.identity()
      ..translate(_viewport.width / 2 - focus.dx * scale,
          _viewport.height / 2 - focus.dy * scale)
      ..scale(scale);
    _publishViewport();
    setState(() {});
  }

  Future<void> _repairFirstTopologyGap() async {
    if (_topologyGaps.isEmpty) return;
    final result = WallTopologyRepairService.repair(
      floor, _topologyGaps.first,
    );
    if (!result.isValid) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        duration: const Duration(milliseconds: 2400),
        content: Text('Соединение отменено: ${result.message}'),
      ));
      return;
    }
    _selectedNodeId = result.nodeId;
    await _changed();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        duration: Duration(milliseconds: 1400),
        content: Text('Разрыв стен соединён'),
      ));
    }
  }

  Future<void> _tapCanvas(TapUpDetails details) async {
    // A tap in the deliberate navigation mode must never create a wall.
    if (_moveCameraInsteadOfDrawing) return;
    final p = details.localPosition;
    if(widget.nativeKitV2 &&
        (widget.planTool==MeasurePlanTool.select || (!_liveProjection && widget.planTool==MeasurePlanTool.overview))){
      final active = _focus;
      // A freshly revealed dimension can appear directly under the finger.
      // Let a repeat at that spot open the selection once before label editing.
      final previous = _selectionTap;
      _selectionTap = null;
      final repeat = !active.all && previous != null &&
          (previous - p).distance * _scale <= 8 &&
          (active.room != null || active.wall != null);
      if(!_liveProjection && active.hasDimensions && !repeat){
        final layout=CadDimensionLayout(_scale);
        for(final face in _faces){
          if(face.edges.any((edge)=>floor.wallById(edge.wallId)?.isCurved!=false))continue;
          for(final d in RoomInteriorDimensionsService.forFace(face)){
            if (!active.includes(d, face, _mmToPx * _scale)) continue;
            final a=_origin+Offset(d.start.x,d.start.y)*_mmToPx,b=_origin+Offset(d.end.x,d.end.y)*_mmToPx;
            final rect=layout.place(a,b,d.lengthMm.round());
            if(rect==null || !rect.contains(p))continue;
            final edge=face.edges[d.startEdgeIndex];
            final w=floor.wallById(!active.all && active.wall != null ? active.wall! : edge.wallId);
            if(w==null||w.isCurved)continue;
            setState(() {
              _selectedWallId = w.id;
              _selectedRoomFaceKey = _selectedObjectId = null;
              _selectedOpeningWallId = _selectedOpeningId = null;
            });
            widget.onSelectionChanged?.call('wall');
            await _resizeSelectedWall(faceKey:face.key);
            return;
          }
        }
      }
      final opening=_visibleCategories.contains(PlanDisplayLayer.openings)?_openingNear(p):null;
      final wall=opening==null?_wallNear(p):null;
      final object = wall == null && opening == null && widget.planTool == MeasurePlanTool.select
          ? _pickModel(p) : null;
      final face=wall==null && opening==null && object==null ? _roomAt(p):null;
      final again=opening!=null && opening.opening.id==_selectedOpeningId;
      final sameWall=wall!=null && wall.id==_selectedWallId;
      final sameObject=object!=null && object.id==_selectedObjectId;
      final sameRoom=face != null && face.key == _selectedRoomFaceKey;
      setState((){
        _selectedOpeningWallId=opening?.wall.id;
        _selectedOpeningId=opening?.opening.id;
        _selectedWallId=wall?.id;
        _selectedObjectId=object?.id;
        _selectedRoomFaceKey=face?.key;
        _selectedNodeId=null;
      });
      widget.onSelectionChanged?.call(opening!=null?
        (opening.opening.type==OpeningType.door?'door':'window'):
        wall!=null?'wall':object!=null?'object':face==null?null:'room');
      if (again || sameWall || sameRoom || sameObject) {
        await _openSelection();
      } else if (wall != null || face != null) {
        _selectionTap = p;
      }
      return;
    }
    // Direct interaction on the same production CAD viewport. A tool change
    // never navigates to an alternate floor-plan canvas.
    if (widget.planTool != MeasurePlanTool.overview) {
      switch (widget.planTool) {
        case MeasurePlanTool.select:
          setState(() {
            _selectedWallId = _wallNear(p)?.id;
            _selectedNodeId = _nodeNear(p)?.id;
            _selectedRoomFaceKey = _selectedWallId == null && _selectedNodeId == null
                ? _roomAt(p)?.key : null;
          });
          widget.onSelectionChanged?.call(_selectedWallId != null
              ? 'wall' : _selectedNodeId != null ? 'node' :
              _selectedRoomFaceKey != null ? 'room' : null);
        case MeasurePlanTool.nodes:
          final previousNode = _selectedNodeId;
          setState(() {
            _selectedNodeId = _nodeNear(p)?.id;
            _selectedWallId = null;
          });
          widget.onSelectionChanged?.call(
              _selectedNodeId != null ? 'node' : null);
          if (_selectedNodeId != null && previousNode == _selectedNodeId) await _editSelectedNode();
        case MeasurePlanTool.exterior:
          await _createWall(p, type: WallType.exterior, askLength:true);
        case MeasurePlanTool.partition:
          await _createWall(p, type: WallType.partition, askLength:true);
        case MeasurePlanTool.arc:
        case MeasurePlanTool.precision:
          await _createArc(p);
        case MeasurePlanTool.openings:
          final hit = _openingNear(p);
          if (hit != null) {
            final alreadySelected =
                _selectedOpeningWallId == hit.wall.id &&
                _selectedOpeningId == hit.opening.id;
            setState(() {
              _selectedOpeningWallId = hit.wall.id;
              _selectedOpeningId = hit.opening.id;
            });
            widget.onSelectionChanged?.call(
              hit.opening.type == OpeningType.door ? 'door' : 'window');
            // Second tap opens the full numeric editor. The first tap shows
            // only the compact, anchored inspector.
            if (alreadySelected) await _editOpening(hit.wall, hit.opening);
          } else {
            setState(() {
              _selectedOpeningWallId = null;
              _selectedOpeningId = null;
            });
            widget.onSelectionChanged?.call(null);
            await _addOpening(p,
              chooseType: widget.preferredOpeningType == null);
          }
        case MeasurePlanTool.demolition:
          await _toggleDemolition(p);
        case MeasurePlanTool.dimensions:
          await _addDimension(p);
        case MeasurePlanTool.overview:
          break;
      }
      return;
    }
    if (_materialPickMode) {
      final face = _roomAt(p);
      setState(() {
        _selectedRoomFaceKey = face?.key;
        _selectedWallId = null;
      });
      widget.onSelectionChanged?.call(face == null ? null : 'room');
      if (face == null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            duration: Duration(milliseconds: 900),
            content: Text('Нажмите внутри замкнутого помещения.'),
          ),
        );
      }
      return;
    }

    switch (_tool) {
      case ZMeasureTool.walls:
        final wall = _wallNear(p);
        if (wall != null && _wallStartNodeId == null) {
          setState(() => _selectedWallId = wall.id);
          return;
        }
        await _createWall(p);
      case ZMeasureTool.openings:
        await _addOpening(p);
      case ZMeasureTool.objects:
        widget.onOpenObjects();
      case ZMeasureTool.dimensions:
        await _addDimension(p);
      case ZMeasureTool.text:
        await _editNotes();
      case ZMeasureTool.layers:
        await _layersSheet();
    }
  }

  WallDrawingTarget _snapDrawTarget(
    PlanNode start,
    math.Point<double> raw,
  ) => WallDrawingService.snap(
    floor,
    startNodeId: start.id,
    raw: raw,
    enabled: _snapping,
    angleStepDegrees: _angleSnapDegrees,
    nodeCaptureMm: 14 / (_mmToPx * _scale),
    wallCaptureMm: 12 / (_mmToPx * _scale),
    allowWallFaces: _captureWallFace,
    constructionGuides:_smartDirections,
    gridMm:_cadStep,
    previousSnap: _liveWallSnap,
    priorityNodeId: _wallChainSegments >= 2
        ? _wallChainFirstNodeId : null,
  );

  // Listener is passive: it never claims a gesture. Navigation is only
  // possible when the user explicitly selects the hand control. The draft
  // uses the same WallDrawingService.snap() result as the committed segment.
  void _stopEdgePan() {
    _edgePanTimer?.cancel();
    _edgePanTimer = null;
    _wallPointerId = null;
    _wallPointerViewport = null;
    _wallPointerStartGlobal = null;
    _wallPointerDragging = false;
  }

  void _wallPointerDown(PointerDownEvent event) {
    _activeCanvasPointers.add(event.pointer);
    if (_activeCanvasPointers.length > 1) {
      // Two fingers zoom without committing a phantom wall segment or
      // dragging any active CAD node by the second finger.
      _pinchInProgress = true;
      _stopEdgePan();
      if (_dragNodeId != null) _nodeDragCancel();
      if (_dragWallId != null) unawaited(_wallDragFinish(cancel: true));
      return;
    }
    if (_pinchInProgress ||
        !_drawingWall || _moveCameraInsteadOfDrawing ||
        (widget.planTool != MeasurePlanTool.exterior &&
         widget.planTool != MeasurePlanTool.partition) ||
        _wallStartNodeId == null || _wallPointerId != null) return;
    _wallPointerId = event.pointer;
    _wallPointerStartGlobal = event.position;
    _wallPointerViewport = MatrixUtils.transformPoint(
      _transform.value, event.localPosition,
    );
    _wallPointerDragging = false;
    _updateLiveWallGuide(event);
  }

  void _wallPointerMove(PointerMoveEvent event) {
    if (_pinchInProgress) return;
    if (_wallPointerId != null && event.pointer != _wallPointerId) return;
    _updateLiveWallGuide(event);
    if (event.pointer != _wallPointerId || _wallPointerStartGlobal == null ||
        !_drawingWall || _moveCameraInsteadOfDrawing) return;
    _wallPointerViewport = MatrixUtils.transformPoint(
      _transform.value, event.localPosition,
    );
    if ((event.position - _wallPointerStartGlobal!).distance > 9) {
      _wallPointerDragging = true;
    }
    if (_wallPointerDragging && _edgePanTimer == null) {
      _edgePanTimer = Timer.periodic(
        const Duration(milliseconds: 30), (_) => _edgePanTick(),
      );
    }
  }

  void _edgePanTick() {
    final pos = _wallPointerViewport;
    if (!mounted || pos == null || !_wallPointerDragging ||
        !_drawingWall || _moveCameraInsteadOfDrawing || _viewport.isEmpty) {
      _edgePanTimer?.cancel();
      _edgePanTimer = null;
      return;
    }
    // An extended edge band avoids the old premature slowdown; speed
    // continues ramping up as the finger approaches or passes the edge.
    const margin = 105.0;
    const speed = 22.0;
    double velocity(double coordinate, double extent) {
      if (coordinate < margin) {
        return speed * ((margin - coordinate) / margin).clamp(0.0, 1.0);
      }
      if (coordinate > extent - margin) {
        return -speed *
            ((coordinate - (extent - margin)) / margin).clamp(0.0, 1.0);
      }
      return 0;
    }
    final dx = velocity(pos.dx, _viewport.width);
    final dy = velocity(pos.dy, _viewport.height);
    if (dx == 0 && dy == 0) return;
    final matrix = Matrix4.copy(_transform.value);
    matrix.storage[12] += dx;
    matrix.storage[13] += dy;
    _transform.value = matrix;
    _rebaseSceneAt(pos);
    _updateWallGuideAt(_transform.toScene(pos));
  }

  // Rebase CAD scene coordinates when an edge-drawn wall approaches the
  // finite Flutter canvas. Changing the origin and compensating the camera
  // by exactly zoom*shift preserves every saved millimetre coordinate and
  // the wall endpoint under the user's finger. Panning can continue across
  // successive virtual tiles without changing the saved floor geometry.
  void _rebaseSceneAt(Offset viewportPoint) {
    final scene = _transform.toScene(viewportPoint);
    const low = 6000.0, high = 26000.0, step = 12000.0;
    final shiftX = scene.dx < low ? step : scene.dx > high ? -step : 0.0;
    final shiftY = scene.dy < low ? step : scene.dy > high ? -step : 0.0;
    if (shiftX == 0 && shiftY == 0) return;
    final delta = Offset(shiftX, shiftY);
    final zoom = _scale;
    final matrix = Matrix4.copy(_transform.value);
    matrix.storage[12] -= delta.dx * zoom;
    matrix.storage[13] -= delta.dy * zoom;
    _origin += delta;
    _transform.value = matrix;
    if (mounted) setState(() {});
  }

  void _wallPointerCancel(PointerCancelEvent event) {
    _activeCanvasPointers.remove(event.pointer);
    if (event.pointer == _wallPointerId) _stopEdgePan();
    if (_activeCanvasPointers.isEmpty) _pinchInProgress = false;
  }

  void _wallPointerUp(PointerEvent event) {
    _activeCanvasPointers.remove(event.pointer);
    if (_pinchInProgress) {
      if (_activeCanvasPointers.isEmpty) _pinchInProgress = false;
      return;
    }
    if (event.pointer != _wallPointerId) return;
    final endViewport = _wallPointerViewport;
    final shouldCommit = _wallPointerDragging && _wallStartNodeId != null &&
        _drawingWall && !_moveCameraInsteadOfDrawing && endViewport != null;
    final target = endViewport == null ? null :
        _transform.toScene(endViewport);
    _stopEdgePan();
    // Edge auto-pan moves the CAD camera outside InteractiveViewer gestures.
    // Publish its final position, otherwise switching to Floor resets zoom.
    _publishViewport();
    if (shouldCommit && target != null) {
      unawaited(_createWall(
        target,
        type: widget.planTool == MeasurePlanTool.exterior
            ? WallType.exterior : WallType.partition,
      ));
    }
  }

  void _updateLiveWallGuide(PointerEvent event) {
    _updateWallGuideAt(event.localPosition);
  }

  void _updateWallGuideAt(Offset canvasPosition) {
    if (_moveCameraInsteadOfDrawing || !_drawingWall ||
        (widget.planTool != MeasurePlanTool.exterior &&
         widget.planTool != MeasurePlanTool.partition) ||
        _wallStartNodeId == null) return;
    final start = floor.nodeById(_wallStartNodeId!);
    if (start == null) return;
    final raw = _toMm(canvasPosition);
    final snap = _snapDrawTarget(start, raw);
    final previous = _liveWallSnap;
    if((snap.targetNodeId!=null||snap.targetWallId!=null||snap.guide!=null) &&
        (previous?.targetNodeId!=snap.targetNodeId||previous?.targetWallId!=snap.targetWallId||
        previous?.guide!=snap.guide))unawaited(HapticFeedback.selectionClick());
    if (previous != null &&
        previous.guide==snap.guide &&
        previous.kind == snap.kind &&
        previous.targetNodeId == snap.targetNodeId &&
        previous.targetWallId == snap.targetWallId &&
        previous.facePoint == snap.facePoint &&
        WallDrawingService.distance(previous.point, snap.point) < 2) {
      return;
    }
    setState(() {
      _liveWallSnap = snap;
      _lastWallSnapLabel = snap.label;
    });
  }

  /// Compact drafting HUD: feedback comes from the exact same captured
  /// point that will be committed, not from a decorative cursor overlay.
  Widget _liveSnapHud() {
    final start = floor.nodeById(_wallStartNodeId ?? '');
    final snap = _liveWallSnap;
    if (start == null || snap == null) return const SizedBox.shrink();
    final dx = snap.point.x - start.xMm;
    final dy = snap.point.y - start.yMm;
    final lengthMm = math.sqrt(dx * dx + dy * dy);
    final angle = math.atan2(dy, dx) * 180 / math.pi;
    final closesOutline = _wallChainSegments >= 2 &&
        snap.targetNodeId == _wallChainFirstNodeId &&
        snap.targetNodeId != null;
    final kind = closesOutline
        ? 'Замкнуть контур' : !_snapping ? 'Без привязки' : snap.label;
    final target = snap.targetNodeId != null
        ? ' · Узел' : snap.targetWallId != null ? ' · Стена' : '';
    final kindLabel = '$kind$target';
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xED10171D),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: ZamerColors.accent.withValues(alpha: .38)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(kindLabel,
                style: const TextStyle(
                  color: ZamerColors.accent, fontSize: 11,
                  fontWeight: FontWeight.w700)),
              Text('${lengthMm.round()} мм  ·  ${angle.round()}°  ·  ${_insideChain ? "углы" : "оси"}',
                style: const TextStyle(
                  color: ZamerColors.textPrimary, fontSize: 11)),
            ],
          ),
        ),
      ),
    );
  }

  WallDraftGuidePainter? _wallPreviewPainter() {
    final startId = _wallStartNodeId;
    final snap = _liveWallSnap;
    if (startId == null || snap == null ||
        (widget.planTool != MeasurePlanTool.exterior &&
         widget.planTool != MeasurePlanTool.partition)) return null;
    final start = floor.nodeById(startId);
    if (start == null) return null;
    final corner = _snapping ? WallDrawingService.alignedCornerAhead(
      floor, startNodeId: start.id, currentPoint: snap.point,
    ) : null;
    return WallDraftGuidePainter(
      from: _toCanvas(start),
      oppositeCorner: corner == null ? null :
          _origin + Offset(corner.x * _mmToPx, corner.y * _mmToPx),
      to: _origin + Offset(
        snap.point.x * _mmToPx,
        snap.point.y * _mmToPx,
      ),
      mmToPx: _mmToPx,
      zoom: _scale,
      wallThicknessMm: widget.planTool == MeasurePlanTool.exterior ? 300 : 100,
      snapKind: snap.kind,
      snapLabel: snap.label,
      facePoint: snap.facePoint == null ? null :
          _origin + Offset(
            snap.facePoint!.x * _mmToPx,
            snap.facePoint!.y * _mmToPx,
          ),
      drawFaces: _showLiveWallFaces,
    );
  }

  Future<void> _createWall(Offset p, {WallType type = WallType.partition, bool askLength = false}) async {
    if (_wallStartNodeId == null) {
      final snapshot = FloorPlan.fromJson(floor.toJson());
      late final PlanNode node;
      try {
        node = GeometryService.ensureAnchor(
          floor,
          _toMm(p),
          captureMm: _snapping ? 13 / (_mmToPx * _scale) : 0,
          newNodeRoundingMm: _snapping ? _cadStep : 0,
        );
      } on StateError catch (error) {
        floor.restoreFrom(snapshot);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(error.message.toString())),
          );
        }
        return;
      }
      setState(() {
        _startRun(node);
        _lastWallSnapLabel = 'Начало стены';
        _liveWallSnap = null;
        _selectedWallId = null;
      });
      await _changed();
      return;
    }
    final start = floor.nodeById(_wallStartNodeId!);
    if (start == null) {
      setState(() => _wallStartNodeId = null);
      return;
    }
    final snap = _snapDrawTarget(start, _toMm(p));
    setState(() => _lastWallSnapLabel = snap.label);
    if (askLength && _insideChain && snap.targetNodeId != _wallChainFirstNodeId) {
      final dx = snap.point.x-start.xMm, dy = snap.point.y-start.yMm;
      final degrees = math.atan2(dy,dx) * 180 / math.pi;
      await _enterWallLength(bearing: degrees, hint: math.sqrt(dx*dx+dy*dy));
      return;
    }
    await _commitWallSegment(
      start: start,
      point: snap.point,
      type: type,
    );
  }

  Future<String?> _commitWallSegment({
    required PlanNode start,
    required math.Point<double> point,
    required WallType type,
    double? typedMm,
    bool fromSheet = false,
  }) async {
    String reject(String message) {
      if (!fromSheet && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      }
      return message;
    }
    final startPoint = math.Point<double>(start.xMm, start.yMm);
    final distance = WallDrawingService.distance(startPoint, point);
    if (!distance.isFinite || distance < minAxisMm ||
        distance > WallDrawingService.maximumLengthMm + 1e-6) {
      return reject('Длина стены от 1 мм до 100 м');
    }
    final oldIds = floor.walls.map((w) => w.id).toSet();
    final snapshot = FloorPlan.fromJson(floor.toJson());
    final drawn = <PlanWall>[];
    late final PlanNode end;
    try {
      end = GeometryService.addWallFromNode(
        floor,
        startNodeId: start.id,
        endPoint: point,
        type: type,
        thicknessMm: type == WallType.exterior ? 300 : 100,
        material: type == WallType.exterior
            ? WallMaterial.gasBlock : WallMaterial.drywall,
        // The snap engine already chose the geometric target: do not
        // capture an unrelated node within 80 mm or round exact dimensions.
        endpointCaptureMm: _insideChain ? .001 : .5,
        endpointRoundingMm: 0,
        newlyDrawnWalls: drawn,
      );
      if (_insideChain) {
        final closing = end.id == _wallChainFirstNodeId;
        if (drawn.length != 1 || floor.walls.length != oldIds.length + 1 ||
            drawn.single.startNodeId != start.id || drawn.single.endNodeId != end.id ||
            (!closing && floor.nodeDegree(end.id) != 1)) {
          throw StateError('Контур пересекает стену. Для примыкания начните по осям.');
        }
        final room = InsideChain.append(floor, drawn.single, typedMm: typedMm);
        if (closing && room == null) {
          throw StateError('Не удалось замкнуть контур. Проверьте углы.');
        }
      } else if (typedMm != null &&
          (drawn.isEmpty || (floor.nodeById(end.id) == null) ||
           (WallDrawingService.distance(startPoint, math.Point<double>(end.xMm, end.yMm)) - typedMm).abs() > .001)) {
        throw StateError('Узел изменит размер. Проверьте длину.');
      }
    } on StateError catch (error) {
      // A wall can intersect multiple hosts; if any requested split is
      // invalid, never leave a half-completed floor or detached opening.
      floor.restoreFrom(snapshot);
      return reject(error.message.toString());
    }
    final changed = drawn.isNotEmpty ||
        floor.walls.any((wall) => !oldIds.contains(wall.id));
    for (final wall in drawn) {
      wall.projectLayer = _drawingLayer;
      wall.demolition = _drawingLayer == ProjectLayer.demolition;
    }
    _lastWallAngleDegrees =
        math.atan2(end.yMm - start.yMm, end.xMm - start.xMm) * 180 / math.pi;
    final closed = WallDrawingService.closesChain(
      firstNodeId: _wallChainFirstNodeId,
      endNodeId: end.id,
      completedSegments: _wallChainSegments,
      changed: changed,
    );
    setState(() {
      _wallStartNodeId = closed ? null : end.id;
      _wallChainSegments = closed ? 0 : _wallChainSegments + (changed ? 1 : 0);
      if (closed) _wallChainFirstNodeId = null;
      _lastWallSnapLabel = closed ? 'Контур замкнут' : _lastWallSnapLabel;
      _liveWallSnap = null;
      if (drawn.isNotEmpty) _selectedWallId = drawn.last.id;
    });
    if (changed) await _changed();
    if (closed && mounted && fromSheet) _fit(animate: true);
    return null;
  }

  double? get _closingDistance {
    final first = floor.nodeById(_wallChainFirstNodeId ?? '');
    final last = floor.nodeById(_wallStartNodeId ?? '');
    if (_wallChainSegments < 2 || first == null || last == null) return null;
    return GeometryService.distance(first, last);
  }

  Future<String?> _submitSide(double? length, double degrees, bool entered) async {
    final start = floor.nodeById(_wallStartNodeId ?? '');
    final first = floor.nodeById(_wallChainFirstNodeId ?? '');
    if (start == null || first == null) return 'Отметьте начальную точку';
    final point = length == null ? math.Point<double>(first.xMm, first.yMm)
      : WallDrawingService.lengthEndpoint(
          start: math.Point<double>(start.xMm, start.yMm),
          lengthMm: length, angleDegrees: degrees % 360);
    return _commitWallSegment(start: start, point: point,
      typedMm: entered ? length : null, fromSheet: true,
      type: widget.planTool == MeasurePlanTool.exterior
          ? WallType.exterior : WallType.partition);
  }

  Future<void> _enterWallLength({double? bearing, double? hint}) async {
    if (floor.nodeById(_wallStartNodeId ?? '') == null) return;
    final stats = _WallEntryStats();
    await showModalBottomSheet<void>(
      context: context, isScrollControlled: true, useSafeArea: true,
      backgroundColor: ZamerColors.surface, showDragHandle: true,
      builder: (_) => _SideEntry(stats: stats,
        inside: _insideChain, initialAngle: bearing ?? _lastWallAngleDegrees, hint: hint,
        segment: () => _wallChainSegments,
        remaining: () => _closingDistance,
        finished: () => _wallStartNodeId == null,
        submit: _submitSide,
      ),
    );
    stats.clock.stop();
    if (mounted && stats.enabled) {
      final summary = stats.summary;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(summary), duration: const Duration(seconds: 8),
        action: SnackBarAction(label: 'Копировать', onPressed: () {
          Clipboard.setData(ClipboardData(text: summary));
        }),
      ));
    }
  }

  ({PlanWall wall, WallOpening opening, double positionMm})?
      _openingNear(Offset canvasPoint) {
    final radius = (widget.nativeKitV2 && widget.planTool == MeasurePlanTool.select ? 8 : 28) / _scale;
    ({PlanWall wall, WallOpening opening, double positionMm})? best;
    var bestDistance = double.infinity;
    for (final wall in floor.walls) {
      if (wall.isCurved || !_visibleLayers.contains(
          wall.demolition ? ProjectLayer.demolition : wall.projectLayer)) continue;
      final a = floor.nodeById(wall.startNodeId);
      final b = floor.nodeById(wall.endNodeId);
      if (a == null || b == null) continue;
      final first = _toCanvas(a), last = _toCanvas(b);
      final v = last - first;
      final lengthPx = v.distance;
      if (lengthPx < 1) continue;
      final unit = v / lengthPx;
      final projectedPx = (canvasPoint - first).dx * unit.dx +
          (canvasPoint - first).dy * unit.dy;
      final normalDistance = (canvasPoint - (first + unit * projectedPx)).distance;
      final positionMm = projectedPx / _mmToPx;
      for (final opening in wall.openings) {
        final across = math.max(
          opening.offsetFromStartMm - positionMm,
          positionMm - (opening.offsetFromStartMm + opening.widthMm),
        );
        final extraAlong = math.max(0.0, across) * _mmToPx;
        final distance = math.sqrt(
          normalDistance * normalDistance + extraAlong * extraAlong,
        );
        if (distance <= math.max(radius, wall.thicknessMm * _mmToPx / 2) &&
            distance < bestDistance) {
          best = (wall: wall, opening: opening, positionMm: positionMm);
          bestDistance = distance;
        }
      }
    }
    return best;
  }

  bool _openingValid(PlanWall wall, WallOpening opening,
      double offset, double width) {
    final length = floor.wallLengthMm(wall);
    if (!offset.isFinite || !width.isFinite || width < 350 ||
        offset < 80 || offset + width > length - 80) return false;
    for (final other in wall.openings) {
      if (other.id == opening.id) continue;
      if (offset < other.offsetFromStartMm + other.widthMm + 30 &&
          offset + width + 30 > other.offsetFromStartMm) return false;
    }
    return true;
  }

  void _openingDragStart(DragStartDetails details) {
    final hit = _openingNear(details.localPosition);
    _dragOpeningWallId = hit?.wall.id;
    _dragOpeningId = hit?.opening.id;
    _openingGrabOffsetMm = hit == null
        ? 0 : hit.opening.offsetFromStartMm - hit.positionMm;
    _openingDragDirty = false;
    _openingSnapHint = null;
    if (hit != null) setState(() {
      _selectedWallId = hit.wall.id;
      _selectedOpeningWallId = hit.wall.id;
      _selectedOpeningId = hit.opening.id;
    });
  }

  void _openingDragUpdate(DragUpdateDetails details) {
    final wallId = _dragOpeningWallId, openingId = _dragOpeningId;
    if (wallId == null || openingId == null) return;
    final wall = floor.wallById(wallId);
    if (wall == null) return;
    final a = floor.nodeById(wall.startNodeId);
    final b = floor.nodeById(wall.endNodeId);
    if (a == null || b == null) return;
    final opening = wall.openings.where((o) => o.id == openingId).firstOrNull;
    if (opening == null) return;
    final start = _toCanvas(a), end = _toCanvas(b);
    final v = end - start;
    if (v.distance < 1) return;
    final touch = details.localPosition - start;
    final position = (touch.dx * v.dx + touch.dy * v.dy) /
        v.distance / _mmToPx;
    final raw = position + _openingGrabOffsetMm;
    final snap = _snapping ? OpeningAlignmentService.snap(
      floor, wall, desiredOffsetMm: raw, openingWidthMm: opening.widthMm,
      toleranceMm: 15 / (_mmToPx * _scale),
    ) : null;
    final chosen = snap != null && _openingValid(wall, opening,
        snap.offsetMm, opening.widthMm) ? snap : null;
    final wanted = (chosen?.offsetMm ?? raw).roundToDouble();
    if (!_openingValid(wall, opening, wanted, opening.widthMm)) return;
    _openingSnapHint = chosen?.label;
    if ((opening.offsetFromStartMm - wanted).abs() < .5) return;
    opening.offsetFromStartMm = wanted;
    _openingDragDirty = true;
    setState(() {});
  }

  void _openingDragEnd(DragEndDetails details) {
    final changed = _openingDragDirty;
    _dragOpeningWallId = null;
    _dragOpeningId = null;
    _openingDragDirty = false;
    setState(() => _openingSnapHint = null);
    if (changed) unawaited(_changed());
  }

  DoorConstruction _modelKind(String id) => switch (id) {
    'zm_d02' => DoorConstruction.concealed,
    'zm_d03' => DoorConstruction.pocket,
    'zm_d04' => DoorConstruction.pair,
    'zm_d07' => DoorConstruction.passage,
    _ => DoorConstruction.single,
  };

  int _modelPanes(String id) => switch (id) {
    'zm_w01-3' || 'zm_w02' => 3,
    'zm_w03' => 1,
    _ => 2,
  };

  Future<String?> _pickOpeningModel(BuildContext ctx, OpeningType type, String current) {
    final models = ObjectCatalog.openings(type);
    final door = type == OpeningType.door;
    return Navigator.of(ctx).push<String>(MaterialPageRoute<String>(
      builder: (sheet) => Scaffold(
        appBar: AppBar(title: Text(door ? 'Двери и перегородки' : 'Окна и балконные блоки')),
        body: SafeArea(child: Column(children: [
          ListTile(
            leading: Icon(door ? Icons.door_front_door_outlined : Icons.window_outlined),
            title: Text(door ? 'Стандартная дверь' : 'Стандартное окно'),
            trailing: current.isEmpty ? const Icon(Icons.check_circle_outline) : null,
            onTap: () => Navigator.pop(sheet, ''),
          ),
          Expanded(child: GridView.builder(
            padding: const EdgeInsets.fromLTRB(12,0,12,16),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2, mainAxisSpacing: 10, crossAxisSpacing: 10, mainAxisExtent: 195),
            itemCount: models.length,
            itemBuilder: (_, index) {
              final m = models[index];
              final width = m.id == 'zm_d03' ? 1000 : m.widthMm.round();
              return Material(
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15),
                  side: BorderSide(color: current == m.id ? ZamerColors.accent : ZamerColors.outlineSoft)),
                child: InkWell(onTap: () => Navigator.pop(sheet,m.id),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Image.asset('assets/zamer157/thumb/${m.id}.webp',height:117,fit:BoxFit.contain),
                    Padding(padding: const EdgeInsets.fromLTRB(9,6,9,0),
                      child: Text(m.name, maxLines:2,overflow:TextOverflow.ellipsis,
                        style:const TextStyle(fontSize:13,fontWeight:FontWeight.w600))),
                    const Spacer(),
                    Padding(padding:const EdgeInsets.fromLTRB(9,0,9,8),
                      child:Text('$width × ${m.heightMm.round()} мм',style:const TextStyle(fontSize:12))),
                  ])),
              );
            },
          )),
        ])),
      ),
    ));
  }

  Future<void> _editOpening(PlanWall wall, WallOpening opening) async {
    final positionController = TextEditingController(
        text: opening.offsetFromStartMm.round().toString());
    var widthText = opening.widthMm.round().toString();
    var heightText = opening.heightMm.round().toString();
    var sillText = opening.sillHeightMm.round().toString();
    var swing = opening.doorSwing;
    var kind=opening.construction;
    var panes=opening.panes;
    var modelId=ObjectCatalog.fitsOpening(opening.openingModelId,opening.type)
        ? opening.openingModelId : '';

    void alignTo(String target, BuildContext sheetContext) {
      final width = double.tryParse(widthText.replaceAll(',', '.'));
      final requested = double.tryParse(
          positionController.text.replaceAll(',', '.'));
      if (width == null || requested == null || width <= 0) return;
      final candidates = OpeningAlignmentService.targets(
        floor, wall, desiredOffsetMm: requested,
        openingWidthMm: width,
        toleranceMm: floor.wallLengthMm(wall),
      ).where((p) => p.label == target &&
          _openingValid(wall, opening, p.offsetMm, width)).toList();
      if (candidates.isEmpty) {
        ScaffoldMessenger.of(sheetContext).showSnackBar(SnackBar(
          duration: const Duration(milliseconds: 1200),
          content: Text('Нет доступной привязки: $target'),
        ));
        return;
      }
      candidates.sort((a, b) =>
        (a.offsetMm - requested).abs().compareTo(
            (b.offsetMm - requested).abs()));
      positionController.text = candidates.first.offsetMm.round().toString();
      positionController.selection = TextSelection.collapsed(
          offset: positionController.text.length);
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, update) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              16, 4, 16,
              MediaQuery.viewInsetsOf(sheetContext).bottom + 16,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(opening.type == OpeningType.door
                      ? 'Редактирование двери' : 'Редактирование окна',
                    style: Theme.of(sheetContext).textTheme.titleMedium),
                  ElementAttachments(floor, 'opening:${opening.id}',
                    opening.type==OpeningType.door?'Дверь':'Окно', widget.onChanged),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: modelId.isEmpty ? const Icon(Icons.grid_view_rounded) :
                      Image.asset('assets/zamer157/thumb/$modelId.webp',width:54),
                    title: Text(modelId.isEmpty ? 'Каталог проёмов' : ObjectCatalog.byId(modelId).name),
                    subtitle: const Text('Выбрать модель под размеры проёма'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () async {
                      final id=await _pickOpeningModel(sheetContext,opening.type,modelId);
                      if (id==null || !sheetContext.mounted) return;
                      update((){
                        modelId=id;
                        kind=_modelKind(id);
                        panes=id.isEmpty?0:_modelPanes(id);
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: positionController,
                    keyboardType: const TextInputType.numberWithOptions(
                      signed: false, decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'От начала стены, мм'),
                  ),
                  Wrap(
                    spacing: 5, runSpacing: 0,
                    children: [
                      ActionChip(
                        label: const Text('Центр стены'),
                        onPressed: () => alignTo(
                            'Центр стены', sheetContext),
                      ),
                      ActionChip(
                        label: const Text('Центр участка'),
                        onPressed: () => alignTo(
                            'Центр участка стены', sheetContext),
                      ),
                      ActionChip(
                        label: const Text('По оси двери'),
                        onPressed: () => alignTo(
                            'По оси двери напротив', sheetContext),
                      ),
                    ],
                  ),
                  TextFormField(
                    initialValue: widthText,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Ширина, мм'),
                    onChanged: (v) => widthText = v,
                  ),
                  TextFormField(
                    initialValue: heightText,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Высота, мм'),
                    onChanged: (v) => heightText = v,
                  ),
                  if (opening.type == OpeningType.window)
                    TextFormField(
                      initialValue: sillText,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Высота подоконника, мм'),
                      onChanged: (v) => sillText = v,
                    ),
                  if(modelId.isEmpty && opening.type==OpeningType.window)
                    DropdownButtonFormField<int>(initialValue:panes,decoration:const InputDecoration(labelText:'Створки'),
                      items:[for(int n=0;n<=4;n++)DropdownMenuItem(value:n,child:Text(n==0?'По ширине':'$n'))],
                      onChanged:(v)=>update(()=>panes=v!))
                  else if (modelId.isEmpty)
                    DropdownButtonFormField<DoorConstruction>(initialValue:kind,decoration:const InputDecoration(labelText:'Конструкция'),
                      items:[for(final k in DoorConstruction.values)DropdownMenuItem(value:k,child:Text(const ['Распашная','Двустворчатая','Раздвижная','Пенал','Скрытая','Без двери','Арочный проём'][k.index]))],
                      onChanged:(v)=>update(()=>kind=v!)),
                  if (opening.type == OpeningType.door && kind!=DoorConstruction.passage&&kind!=DoorConstruction.arch)
                    DropdownButtonFormField<DoorSwing>(
                      initialValue: swing,
                      decoration: const InputDecoration(
                        labelText: 'Петли и направление открывания'),
                      items: const [
                        DropdownMenuItem(value: DoorSwing.leftIn,
                          child: Text('Петли слева · внутрь')),
                        DropdownMenuItem(value: DoorSwing.rightIn,
                          child: Text('Петли справа · внутрь')),
                        DropdownMenuItem(value: DoorSwing.leftOut,
                          child: Text('Петли слева · наружу')),
                        DropdownMenuItem(value: DoorSwing.rightOut,
                          child: Text('Петли справа · наружу')),
                      ],
                      onChanged: (v) {
                        if (v != null) update(() => swing = v);
                      },
                    ),
                  const SizedBox(height: 14),
                  Row(children: [
                    TextButton.icon(
                      onPressed: () async {
                        wall.openings.removeWhere((o) => o.id == opening.id);
                        Navigator.pop(sheetContext);
                        await _changed();
                      },
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Удалить'),
                    ),
                    const Spacer(),
                    FilledButton(
                      onPressed: () async {
                        final position = double.tryParse(
                          positionController.text.replaceAll(',', '.'));
                        final width = double.tryParse(
                          widthText.replaceAll(',', '.'));
                        final height = double.tryParse(
                          heightText.replaceAll(',', '.'));
                        final sill = double.tryParse(
                          sillText.replaceAll(',', '.'));
                        if (position == null || width == null || height == null ||
                            sill == null || ![height,width,position,sill].every((v)=>v.isFinite) ||
                            height+(opening.type==OpeningType.window?sill:0)>(wall.heightOverrideMm??floor.defaultHeightMm) || height < 300 || height > 5000 ||
                            sill < 0 || sill > 3000 ||
                            !_openingValid(wall, opening, position, width)) {
                          ScaffoldMessenger.of(sheetContext).showSnackBar(
                            const SnackBar(content: Text(
                              'Проверьте размеры и расстояния до других проёмов')),
                          );
                          return;
                        }
                        opening.offsetFromStartMm = position;
                        opening.widthMm = width;
                        opening.heightMm = height;
                        opening.sillHeightMm = sill;
                        opening.doorSwing = swing;
                        opening.openingModelId=modelId;
                        opening.construction=kind;
                        opening.panes=panes;
                        Navigator.pop(sheetContext);
                        await _changed();
                      },
                      child: const Text('Сохранить'),
                    ),
                  ]),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    positionController.dispose();
  }

  Future<void> _addOpening(Offset p, {bool chooseType = false}) async {
    final wall = _wallNear(p);
    if (wall == null) return;
    var kind = widget.preferredOpeningType ?? OpeningType.door;
    if (chooseType) {
      final selected = await showModalBottomSheet<OpeningType>(
        context: context,
        showDragHandle: true,
        builder: (sheetContext) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.door_front_door_outlined),
                title: const Text('Дверной проём'),
                onTap: () => Navigator.pop(sheetContext, OpeningType.door),
              ),
              ListTile(
                leading: const Icon(Icons.window_outlined),
                title: const Text('Оконный проём'),
                onTap: () => Navigator.pop(sheetContext, OpeningType.window),
              ),
            ],
          ),
        ),
      );
      if (selected == null || !mounted) return;
      kind = selected;
    }
    final id = await _pickOpeningModel(context,kind,'');
    if (id == null || !mounted) return;
    final model = id.isEmpty ? null : ObjectCatalog.byId(id);
    final length = floor.wallLengthMm(wall);
    final width = id == 'zm_d03' ? 1000.0 : model?.widthMm ??
        math.min(kind == OpeningType.door ? 900.0 : 1200.0, math.max(600.0, length * .32));
    final height = model?.heightMm ?? (kind == OpeningType.door ? 2100.0 : 1300.0);
    final wallHeight=wall.heightOverrideMm ?? floor.defaultHeightMm;
    if (length <= width + 160 || height > wallHeight) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Мало места. Можно выбрать модель в свойствах проёма с другими размерами.')));
      return;
    }
    final elevated = kind==OpeningType.window && !const {'zm_w02','zm_w04','zm_w05'}.contains(id);
    final a = floor.nodeById(wall.startNodeId);
    final b = floor.nodeById(wall.endNodeId);
    if (a == null || b == null) return;
    final v = _toCanvas(b) - _toCanvas(a);
    final touch = p - _toCanvas(a);
    final atMm = (touch.dx * v.dx + touch.dy * v.dy) /
        v.distance / _mmToPx;
    final candidate = WallOpening(
        id: 'o-${DateTime.now().microsecondsSinceEpoch}',
        type: kind,
        widthMm: width,
        heightMm: height, openingModelId: id,
        construction: _modelKind(id), panes: kind == OpeningType.window && id.isNotEmpty ? _modelPanes(id) : 0,
        sillHeightMm: elevated ? math.min(900.0,wallHeight-height) : 0,
        offsetFromStartMm: (length - width) / 2,
        doorSwing: DoorSwing.leftIn,
      );
    final rawOffset = (atMm - width / 2)
        .clamp(80.0, length - width - 80.0).toDouble();
    final snap = _snapping ? OpeningAlignmentService.snap(
      floor, wall, desiredOffsetMm: rawOffset, openingWidthMm: width,
      toleranceMm: 17 / (_mmToPx * _scale),
    ) : null;
    candidate.offsetFromStartMm = snap?.offsetMm ?? rawOffset;
    _openingSnapHint = snap?.label;
    if (!_openingValid(wall, candidate, candidate.offsetFromStartMm, width)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Здесь проём пересекается с другим проёмом.'),
      ));
      return;
    }
    wall.openings.add(candidate);
    setState(() {
      _selectedWallId = wall.id;
      _selectedOpeningWallId = wall.id;
      _selectedOpeningId = candidate.id;
    });
    await _changed();
  }

  Future<void> _toggleDemolition(Offset p) async {
    final wall = _wallNear(p);
    if (wall == null) return;
    if (wall.demolition || wall.projectLayer == ProjectLayer.demolition) {
      wall.demolition = false;
      wall.projectLayer = ProjectLayer.existing;
    } else {
      wall.demolition = true;
      wall.projectLayer = ProjectLayer.demolition;
    }
    setState(() => _selectedWallId = wall.id);
    await _changed();
  }

  Future<void> _createArc(Offset p) async {
    if (_wallStartNodeId == null) {
      final start = GeometryService.ensureAnchor(floor, _toMm(p));
      setState(() => _wallStartNodeId = start.id);
      await _changed();
      return;
    }
    final start = floor.nodeById(_wallStartNodeId!);
    if (start == null) return;
    final point = _snapDrawTarget(start, _toMm(p)).point;
    final chord = math.sqrt(math.pow(point.x - start.xMm, 2) +
        math.pow(point.y - start.yMm, 2));
    if (chord < 100) return;

    final sagitta = TextEditingController(text: '400');
    final height = await showDialog<double>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Радиусная стена'),
        content: TextField(
          controller: sagitta,
          keyboardType: const TextInputType.numberWithOptions(
            signed: true, decimal: true),
          decoration: const InputDecoration(
            labelText: 'Стрела дуги ±h', suffixText: 'мм',
            helperText: 'Знак задаёт сторону изгиба',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Отмена')),
          FilledButton(
            onPressed: () {
              final h = double.tryParse(sagitta.text.replaceAll(',', '.'));
              if (h == null || !h.isFinite || h.abs() < 1 ||
                  h.abs() > chord * 2) return;
              Navigator.pop(dialogContext, h);
            },
            child: const Text('Построить'),
          ),
        ],
      ),
    );
    sagitta.dispose();
    if (height == null || !mounted) return;
    final existing = floor.walls.map((w) => w.id).toSet();
    final end = GeometryService.addArcWallFromNode(
      floor,
      startNodeId: start.id,
      endPoint: point,
      sagittaMm: height,
      type: WallType.partition,
      thicknessMm: 100,
      material: WallMaterial.drywall,
    );
    for (final wall in floor.walls.where((w) => !existing.contains(w.id))) {
      wall.projectLayer = _drawingLayer;
      wall.demolition = _drawingLayer == ProjectLayer.demolition;
    }
    setState(() => _wallStartNodeId = end.id);
    await _changed();
  }

  void _nodeDragStart(DragStartDetails details) {
    if (widget.planTool != MeasurePlanTool.nodes ||
        _pinchInProgress || _activeCanvasPointers.length > 1) return;
    final node = _nodeNear(details.localPosition);
    if (node == null) return;
    final finger = _toMm(details.localPosition);
    setState(() {
      _selectedNodeId = node.id;
      _dragNodeId = node.id;
      _nodeDragStartFloor = FloorPlan.fromJson(floor.toJson());
      _nodeDragAffected.clear();
      _nodeDragInvalid = null;
      _nodeDragChanged = false;
      _dragSnap = null;
      _fingerNodeOffsetMm = math.Point<double>(
        node.xMm - finger.x, node.yMm - finger.y,
      );
    });
  }

  void _nodeDragUpdate(DragUpdateDetails details) {
    if (_pinchInProgress || _activeCanvasPointers.length > 1) return;
    final id = _dragNodeId;
    final base = _nodeDragStartFloor;
    if (widget.planTool != MeasurePlanTool.nodes ||
        id == null || base == null) return;
    final finger = _toMm(details.localPosition);
    final raw = finger + _fingerNodeOffsetMm;
    final radiusMm = 16 / (_mmToPx * _scale);
    // Snap against the frozen drag-start floor. Moving linked walls during a
    // gesture must not cause capture targets to chase the moving finger.
    final snap = GeometryService.snapMoveTarget(
      base,
      movingNodeId: id,
      raw: raw,
      enabled: _snapping,
      nodeThresholdMm: radiusMm,
      wallThresholdMm: radiusMm * 0.75,
      guideThresholdMm: radiusMm * 0.6,
      previousSnap: _dragSnap,
      releaseThresholdMm: radiusMm * 1.5,
    );
    final preview = NodeMoveConstraintService.evaluate(
      base, nodeId: id, destination: snap.point,
    );
    if (!preview.isValid) {
      // Keep the last valid geometry, not a diagonal triangle accidentally
      // introduced into a previously orthogonal room.
      setState(() => _nodeDragInvalid = preview.message);
      return;
    }
    NodeMoveConstraintService.apply(floor, preview);
    setState(() {
      _dragSnap = snap;
      _nodeDragAffected = preview.movedNodeIds;
      _nodeDragChanged = preview.movedNodeIds.isNotEmpty;
      _nodeDragInvalid = null;
    });
  }

  Future<void> _nodeDragEnd(DragEndDetails details) async {
    final id = _dragNodeId;
    if (id == null) return;
    final changed = _nodeDragChanged;
    final snap = _dragSnap;
    final affected = Set<String>.of(_nodeDragAffected);
    final rejected = _nodeDragInvalid;
    // Preserve the *original* topology for rollback if a target host wall
    // rejects splitting (for example when it would bisect a door opening).
    final beforeDrag = _nodeDragStartFloor;
    setState(() {
      _dragNodeId = null;
      _nodeDragStartFloor = null;
      _nodeDragAffected.clear();
      _dragSnap = null;
      _nodeDragInvalid = null;
      _nodeDragChanged = false;
    });
    if (rejected != null) {
      // The pointer was released in a prohibited position. Do not silently
      // commit the last valid intermediate position from the same gesture:
      // restore the whole edit so the user's room cannot unexpectedly shift.
      if (beforeDrag != null) floor.restoreFrom(beforeDrag);
      _selectedNodeId = id;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          duration: const Duration(milliseconds: 2200),
          content: Text('Перемещение отменено: $rejected'),
        ));
        setState(() {});
      }
      return;
    }
    if (!changed) return;

    // Only a solitary free endpoint may merge/split other topology nodes.
    // A constrained grid shift has already moved all linked wall axes and
    // must not additionally perform destructive merge operations.
    if (affected.length <= 1 && snap != null) {
      try {
        final moved = GeometryService.finalizeNodeMove(
          floor, movingNodeId: id, snap: snap,
        );
        _selectedNodeId = moved?.id;
      } on StateError catch (error) {
        // A failed join must never leave a moved free endpoint in front of an
        // unsplit wall. Otherwise it looks closed while topology stays open.
        if (beforeDrag != null) floor.restoreFrom(beforeDrag);
        _selectedNodeId = id;
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            duration: const Duration(milliseconds: 2500),
            content: Text('Стык отменён: ${error.message}'),
          ));
          setState(() {});
        }
        return;
      }
    } else {
      _selectedNodeId = id;
    }
    await _changed();
  }

  void _nodeDragCancel() {
    final base = _nodeDragStartFloor;
    if (base != null) floor.restoreFrom(base);
    setState(() {
      _dragNodeId = null;
      _nodeDragStartFloor = null;
      _nodeDragAffected.clear();
      _dragSnap = null;
      _nodeDragInvalid = null;
      _nodeDragChanged = false;
    });
  }

  Future<void> _editSelectedNode() async {
    final id = _selectedNodeId;
    if (id == null) return;
    final node = floor.nodeById(id);
    if (node == null) return;
    final x = TextEditingController(text: node.xMm.round().toString());
    final y = TextEditingController(text: node.yMm.round().toString());
    final result = await showModalBottomSheet<math.Point<double>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => Padding(
        padding: EdgeInsets.fromLTRB(16, 4, 16,
          20 + MediaQuery.viewInsetsOf(sheet).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Точные координаты узла'),
            ElementAttachments(floor, 'node:$id', 'Узел стены', widget.onChanged),
            TextField(controller: x,
              keyboardType: const TextInputType.numberWithOptions(signed: true, decimal: true),
              decoration: const InputDecoration(labelText: 'X', suffixText: 'мм')),
            TextField(controller: y,
              keyboardType: const TextInputType.numberWithOptions(signed: true, decimal: true),
              decoration: const InputDecoration(labelText: 'Y', suffixText: 'мм')),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () {
                final px = double.tryParse(x.text.replaceAll(',', '.'));
                final py = double.tryParse(y.text.replaceAll(',', '.'));
                if (px == null || py == null || !px.isFinite || !py.isFinite ||
                    px.abs() > 100000 || py.abs() > 100000) return;
                Navigator.pop(sheet, math.Point<double>(px, py));
              },
              child: const Text('Применить'),
            ),
          ],
        ),
      ),
    );
    x.dispose();
    y.dispose();
    if (result == null || !mounted) return;
    final preview = NodeMoveConstraintService.evaluate(
      floor, nodeId: id, destination: result,
    );
    if (!preview.isValid) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(preview.message ?? 'Недопустимая геометрия стен'),
      ));
      return;
    }
    NodeMoveConstraintService.apply(floor, preview);
    setState(() => _selectedNodeId = id);
    await _changed();
  }

  Future<void> _resizeSelectedWall({String? faceKey, bool axis = false}) async {
    final wall = _selectedWall;
    if (wall == null) return;
    final options = MeasureSpan.choices(floor,wall);
    var span = axis ? options.last :
      options.where((o) => o.faceKey == (faceKey ?? _selectedRoomFaceKey) && o.faceKey != null).firstOrNull ?? options.first;
    var keepA = true;
    String initial() => span.mm.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
    var lengthText = initial();
    final preview = await showModalBottomSheet<FloorPlan>(
      context: context, isScrollControlled: true, showDragHandle: true, useSafeArea: true,
      backgroundColor: ZamerColors.surface,
      builder: (sheet) => SafeArea(top: false, child: StatefulBuilder(
        builder: (_, refresh) {
          final mm = double.tryParse(lengthText.trim().replaceAll(',', '.')) ?? double.nan;
          final a = floor.nodeById(span.a)!, b = floor.nodeById(span.b)!;
          final horizontal = (a.xMm-b.xMm).abs() > (a.yMm-b.yMm).abs();
          final first = horizontal ? a.xMm < b.xMm : a.yMm < b.yMm;
          String position(bool isA) => horizontal
            ? (isA == first ? 'слева' : 'справа')
            : (isA == first ? 'сверху' : 'снизу');
          final current = ResizePreview.build(floor,span,mm,keepA);
          final other = current.valid ? null : ResizePreview.build(floor,span,mm,!keepA);
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.viewInsetsOf(sheet).bottom + 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              DropdownButton<MeasureSpan>(
                value: span, isExpanded: true,
                items: [for (final option in options) DropdownMenuItem(value: option,
                  child: Text('${option.label} · ${option.mm.round()} мм', overflow: TextOverflow.ellipsis))],
                onChanged: (value) => refresh(() {
                  if (value != null) { span = value; lengthText = initial(); }
                }),
              ),
              const SizedBox(height: 8),
              KeyedSubtree(key: ObjectKey(span), child: TextFormField(
                key: const ValueKey('existing-wall-length-mm'),
                initialValue: lengthText, autofocus: true,
                onChanged: (value) => refresh(() => lengthText = value),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Новая длина', suffixText: 'мм'),
              )),
              const SizedBox(height: 12),
              const Text('Закрепить угол'),
              Wrap(spacing: 8, children: [
                ChoiceChip(key: const ValueKey('wall-resize-fix-start'),
                  label: Text('А · ${position(true)}'), selected: keepA,
                  onSelected: (_) => refresh(() => keepA = true)),
                ChoiceChip(key: const ValueKey('wall-resize-fix-end'),
                  label: Text('Б · ${position(false)}'), selected: !keepA,
                  onSelected: (_) => refresh(() => keepA = false)),
              ]),
              Text(current.message, key: const ValueKey('wall-resize-preview')),
              if (other != null && other.valid)
                TextButton(onPressed: () => refresh(() => keepA = !keepA),
                  child: Text('Закрепить ${keepA ? "Б" : "А"} · ${other.message}'))
              else if (other != null && other.message != current.message)
                Text('При фиксации ${keepA ? "Б" : "А"} — ${other.message}'),
              const SizedBox(height: 10),
              FilledButton(key: const ValueKey('existing-wall-length-apply'),
                onPressed: !current.valid ? null : () => Navigator.pop(sheet,current.floor),
                child: const Text('Применить размер')),
            ]));
        },
      )),
    );
    if (!mounted || preview == null) return;
    floor.restoreFrom(preview);
    await _changed();
  }

  Future<void> _shiftSelectedWall() async {
    final wall = _selectedWall;
    if (wall == null) return;
    var offsetText = '0';
    final offset = await showModalBottomSheet<double>(
      context: context,
      backgroundColor: ZamerColors.surface,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        top: false,
        child: AnimatedPadding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(sheet).bottom,
          ),
          duration: const Duration(milliseconds: 150),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Сдвинуть стену параллельно'),
                TextFormField(
                  initialValue: offsetText,
                  onChanged: (value) => offsetText = value,
                  keyboardType: const TextInputType.numberWithOptions(
                    signed: true, decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Смещение по X / Y',
                    suffixText: 'мм',
                    helperText: 'Вертикальная стена: X; горизонтальная: Y',
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () {
                    final mm = double.tryParse(
                      offsetText.trim().replaceAll(',', '.'),
                    );
                    if (mm == null || !mm.isFinite) {
                      ScaffoldMessenger.of(sheet).showSnackBar(
                        const SnackBar(content: Text('Укажите смещение в мм')),
                      );
                      return;
                    }
                    Navigator.pop(sheet, mm);
                  },
                  child: const Text('Переместить'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (offset == null || offset == 0 || !mounted) return;
    final result = OrthogonalWallEditService.move(
      floor, wallId: wall.id, offsetMm: offset,
    );
    if (!result.isValid) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.message)),
      );
      return;
    }
    await _changed();
  }

  ({math.Point<double> point, String nodeId})?
      _nearestRoomInteriorCorner(Offset canvasPoint) {
    final raw = _toMm(canvasPoint);
    final pixelToleranceMm = 18 / (_mmToPx * _scale);
    var best = pixelToleranceMm;
    ({math.Point<double> point, String nodeId})? result;
    for (final face in _faces) {
      if (face.edges.any(
        (edge) => floor.wallById(edge.wallId)?.isCurved != false,
      )) continue;
      // The real corners exclude intermediate collinear vertices introduced
      // when a host wall was split at a T-junction.
      for (final dimension in RoomInteriorDimensionsService.forFace(face)) {
        final i = dimension.startEdgeIndex;
        if (i >= face.nodeIds.length) continue;
        final candidate = dimension.start;
        final d = WallDrawingService.distance(raw, candidate);
        if (d >= best) continue;
        best = d;
        result = (point: candidate, nodeId: face.nodeIds[i]);
      }
    }
    return result;
  }

  Future<void> _addDimension(Offset p) async {
    if (_measureRoomInterior) {
      final corner = _nearestRoomInteriorCorner(p);
      if (corner == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text(
              'Нажмите на внутренний угол замкнутого помещения',
            )),
          );
        }
        return;
      }
      final from = _dimensionStartInterior;
      final nodeId = _dimensionStartInteriorNodeId;
      if (from == null || nodeId == null) {
        setState(() {
          _dimensionStartInterior = corner.point;
          _dimensionStartInteriorNodeId = corner.nodeId;
        });
        return;
      }
      if (nodeId == corner.nodeId) return;
      final length = WallDrawingService.distance(from, corner.point);
      if (length < 1) return;
      final measure = ControlMeasure(
        id: 'm-${DateTime.now().microsecondsSinceEpoch}',
        startNodeId: nodeId,
        endNodeId: corner.nodeId,
        startXMm: from.x,
        startYMm: from.y,
        endXMm: corner.point.x,
        endYMm: corner.point.y,
        measuredMm: length,
        label: 'Внутренний размер',
      );
      floor.measures.add(measure);
      floor.dimensionRecords['control:${measure.id}'] = DimensionRecord(
        valueMm: length,
        source: DimensionSource.calculated,
        author: 'Замер',
        recordedAt: DateTime.now(),
      );
      setState(() {
        _dimensionStartInterior = null;
        _dimensionStartInteriorNodeId = null;
      });
      await _changed();
      return;
    }

    // Axial measurements remain available intentionally for structural
    // checks; they are not silently treated as actual room dimensions.
    final node = _nodeNear(p);
    if (node == null) return;
    if (_dimensionStartNodeId == null) {
      setState(() => _dimensionStartNodeId = node.id);
      return;
    }
    final start = floor.nodeById(_dimensionStartNodeId!);
    if (start == null || start.id == node.id) return;
    final value = GeometryService.distance(start, node);
    final measure = ControlMeasure(
      id: 'm-${DateTime.now().microsecondsSinceEpoch}',
      startNodeId: start.id,
      endNodeId: node.id,
      measuredMm: value,
      label: 'По осям',
    );
    floor.measures.add(measure);
    floor.dimensionRecords['control:${measure.id}'] = DimensionRecord(
      valueMm: value,
      source: DimensionSource.calculated,
      author: 'Замер',
      recordedAt: DateTime.now(),
    );
    setState(() => _dimensionStartNodeId = null);
    await _changed();
  }

  Future<void> _editNotes() async {
    final controller = TextEditingController(text: floor.notes);
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Текст на плане'),
        content: TextField(controller: controller, minLines: 3, maxLines: 6),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value == null) return;
    floor.notes = value;
    await _changed();
  }

  /// Visibility is view state only: toggling a category never mutates a
  /// PlanWall, PlanObject, ElectricalPoint or saved project material.
  Future<void> _layersSheet() async {
    final draftConstruction = Set<ProjectLayer>.of(_visibleLayers);
    final draftCategories = Set<PlanDisplayLayer>.of(_visibleCategories);
    final draftCollisions = Set<PlanCollisionKind>.of(_collisionKinds);
    final marks = PlanCollisionService.inspect(floor);
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: ZamerColors.surface,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheet) {
          void toggle<T>(Set<T> target, T value, bool enabled) {
            setSheet(() {
              if (enabled) {
                target.add(value);
              } else {
                target.remove(value);
              }
            });
          }
          return SafeArea(
            child: SizedBox(
              height: MediaQuery.sizeOf(context).height * .77,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(children: [
                      const Icon(Icons.layers_outlined, size: 20),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text('Слои и коллизии',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                      ),
                      TextButton(
                        onPressed: () => setSheet(() {
                          draftConstruction
                            ..clear()
                            ..addAll(ProjectLayer.values);
                          draftCategories
                            ..clear()
                            ..addAll(PlanDisplayLayer.values)
                            ..remove(PlanDisplayLayer.axisDimensions)
                            ..remove(PlanDisplayLayer.dimensions);
                          draftCollisions
                            ..clear()
                            ..addAll(PlanCollisionKind.values);
                        }),
                        child: const Text('Сброс'),
                      ),
                    ]),
                  ),
                  Expanded(
                    child: ListView(
                      key: const ValueKey('plan-layers-list'),
                      children: [
                        const ListTile(
                          dense: true,
                          title: Text('Строительные слои',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text('Существующее, демонтаж и новая планировка'),
                        ),
                        for (final layer in ProjectLayer.values)
                          SwitchListTile.adaptive(
                            dense: true,
                            title: Text(layer.label),
                            value: draftConstruction.contains(layer),
                            onChanged: (enabled) =>
                              toggle(draftConstruction, layer, enabled),
                          ),
                        const Divider(height: 16),
                        const ListTile(
                          dense: true,
                          title: Text('Элементы плана',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text('Скрытые объекты не удаляются из проекта'),
                        ),
                        for (final layer in PlanDisplayLayer.values)
                          SwitchListTile.adaptive(
                            dense: true,
                            key: ValueKey('layer-${layer.name}'),
                            title: Text(layer.label),
                            value: draftCategories.contains(layer),
                            onChanged: (enabled) =>
                              toggle(draftCategories, layer, enabled),
                          ),
                        const Divider(height: 16),
                        ListTile(
                          dense: true,
                          title: const Text('Контроль коллизий',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text(
                            '${marks.length} обнаружено · цветные метки на плане',
                          ),
                        ),
                        for (final kind in PlanCollisionKind.values)
                          SwitchListTile.adaptive(
                            dense: true,
                            key: ValueKey('collision-${kind.name}'),
                            title: Text(kind.label),
                            subtitle: Text(
                              '${marks.where((issue) => issue.kind == kind).length} конфликтов',
                            ),
                            value: draftCollisions.contains(kind),
                            onChanged: (enabled) =>
                              toggle(draftCollisions, kind, enabled),
                          ),
                        const Padding(
                          padding: EdgeInsets.fromLTRB(16, 8, 16, 12),
                          child: Text(
                            'Сейчас проверяются 2D-пересечения стен и объектов, '
                            'а также свободный проход у двери. '
                            'Коллизии кабелей и труб с конструкциями '
                            'пока не рассчитываются.',
                            style: TextStyle(fontSize: 11,
                              color: ZamerColors.textSecondary),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: marks.isEmpty ? null : () {
                              Navigator.pop(sheetContext);
                              _collisionReport(marks);
                            },
                            icon: const Icon(Icons.fact_check_outlined, size: 18),
                            label: Text('Ошибки (${marks.length})'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton(
                            onPressed: () {
                              setState(() {
                                _visibleLayers
                                  ..clear()
                                  ..addAll(draftConstruction);
                                _visibleCategories
                                  ..clear()
                                  ..addAll(draftCategories);
                                // A filtered scene is unmounted. Its old ready
                                // flag must not hide CAD while it starts again.
                                if (!_layersSupportProjection) _projectionReady = null;
                                _collisionKinds
                                  ..clear()
                                  ..addAll(draftCollisions);
                                // Hidden walls/objects cannot remain selected.
                                if (!_visibleCategories.contains(
                                  PlanDisplayLayer.walls,
                                )) _selectedWallId = null;
                              });
                              Navigator.pop(sheetContext);
                            },
                            child: const Text('Применить'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _focusCollision(math.Point<double> position) {
    if (_viewport.isEmpty) return;
    final scale = math.max(1.0, PlanViewportSnapshot.canvasScale(_transform.value))
        .clamp(PlanViewportSnapshot.minCanvasScale, PlanViewportSnapshot.maxCanvasScale);
    final point = _origin +
        Offset(position.x * _mmToPx, position.y * _mmToPx);
    final center = Offset(_viewport.width / 2, _viewport.height / 2);
    _transform.value = Matrix4.identity()
      ..translate(center.dx - point.dx * scale, center.dy - point.dy * scale)
      ..scale(scale);
    setState(() {});
    _publishViewport();
  }

  Future<void> _collisionReport(List<PlanCollisionMark> marks) async {
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: ZamerColors.surface,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (reportContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(reportContext).height * .62,
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.fact_check_outlined),
                title: Text('Коллизии: ${marks.length}'),
                subtitle: const Text('Нажмите на ошибку, чтобы найти её на плане'),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: marks.length,
                  itemBuilder: (context, index) {
                    final mark = marks[index];
                    return ListTile(
                      leading: Icon(Icons.warning_amber_rounded,
                        color: mark.kind == PlanCollisionKind.doorClearance
                          ? const Color(0xFFF6B35B)
                          : const Color(0xFFEF5350)),
                      title: Text(mark.kind.label),
                      subtitle: Text(mark.description),
                      trailing: const Icon(Icons.my_location_outlined),
                      onTap: () {
                        Navigator.pop(reportContext);
                        setState(() => _collisionKinds.add(mark.kind));
                        _focusCollision(mark.position);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _editWall() async {
    final wall = _selectedWall;
    if (wall == null) return;
    var thicknessText = wall.thicknessMm.round().toString();
    var heightText =
        (wall.heightOverrideMm ?? floor.defaultHeightMm).round().toString();
    final properties = await showModalBottomSheet<(double, double)>(
      context: context,
      isScrollControlled: true,
      backgroundColor: ZamerColors.surface,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        top: false,
        child: AnimatedPadding(
          duration: const Duration(milliseconds: 150),
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(sheet).bottom,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Параметры стены',
                  style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                TextFormField(
                  initialValue: thicknessText,
                  onChanged: (value) => thicknessText = value,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Толщина', suffixText: 'мм',
                  ),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  initialValue: heightText,
                  onChanged: (value) => heightText = value,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Высота', suffixText: 'мм',
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () {
                      final thickness = double.tryParse(
                        thicknessText.trim().replaceAll(',', '.'),
                      );
                      final height = double.tryParse(
                        heightText.trim().replaceAll(',', '.'),
                      );
                      if (thickness == null || height == null ||
                          !thickness.isFinite || !height.isFinite ||
                          thickness <= 40 || thickness > 1500 ||
                          height <= 300 || height > 10000 || wall.openings.any((o)=>o.sillHeightMm+o.heightMm>height)) {
                        ScaffoldMessenger.of(sheet).showSnackBar(
                          const SnackBar(
                            content: Text('Проверьте толщину и высоту стены'),
                          ),
                        );
                        return;
                      }
                      Navigator.pop(sheet, (thickness, height));
                    },
                    child: const Text('Сохранить'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (properties == null || !mounted) return;
    wall.thicknessMm = properties.$1;
    wall.heightOverrideMm = properties.$2;
    await _changed();
  }

  Future<void> _deleteWall() async {
    final wall = _selectedWall;
    if (wall == null) return;
    GeometryService.removeWall(floor, wall.id);
    setState(
      () => _selectedWallId = floor.walls.isEmpty ? null : floor.walls.first.id,
    );
    await _changed();
  }

  void _selectTool(ZMeasureTool tool) {
    if (tool == ZMeasureTool.objects) {
      widget.onOpenObjects();
      return;
    }
    setState(() {
      _materialPickMode = false;
      _tool = tool;
      _wallStartNodeId = null;
      _wallChainFirstNodeId = null;
      _wallChainSegments = 0;
      _dimensionStartNodeId = null;
    });
  }

  bool get _drawingWall => <MeasurePlanTool>{
    MeasurePlanTool.exterior,
    MeasurePlanTool.partition,
    MeasurePlanTool.arc,
    MeasurePlanTool.precision,
  }.contains(widget.planTool);

  bool get _editingGeometry =>
      widget.planTool != MeasurePlanTool.overview &&
      widget.planTool != MeasurePlanTool.select;

  // Completely freeze the viewport (including pinch scaling) during wall
  // placement; navigation is explicitly enabled with the hand control.
  // This is safer than restoring the camera matrix in a gesture callback:
  // tap coordinates and snap capture stay consistent for the whole gesture.
  bool get _cameraGestureEnabled =>
      (!_drawingWall && widget.planTool != MeasurePlanTool.openings) ||
      _moveCameraInsteadOfDrawing;

  void _toggleCameraNavigation() {
    _stopEdgePan();
    setState(() {
      _moveCameraInsteadOfDrawing = !_moveCameraInsteadOfDrawing;
      _liveWallSnap = null;
      _lastWallSnapLabel = _moveCameraInsteadOfDrawing
          ? 'Навигация по плану' : null;
    });
  }

  Widget _compactEditingBar() {
    final hasStart = _wallStartNodeId != null;
    final nodesSelected = widget.planTool == MeasurePlanTool.nodes &&
        _selectedNodeId != null;
    return Container(
      height: 43,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      decoration: BoxDecoration(
        color: const Color(0xEE0C1B20),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: ZamerColors.outlineSoft),
      ),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  if (_drawingWall) ...[
                    if (_moveCameraInsteadOfDrawing)
                      const Text('Перемещение',
                        style: TextStyle(fontSize: 11,
                          color: ZamerColors.textSecondary)),
                    if(!_moveCameraInsteadOfDrawing && !hasStart)
                      TextButton.icon(icon:const Icon(Icons.crop_square,size:17),label:const Text('Комната'),
                        onPressed:()=>_precise(PlanEdit.room)),

                    if (!_moveCameraInsteadOfDrawing && hasStart &&
                        (widget.planTool == MeasurePlanTool.exterior ||
                         widget.planTool == MeasurePlanTool.partition))
                      TextButton.icon(
                        key: const ValueKey('wall-build-exact-length'),
                        onPressed: _enterWallLength,
                        icon: const Icon(Icons.straighten_outlined, size: 17),
                        label: Text(_insideChain ? 'По углам' : 'По осям'),
                      ),
                    if (hasStart && _wallChainSegments == 0 &&
                        floor.nodeDegree(_wallStartNodeId!) == 0)
                      IconButton(
                        tooltip: _insideChain ? 'Перейти на оси' : 'Измерять от угла до угла',
                        onPressed: () => setState(() => _insideChain = !_insideChain),
                        icon: const Icon(Icons.swap_horiz, size: 19),
                      ),
                    const SizedBox(width: 6),
                    PopupMenuButton<int>(
                      tooltip: 'Угловая привязка',
                      onSelected: (value) => setState(() => _angleSnapDegrees = value),
                      itemBuilder: (_) => [
                        PopupMenuItem(value: 90, child: Text('90°')),
                        for(final n in [45,30,15,5,1])PopupMenuItem(value:n,child:Text('$n°')),
                        PopupMenuItem(value: 0, child: Text('Свободно')),
                      ],
                      child: Padding(
                        padding: const EdgeInsets.all(5),
                        child: Text(_angleSnapDegrees == 0
                            ? 'Свободно' : '${_angleSnapDegrees}°',
                            style: const TextStyle(color: ZamerColors.accent,
                              fontWeight: FontWeight.w700)),
                      ),
                    ),
                    Tooltip(
                      message: 'Показать границы толщины строящейся стены',
                      child: InkWell(
                        key: const ValueKey('wall-live-face-guides'),
                        onTap: () => setState(() =>
                            _showLiveWallFaces = !_showLiveWallFaces),
                        child: Padding(
                          padding: const EdgeInsets.all(5),
                          child: Icon(
                            Icons.border_outer_rounded,
                            size: 18,
                            color: _showLiveWallFaces
                                ? ZamerColors.accent
                                : ZamerColors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                    PopupMenuButton<bool>(
                      tooltip: 'Привязка новой стены к оси или грани',
                      onSelected: (capture) => setState(() {
                        _captureWallFace = capture;
                        _liveWallSnap = null;
                      }),
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                          value: false,
                          child: Text('К оси существующей стены'),
                        ),
                        PopupMenuItem(
                          value: true,
                          child: Text('К грани → общий узел на оси'),
                        ),
                      ],
                      child: Padding(
                        padding: const EdgeInsets.all(5),
                        child: Text(
                          _captureWallFace ? 'Грани' : 'Оси',
                          style: const TextStyle(
                            color: ZamerColors.accent,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    PopupMenuButton<ProjectLayer>(
                      tooltip: 'Слой построения',
                      onSelected: (layer) => setState(() => _drawingLayer = layer),
                      itemBuilder: (_) => ProjectLayer.values.map(
                        (layer) => PopupMenuItem(
                          value: layer,
                          child: Text(layer.label),
                        ),
                      ).toList(),
                      child: const Padding(
                        padding: EdgeInsets.all(5),
                        child: Icon(Icons.layers_outlined, size: 18,
                          color: ZamerColors.textSecondary),
                      ),
                    ),
                    if (hasStart &&
                        _lastWallSnapLabel != null &&
                        _lastWallSnapLabel != 'Начало стены')
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: Text(_lastWallSnapLabel!,
                          style: const TextStyle(
                            fontSize: 10, color: ZamerColors.textSecondary)),
                      ),
                  ] else if (nodesSelected)
                    TextButton.icon(
                      onPressed: _editSelectedNode,
                      icon: const Icon(Icons.edit_location_alt_outlined, size: 17),
                      label: const Text('Координаты узла'),
                    )
                  else if (widget.planTool == MeasurePlanTool.dimensions)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _measureRoomInterior
                            ? (_dimensionStartInterior == null
                                ? 'Внутренний угол 1 → угол 2'
                                : 'Выберите второй внутренний угол')
                            : (_dimensionStartNodeId == null
                                ? 'Конструктивный размер по осям'
                                : 'Выберите второй узел'),
                          style: const TextStyle(
                            fontSize: 11,
                            color: ZamerColors.textSecondary,
                          ),
                        ),
                        const SizedBox(width: 7),
                        PopupMenuButton<bool>(
                          key: const ValueKey('dimension-reference-mode'),
                          tooltip: 'База измерения',
                          onSelected: (value) => setState(() {
                            _measureRoomInterior = value;
                            _dimensionStartNodeId = null;
                            _dimensionStartInterior = null;
                            _dimensionStartInteriorNodeId = null;
                          }),
                          itemBuilder: (_) => const [
                            PopupMenuItem(
                              value: true,
                              child: Text('Внутри помещения (по граням)'),
                            ),
                            PopupMenuItem(
                              value: false,
                              child: Text('Конструктивно (по осям)'),
                            ),
                          ],
                          child: Text(
                            _measureRoomInterior ? 'Внутри ▾' : 'Оси ▾',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: ZamerColors.accent,
                            ),
                          ),
                        ),
                      ],
                    )
                  else
                    Text(widget.planTool == MeasurePlanTool.nodes
                        ? 'Перетащите узел пальцем'
                        : widget.planTool == MeasurePlanTool.openings
                            ? 'Выберите стену для двери или окна'
                            : widget.planTool == MeasurePlanTool.demolition
                                ? 'Нажмите стену для демонтажа'
                                : 'Выберите точки на плане',
                      style: const TextStyle(fontSize: 11,
                        color: ZamerColors.textSecondary)),
                ],
              ),
            ),
          ),
          if (hasStart)
            TextButton.icon(
              onPressed: () => setState(() {
                _wallStartNodeId = null;
                _wallChainFirstNodeId = null;
                _wallChainSegments = 0;
                _lastWallSnapLabel = null;
                _liveWallSnap = null;
              }),
              icon: const Icon(Icons.check_rounded, size: 17),
              label: const Text('Стоп'),
            ),
        ],
      ),
    );
  }


  // Selection never changes the available CAD viewport height.
  @override
  Widget build(BuildContext context) => BackStep(BackLevel.selection,
    action:widget.viewportActive&&widget.planTool==MeasurePlanTool.select&&
        [_selectedNodeId,_selectedWallId,_selectedObjectId,_selectedRoomFaceKey,_selectedOpeningId].any((id)=>id!=null)?(){
      setState((){
        _selectedNodeId=_selectedWallId=_selectedObjectId=_selectedRoomFaceKey=null;
        _selectedOpeningWallId=_selectedOpeningId=null;
      });
      widget.onSelectionChanged?.call(null);
    }:null,
    child:ColoredBox(color:ZamerColors.background,child:_canvas()),
  );

  // Anchored overlay rather than a permanently reserved bottom panel.
  void _requestedAction(){
    if((widget.propertyRequests?.value??0)<0){_survey();}else{_openSelection();}
  }
  void _survey(){
    showModalBottomSheet<void>(context:context,isScrollControlled:true,useSafeArea:true,showDragHandle:true,
                    builder:(_)=>SafeArea(child:RoomSurvey(floor,_faces.where((f)=>f.edges.every((e)=>floor.wallById(e.wallId)?.isCurved==false)).toList(),_changed,initialRoom:_selectedRoomFaceKey)));
  }
  Future<void> _openSelection() async {
    if (!mounted || !widget.viewportActive) return;
    if (_selectedNodeId != null && widget.planTool == MeasurePlanTool.nodes) {
      await _editSelectedNode();
      return;
    }
    final opening = _selectedOpening;
    final wall = _selectedWall;
    final objectId = _selectedObjectId;
    final face = _selectedRoomFace;
    if (opening != null) {
      await _editOpening(opening.wall, opening.opening);
    } else if (wall != null) {
      await _wallSidePanel(wall);
    } else if (objectId != null) {
      widget.onEditObject?.call(objectId);
    } else if (face != null && _selectedRoomMeta != null) {
      await _showCashmereRoomDetails(face, _selectedRoomMeta!);
    }
  }

  Future<void> _wallSidePanel(PlanWall wall)async{
    final keep=await showGeneralDialog<String>(context:context,barrierDismissible:true,
      barrierLabel:'Закрыть свойства',barrierColor:Colors.black38,transitionDuration:const Duration(milliseconds:260),
      transitionBuilder:(_,a,__,child)=>SlideTransition(position:Tween<Offset>(begin:const Offset(1,0),end:Offset.zero)
        .animate(CurvedAnimation(parent:a,curve:Curves.easeOutCubic)),child:child),
      pageBuilder:(ctx,_,__)=>Align(alignment:Alignment.centerRight,child:Material(
        color:ZamerColors.surface,borderRadius:const BorderRadius.horizontal(left:Radius.circular(26)),
        clipBehavior:Clip.antiAlias,child:SafeArea(child:SizedBox(width:math.min(320.0,MediaQuery.sizeOf(ctx).width*.85),
          child:ListView(padding:const EdgeInsets.fromLTRB(12,18,12,24),children:[
            ListTile(title:Text('Стена ${floor.walls.indexOf(wall)+1}',style:Theme.of(ctx).textTheme.titleLarge),
              trailing:Wrap(children:[_foldButton(ctx,'Стена ${floor.walls.indexOf(wall)+1}'),
                IconButton(icon:const Icon(Icons.close),onPressed:()=>Navigator.pop(ctx))])),
            ElementAttachments(floor, 'wall:${wall.id}', 'Стена ${floor.walls.indexOf(wall)+1}', widget.onChanged),
            ListTile(title:const Text('Длина по внутренней грани'),
              subtitle:Text('${MeasureSpan.choices(floor,wall).first.mm.round()} мм'),
              leading:const Icon(Icons.straighten),onTap:()=>Navigator.pop(ctx,'inner')),
            ListTile(title:const Text('Длина по оси'),subtitle:Text('${floor.wallLengthMm(wall).toStringAsFixed(1)} мм'),
              leading:const Icon(Icons.straighten),onTap:()=>Navigator.pop(ctx,'resize')),
            ListTile(title:const Text('Толщина и высота'),subtitle:Text('${wall.thicknessMm.round()} × ${(wall.heightOverrideMm??floor.defaultHeightMm).round()} мм'),
              leading:const Icon(Icons.tune),onTap:()=>Navigator.pop(ctx,'properties')),
            const Divider(),
            for(final e in [(wall.lockLength,'Длина','length'),(wall.lockDirection,'Угол','direction')])
              ListTile(leading:Icon(e.$1?Icons.lock_outline:Icons.lock_open),title:Text(e.$2),
                subtitle:Text(e.$1?'Снять фиксацию':'Зафиксировать'),onTap:()=>Navigator.pop(ctx,e.$3)),
            const Divider(),
            for(final e in [('Сдвинуть стену','shift',Icons.open_with),
              ('Разделить стену','split',Icons.content_cut),('Параллельная стена','parallel',Icons.copy),
              ('Ниша или эркер','profile',Icons.crop_square),
              ('Длина от центра','centre',Icons.unfold_more),('Удалить стену','delete',Icons.delete_outline)])
              ListTile(leading:Icon(e.$3),title:Text(e.$1),onTap:()=>Navigator.pop(ctx,e.$2)),
          ]))))));
    if(!mounted||keep==null||floor.wallById(wall.id)!=wall)return;
    switch(keep){
      case 'inner':await _resizeSelectedWall();
      case 'shift':await _shiftSelectedWall();
      case 'split':await _precise(PlanEdit.divide);
      case 'parallel':await _precise(PlanEdit.parallel);
      case 'resize':await _resizeSelectedWall(axis:true);
      case 'properties':await _editWall();
      case 'length':wall.lockLength=!wall.lockLength;await _changed();
      case 'direction':wall.lockDirection=!wall.lockDirection;await _changed();
      case 'profile':await _architecture(wall:wall);
      case 'centre':await _precise(PlanEdit.centre);
      case 'delete':await _deleteWall();
    }
  }

  Widget _wallContextInspector() => AnimatedBuilder(
    animation: _transform,
    builder: (context, _) {
      final wall = _selectedWall;
      if (wall == null) return const SizedBox.shrink();
      final a = floor.nodeById(wall.startNodeId);
      final b = floor.nodeById(wall.endNodeId);
      if (a == null || b == null) return const SizedBox.shrink();
      final anchor = (_toCanvas(a) + _toCanvas(b)) / 2;
      final screenX = anchor.dx * _transform.value.storage[0] +
          _transform.value.storage[12];
      final screenY = anchor.dy * _transform.value.storage[5] +
          _transform.value.storage[13];
      final width = math.min(270.0, math.max(180.0, _viewport.width - 16));
      final left = (screenX - width / 2)
          .clamp(8.0, math.max(8.0, _viewport.width - width - 8))
          .toDouble();
      final desiredTop = screenY + 134 > _viewport.height
          ? screenY - 118 : screenY + 18;
      final top = desiredTop
          .clamp(54.0, math.max(54.0, _viewport.height - 126))
          .toDouble();
      return Positioned(
        key: const ValueKey('floating-wall-inspector'),
        left: left,
        top: top,
        width: width,
        child: Material(
          elevation: 9,
          color: const Color(0xF325201C),
          borderRadius: BorderRadius.circular(13),
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 5, 6, 8),
            decoration: BoxDecoration(
              border: Border.all(color: ZamerColors.outlineSoft),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                for(final a in <(IconData,String,VoidCallback)>[
                  (Icons.tune,'Параметры стены',()=>_wallSidePanel(wall)),
                  (Icons.open_with,'Сдвинуть стену',_shiftSelectedWall),
                  (Icons.content_cut,'Разделить стену',()=>_precise(PlanEdit.divide)),
                  (Icons.copy,'Параллельная стена',()=>_precise(PlanEdit.parallel)),
                ]) Expanded(child:IconButton(tooltip:a.$2,icon:Icon(a.$1,size:20,color:ZamerColors.accent),onPressed:a.$3)),
                IconButton(
                  tooltip: 'Скрыть параметры',
                  icon: const Icon(Icons.close_rounded, size: 17),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() => _selectedWallId = null),
                ),
              ]),
              Row(children: [
                Expanded(child: OutlinedButton.icon(
                  key: const ValueKey('selected-wall-length'),
                  onPressed: _resizeSelectedWall,
                  icon: const Icon(Icons.straighten_rounded, size: 14),
                  label: Text('${MeasureSpan.choices(floor,wall).first.mm.round()} мм',
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    textStyle: const TextStyle(fontSize: 11)),
                )),
                const SizedBox(width: 7),
                Expanded(child: OutlinedButton.icon(
                  onPressed: _editWall,
                  icon: const Icon(Icons.tune_rounded, size: 14),
                  label: Text('${wall.thicknessMm.round()} мм',
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    textStyle: const TextStyle(fontSize: 11)),
                )),
              ]),
            ]),
          ),
        ),
      );
    },
  );


  ({PlanWall wall, WallOpening opening})? get _selectedOpening {
    final wallId = _selectedOpeningWallId;
    final openingId = _selectedOpeningId;
    if (wallId == null || openingId == null) return null;
    final wall = floor.wallById(wallId);
    if (wall == null) return null;
    for (final opening in wall.openings) {
      if (opening.id == openingId) {
        return (wall: wall, opening: opening);
      }
    }
    return null;
  }

  Future<void> _changeDoorHinge() async {
    final selected = _selectedOpening;
    if (selected == null || selected.opening.type != OpeningType.door) return;
    final door = selected.opening;
    door.doorSwing = switch (door.doorSwing) {
      DoorSwing.leftIn => DoorSwing.rightIn,
      DoorSwing.rightIn => DoorSwing.leftIn,
      DoorSwing.leftOut => DoorSwing.rightOut,
      DoorSwing.rightOut => DoorSwing.leftOut,
    };
    await _changed();
  }

  Future<void> _changeDoorSide() async {
    final selected = _selectedOpening;
    if (selected == null || selected.opening.type != OpeningType.door) return;
    final door = selected.opening;
    door.doorSwing = switch (door.doorSwing) {
      DoorSwing.leftIn => DoorSwing.leftOut,
      DoorSwing.rightIn => DoorSwing.rightOut,
      DoorSwing.leftOut => DoorSwing.leftIn,
      DoorSwing.rightOut => DoorSwing.rightIn,
    };
    await _changed();
  }

  Widget _openingContextInspector() => AnimatedBuilder(
    animation: _transform,
    builder: (context, _) {
      final selected = _selectedOpening;
      if (selected == null) return const SizedBox.shrink();
      final wall = selected.wall;
      final opening = selected.opening;
      final a = floor.nodeById(wall.startNodeId);
      final b = floor.nodeById(wall.endNodeId);
      if (a == null || b == null) return const SizedBox.shrink();
      final length = floor.wallLengthMm(wall);
      if (length <= 0) return const SizedBox.shrink();
      final t = (opening.offsetFromStartMm + opening.widthMm / 2) / length;
      final center = _toCanvas(a) + (_toCanvas(b) - _toCanvas(a)) * t;
      final screenX = center.dx * _transform.value.storage[0] +
          _transform.value.storage[12];
      final screenY = center.dy * _transform.value.storage[5] +
          _transform.value.storage[13];
      final width = math.min(248.0, math.max(180.0, _viewport.width - 16));
      final left = (screenX - width / 2)
          .clamp(8.0, math.max(8.0, _viewport.width - width - 8))
          .toDouble();
      // Place the 176px inspector on the side with space. Never force
      // a bottom sheet or reposition the camera when selecting a door.
      const cardHeight = 176.0;
      final proposed = screenY + cardHeight + 24 > _viewport.height
          ? screenY - cardHeight - 16 : screenY + 22;
      final top = proposed
          .clamp(52.0, math.max(52.0, _viewport.height - cardHeight - 8))
          .toDouble();
      final isDoor = opening.type == OpeningType.door;
      final leftHinge = opening.doorSwing == DoorSwing.leftIn ||
          opening.doorSwing == DoorSwing.leftOut;
      final inward = opening.doorSwing == DoorSwing.leftIn ||
          opening.doorSwing == DoorSwing.rightIn;
      return Positioned(
        key: const ValueKey('floating-opening-inspector'),
        left: left, top: top, width: width,
        child: Material(
          elevation: 10,
          color: const Color(0xF40A1A21),
          borderRadius: BorderRadius.circular(13),
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 6, 6, 8),
            decoration: BoxDecoration(
              border: Border.all(color: ZamerColors.outlineSoft),
              borderRadius: BorderRadius.circular(13)),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                Icon(isDoor ? Icons.door_front_door_outlined
                    : Icons.window_outlined,
                    size: 17, color: ZamerColors.accent),
                const SizedBox(width: 6),
                Expanded(child: Text(isDoor ? 'Дверь' : 'Окно',
                  style: const TextStyle(fontSize: 12,
                    fontWeight: FontWeight.w700))),
                IconButton(
                  tooltip: 'Точные параметры',
                  icon: const Icon(Icons.tune_rounded, size: 18),
                  onPressed: () => _editOpening(wall, opening)),
                IconButton(
                  tooltip: 'Скрыть параметры',
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () => setState(() {
                    _selectedOpeningWallId = null;
                    _selectedOpeningId = null;
                  })),
              ]),
              Row(children: [
                Expanded(child: TextButton.icon(
                  key: const ValueKey('selected-opening-width'),
                  onPressed: () => _editOpening(wall, opening),
                  icon: const Icon(Icons.straighten_outlined, size: 14),
                  label: Text('${opening.widthMm.round()} мм',
                    style: const TextStyle(fontSize: 11)),
                )),
                Expanded(child: TextButton.icon(
                  onPressed: () => _editOpening(wall, opening),
                  icon: const Icon(Icons.height_rounded, size: 14),
                  label: Text('${opening.heightMm.round()} мм',
                    style: const TextStyle(fontSize: 11)),
                )),
              ]),
              // Distances are measured along the host wall from the door's
              // edges, not from the phone screen's left/right directions.
              Row(children: [
                Expanded(child: TextButton(
                  key: const ValueKey('opening-offset-from-start'),
                  onPressed: () => _editOpening(wall, opening),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 30),
                    padding: EdgeInsets.zero),
                  child: Text('← ${opening.offsetFromStartMm.round()} мм',
                    maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 10)),
                )),
                const SizedBox(width: 7),
                Expanded(child: TextButton(
                  key: const ValueKey('opening-offset-to-end'),
                  onPressed: () => _editOpening(wall, opening),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 30),
                    padding: EdgeInsets.zero),
                  child: Text('${math.max(0.0, length -
                    opening.offsetFromStartMm - opening.widthMm).round()} мм →',
                    maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 10)),
                )),
              ]),
              if (isDoor) Row(children: [
                Expanded(child: OutlinedButton(
                  key: const ValueKey('door-flip-hinges'),
                  onPressed: _changeDoorHinge,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 34),
                    padding: EdgeInsets.zero),
                  child: Text(leftHinge ? 'Петли слева' : 'Петли справа',
                    style: const TextStyle(fontSize: 10)),
                )),
                const SizedBox(width: 7),
                Expanded(child: OutlinedButton(
                  key: const ValueKey('door-flip-swing'),
                  onPressed: _changeDoorSide,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 34),
                    padding: EdgeInsets.zero),
                  child: Text(inward ? 'Внутрь' : 'Наружу',
                    style: const TextStyle(fontSize: 10)),
                )),
              ]),
            ]),
          ),
        ),
      );
    },
  );

  Future<void> _showCashmereRoomDetails(RoomFace face, RoomMeta meta) async {
    var name = meta.name;
    var height = GeometryService.roomHeightMm(floor,face).toString();
    final result = await showModalBottomSheet<String>(
      context: context, showDragHandle: true, isScrollControlled: true, useSafeArea: true,
      builder: (ctx) => SafeArea(child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(18, 0, 18, 16+MediaQuery.viewInsetsOf(ctx).bottom),
        child: StatefulBuilder(builder: (_, refresh) {
          final h = double.tryParse(height.trim().replaceAll(',', '.'));
          final valid = name.trim().isNotEmpty && h != null && h.isFinite && h > 0 && h <= 100000;
          return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children:[Expanded(child:Text('Помещение · ${face.areaM2.toStringAsFixed(2)} м²', style: ZamerTypography.h3)),
              if(name==meta.name&&height==GeometryService.roomHeightMm(floor,face).toString())_foldButton(ctx,meta.name)]),
            const SizedBox(height: 12),
            ElementAttachments(floor, 'room:${meta.id}', meta.name, widget.onChanged, room: meta),
            TextFormField(key: const ValueKey('room-edit-name'), initialValue: name,
              decoration: const InputDecoration(labelText: 'Название комнаты'),
              onChanged: (v) => refresh(() => name=v)),
            const SizedBox(height: 12),
            TextFormField(key: const ValueKey('room-edit-height'), initialValue: height,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Высота, мм'),
              onChanged: (v) => refresh(() => height=v)),
            const SizedBox(height: 12),
            FilledButton(onPressed: valid ? () => Navigator.pop(ctx,'save') : null, child: const Text('Сохранить')),
            TextButton.icon(icon: const Icon(Icons.palette_outlined),
              onPressed: valid ? () => Navigator.pop(ctx,'materials') : null,
              label: const Text('Материалы и покрытия')),
            TextButton.icon(icon: const Icon(Icons.calculate_outlined),
              onPressed: valid ? () => Navigator.pop(ctx,'volumes') : null,
              label: const Text('Объёмы комнаты')),
          ]);
        }),
      )),
    );
    if (!mounted || result == null) return;
    final value = double.parse(height.trim().replaceAll(',', '.'));
    if (name.trim() != meta.name || value != GeometryService.roomHeightMm(floor,face)) {
      meta.name = name.trim();
      if (value != GeometryService.roomHeightMm(floor,face)) meta.ceilingHeightMm = value;
      await _changed();
    }
    if (mounted && result == 'volumes') _putty();
    if (mounted && result == 'materials') widget.onOpenMaterials();
  }

  Widget _canvas() => LayoutBuilder(
        builder: (context, constraints) {
          final nextViewport = Size(constraints.maxWidth, constraints.maxHeight);
                final resized=PlanViewportSnapshot.resizeCanvas(before:_viewport,
                  after:nextViewport,origin:_origin,mmToPx:_mmToPx,transform:_transform.value);
                _viewport=nextViewport;
                if(resized!=null && _centered && widget.viewportActive)_transform.value=resized;
          if (!_centered) {
            _centered = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              if (widget.viewportActive && widget.sharedViewport?.value != null) {
                _adoptViewport();
              } else {
                _fit();
              }
            });
          }
          final canProject = widget.nativeKitV2 && widget.viewportActive &&
              floor.walls.isNotEmpty &&
              (widget.planTool == MeasurePlanTool.overview ||
               widget.planTool == MeasurePlanTool.select) &&
              _layersSupportProjection;
          final live = _liveProjection && canProject;
          final blueprint = widget.nativeKitV2 && !_liveProjection;
          return Stack(
            children: [
              if (live)
                Positioned.fill(child: IgnorePointer(child: AnimatedBuilder(
                  animation: _transform,
                  builder: (context, _) {
                    final camera = PlanViewportSnapshot.capture(
                      viewport: _viewport, origin: _origin, mmToPx: _mmToPx,
                      transform: _transform.value);
                    if (camera == null) return const SizedBox.expand();
                    return ZamerGpuViewport(
                      key: const ValueKey('cashmere-live-plan-scene'),
                      floor: floor, rotation: 0, tilt: 1.42, zoom: 1,
                      cutaway: false, pan: Offset.zero, walkMode: false,
                      walkX: 0, walkY: 0, performanceMode: true,
                      topPlanViewport: camera, topPlanHeightPx: _viewport.height,
                      deferPlanUpdates: _draggingScene,
                      planBackdrop: true, onProjectionReady: _projectionStatus,
                    );
                  },
                ))),
              Positioned.fill(
                child: IgnorePointer(
                  ignoring: live && _projectionReady == null,
                  child: Opacity(
                    opacity: live && _projectionReady == null ? 0 : 1,
                    child: InteractiveViewer(
                          key: ValueKey(widget.viewportActive),
                  transformationController: _transform,
                  minScale: PlanViewportSnapshot.minCanvasScale,
                  maxScale: PlanViewportSnapshot.maxCanvasScale,
                  onInteractionStart: _wallDragStart,
                  onInteractionUpdate: _wallDragUpdate,
                  onInteractionEnd: (_) {
                    unawaited(_wallDragFinish());
                    _publishViewport();
                  },
                  // The user's finger draws walls; it must not drag or zoom
                  // the camera until the dedicated hand mode is activated.
                  panEnabled: widget.planTool != MeasurePlanTool.nodes &&
                      _cameraGestureEnabled,
                  // Two-finger pinch is safe during drawing; single-finger pan
                  // remains locked so moving a wall cannot move the camera.
                  scaleEnabled: widget.planTool == MeasurePlanTool.nodes ||
                      _drawingWall || _cameraGestureEnabled,
                  boundaryMargin: const EdgeInsets.all(32000),
                  constrained: false,
                  child: Listener(
                    onPointerDown: (event) {
                      _flight.stop();
                      _planTouches.add(event.pointer);
                      if (_planTouches.length > 1) _cancelObjectDrag();
                    },
                    onPointerCancel: (event) {
                      _planTouches.remove(event.pointer);
                      _cancelObjectDrag();
                    },
                    onPointerUp: (event) => _planTouches.remove(event.pointer),
                    child: Stack(
                    children: [
                      Listener(
                        onPointerDown: _wallPointerDown,
                        onPointerMove: _wallPointerMove,
                        onPointerUp: _wallPointerUp,
                        onPointerCancel: _wallPointerCancel,
                        onPointerHover: _updateLiveWallGuide,
                        child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: _tapCanvas,
                        onPanStart: widget.planTool == MeasurePlanTool.nodes
                            ? _nodeDragStart
                            : widget.planTool == MeasurePlanTool.openings &&
                                !_moveCameraInsteadOfDrawing
                                ? _openingDragStart : null,
                        onPanUpdate: widget.planTool == MeasurePlanTool.nodes
                            ? _nodeDragUpdate
                            : widget.planTool == MeasurePlanTool.openings &&
                                !_moveCameraInsteadOfDrawing
                                ? _openingDragUpdate : null,
                        onPanCancel: widget.planTool == MeasurePlanTool.nodes
                            ? _nodeDragCancel : null,
                        onPanEnd: widget.planTool == MeasurePlanTool.nodes
                            ? _nodeDragEnd
                            : widget.planTool == MeasurePlanTool.openings &&
                                !_moveCameraInsteadOfDrawing
                                ? _openingDragEnd : null,
                        child: ValueListenableBuilder<double>(
                          valueListenable: _paintZoom,
                          builder: (context, zoom, child) => CustomPaint(
                            key: const ValueKey('measure-shared-canvas'),
                            size: _canvasSize,
                            painter: CadPlanPainter(
                              floor: floor,
                              mmToPx: _mmToPx,
                              origin: _origin,
                              selectedWallId: _selectedWallId,
                              focus: widget.nativeKitV2 ? _focus : null,
                              showGrid: _grid,
                              blueprint: blueprint,
                              projectionOverlay: live && _projectionReady == true &&
                                  (const bool.fromEnvironment('ZAMER_NATIVE_PROJECT') || !_draggingScene),
                              zoom: zoom,
                              visibleLayers: _visibleLayers,
                              visibleCategories: <PlanDisplayLayer>{
                                for (final layer in _visibleCategories)
                                  if ((!live || !_cleanPlan || layer != PlanDisplayLayer.roomLabels) &&
                                    (!blueprint || (
                                      (layer != PlanDisplayLayer.roomLabels || _cadLabels) &&
                                      (layer != PlanDisplayLayer.furniture || _cadFurniture) &&
                                      (layer != PlanDisplayLayer.dimensions || _cadDimensions)))) layer,
                                if (blueprint && (_cadDimensions || _focus.hasDimensions))
                                  PlanDisplayLayer.dimensions,
                                if(blueprint && _cadAxes) PlanDisplayLayer.axisDimensions,
                                if (widget.planTool == MeasurePlanTool.dimensions)
                                  PlanDisplayLayer.dimensions,
                              },
                              collisionKinds: live && _cleanPlan ? const <PlanCollisionKind>{} : _collisionKinds,
                              showOpeningDimensions:
                                  widget.planTool == MeasurePlanTool.openings ||
                                  (blueprint && _selectedOpeningId != null),
                            ),
                            foregroundPainter: _wallPreviewPainter(),
                          ),
                        ),
                      ),
                      ),
                      if(blueprint&&_selectedRoomFace!=null)Positioned.fill(child:IgnorePointer(
                        child:TweenAnimationBuilder<double>(
                          key:ValueKey(_selectedRoomFaceKey),tween:Tween(begin:1.0,end:0.0),
                          duration:Duration(milliseconds:MediaQuery.disableAnimationsOf(context)?0:360),
                          builder:(_,v,child)=>v<=0?const SizedBox.shrink():CustomPaint(
                            painter:_RoomFlash(_selectedRoomFace!,_origin,_mmToPx,v))))),
                      if(blueprint)Positioned.fill(child:IgnorePointer(child:CustomPaint(
                        painter:AnnotationPainter(floor.drafts,_draft,_origin,_mmToPx,_scale)))),
                      // Overlay only diagnostics, never infer or auto-create
                      // junctions. The markers remain in the CAD world and
                      // follow the same zoom/translation as actual wall cuts.
                      if (_topologyGaps.isNotEmpty &&
                          (widget.planTool == MeasurePlanTool.select ||
                           widget.planTool == MeasurePlanTool.nodes ||
                           widget.planTool == MeasurePlanTool.exterior ||
                           widget.planTool == MeasurePlanTool.partition))
                        Positioned.fill(
                          child: IgnorePointer(
                            child: CustomPaint(
                              key: const ValueKey('wall-gap-contours'),
                              painter: WallTopologyGapPainter(
                                floor: floor,
                                gaps: _topologyGaps,
                                origin: _origin,
                                mmToPx: _mmToPx,
                                zoom: _scale,
                              ),
                            ),
                          ),
                        ),
                      // Always reveal the chained wall's real CAD start node
                      // without stealing touch events or covering furniture.
                      if (_drawingWall && _wallStartNodeId != null)
                        if (floor.nodeById(_wallStartNodeId!) case final start?)
                          Positioned(
                            left: _toCanvas(start).dx - 5,
                            top: _toCanvas(start).dy - 5,
                            child: IgnorePointer(
                              child: Container(
                                width: 10, height: 10,
                                decoration: BoxDecoration(
                                  color: ZamerColors.accent,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: ZamerColors.background, width: 1.5),
                                ),
                              ),
                            ),
                          ),
                      // When the contour has at least two sides, keep its
                      // initial junction visible as the precise closing target.
                      if (_drawingWall && _wallChainSegments >= 2 &&
                          _wallChainFirstNodeId != null)
                        if (floor.nodeById(_wallChainFirstNodeId!)
                            case final first?)
                          Positioned(
                            key: const ValueKey('wall-chain-first-node'),
                            left: _toCanvas(first).dx - 10,
                            top: _toCanvas(first).dy - 10,
                            child: IgnorePointer(
                              child: Container(
                                width: 20,
                                height: 20,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: ZamerColors.accent.withValues(alpha: .16),
                                  border: Border.all(
                                    color: ZamerColors.accent, width: 2),
                                ),
                                child: const Icon(Icons.check_rounded,
                                  color: ZamerColors.accent, size: 13),
                              ),
                            ),
                          ),
                      // Anchor the control measurement at the actual
                      // inside-corner intersection, not the axis node.
                      if (widget.planTool == MeasurePlanTool.dimensions &&
                          _measureRoomInterior)
                        if (_dimensionStartInterior case final p?)
                          Positioned(
                          left: _origin.dx + p.x * _mmToPx - 6,
                          top: _origin.dy + p.y * _mmToPx - 6,
                          child: const IgnorePointer(
                            child: Icon(
                              Icons.add_circle,
                              color: ZamerColors.accent,
                              size: 12,
                            ),
                          ),
                        ),
                      if (widget.planTool == MeasurePlanTool.overview)
                        if (_layoutDragRegion() case final region?) region,
                      if (widget.planTool == MeasurePlanTool.overview ||
                          (widget.nativeKitV2 && widget.planTool == MeasurePlanTool.select && _selectedObjectId != null))
                        ..._objectDragRegions(),
                      if(_drafting)Positioned.fill(child:GestureDetector(behavior:HitTestBehavior.opaque,
                        onTapUp:(event) async{
                          final p=_toMm(event.localPosition);
                          double snap(double x)=>_snapping?(x/_cadStep).round()*_cadStep:x;
                          final dirty=_draft.tap(floor.drafts,DraftPoint(snap(p.x),snap(p.y)),16/(_scale*_mmToPx));
                          setState((){});
                          if(dirty)await _changed();
                        })) ,
                    ],
                  )),
                ))),
              ),

              if(_foldKey!=null&&_foldKey==_pickedKey&&!_drafting)
                Positioned(left:12,top:82,child:InputChip(avatar:const Icon(Icons.tune,size:18),
                  label:ConstrainedBox(constraints:const BoxConstraints(maxWidth:145),child:Text(_foldTitle,maxLines:1,overflow:TextOverflow.ellipsis)),
                  onDeleted:()=>setState(()=>_foldKey=null),onPressed:(){setState(()=>_foldKey=null);_openSelection();})),
              if(_drafting)Positioned(left:64,top:58,child:InputChip(
                label:Text('${_draft.tool} · ${_draft.tool=="Выбор"?_draft.selected.length:_draft.pending.length+1}'),
                onPressed:_cadLayers,onDeleted:()=>setState(_draft.finish))),
              if (_topologyGaps.isNotEmpty &&
                  _dragWallId == null &&
                  (widget.planTool == MeasurePlanTool.select ||
                   widget.planTool == MeasurePlanTool.nodes ||
                   widget.planTool == MeasurePlanTool.exterior ||
                   widget.planTool == MeasurePlanTool.partition))
                Positioned(
                  right: 8,
                  top: 62,
                  child: ActionChip(
                    key: const ValueKey('wall-near-gap-indicator'),
                    tooltip: 'Точки рядом, но соединение стен отсутствует',
                    onPressed: _focusFirstTopologyGap,
                    avatar: const Icon(Icons.warning_amber_rounded,
                      color: ZamerColors.danger, size: 16),
                    label: Text('Разрывы: ${_topologyGaps.length}',
                      style: const TextStyle(fontSize: 11)),
                    backgroundColor: ZamerColors.surface,
                    side: const BorderSide(color: ZamerColors.danger),
                  ),
                ),
              if (_topologyGaps.isNotEmpty &&
                  _dragWallId == null &&
                  (widget.planTool == MeasurePlanTool.select ||
                   widget.planTool == MeasurePlanTool.nodes ||
                   widget.planTool == MeasurePlanTool.exterior ||
                   widget.planTool == MeasurePlanTool.partition))
                Positioned(
                  right: 8,
                  top: 104,
                  child: ActionChip(
                    key: const ValueKey('wall-gap-repair'),
                    tooltip: 'Соединить первый найденный разрыв',
                    onPressed: _repairFirstTopologyGap,
                    avatar: const Icon(Icons.link_rounded,
                      color: ZamerColors.accent, size: 16),
                    label: const Text('Соединить',
                      style: TextStyle(fontSize: 11)),
                    backgroundColor: ZamerColors.surface,
                    side: const BorderSide(color: ZamerColors.accent),
                  ),
                ),
              // Only a compact status chip while dragging. No floating
              // inspector covers the wall or requires a second mode.
              if (_dragWallId != null &&
                  widget.planTool == MeasurePlanTool.select)
                Positioned(
                  key: const ValueKey('wall-drag-status'),
                  top: 64,
                  left: 62,
                  width: math.min(236.0, math.max(1.0, _viewport.width - 18)),
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xED10252D),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: _dragWallRejected == null
                              ? ZamerColors.accent.withValues(alpha: .5)
                              : ZamerColors.danger,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 7),
                        child: Row(children: [
                          Icon(
                            _dragWallRejected == null
                                ? Icons.open_with_rounded
                                : Icons.warning_amber_rounded,
                            color: _dragWallRejected == null
                                ? ZamerColors.accent : ZamerColors.danger,
                            size: 15),
                          const SizedBox(width: 6),
                          Expanded(child: Text(
                            _dragWallRejected ??
                                'Сдвиг: ${_dragWallOffsetMm.round()} мм',
                            maxLines: 2, overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: _dragWallRejected == null
                                  ? ZamerColors.textPrimary
                                  : ZamerColors.danger,
                            ),
                          )),
                        ]),
                      ),
                    ),
                  ),
                ),
              if(blueprint && _referenceOpacity>0 && widget.viewportActive && floor.walls.isNotEmpty)
                Positioned.fill(child:IgnorePointer(child:AnimatedBuilder(animation:_transform,
                  builder:(context,_){
                    final camera=PlanViewportSnapshot.capture(viewport:_viewport, origin:_origin,
                      mmToPx:_mmToPx,transform:_transform.value);
                    if(camera==null)return const SizedBox.shrink();
                    return Opacity(opacity:_referenceOpacity,child:ZamerGpuViewport(
                      key:const ValueKey('cad-scene-reference'),floor:floor,rotation:0,tilt:1.42,
                      zoom:1,cutaway:false,pan:Offset.zero,walkMode:false,walkX:0,walkY:0,
                      performanceMode:true,topPlanViewport:camera,topPlanHeightPx:_viewport.height,
                      deferPlanUpdates:_draggingScene,planBackdrop:true));
                  }))),
              if (!widget.nativeKitV2 && _selectedWall != null &&
                  !_drawingWall &&
                  _dragWallId == null &&
                  (widget.planTool == MeasurePlanTool.select ||
                   widget.planTool == MeasurePlanTool.overview))
                _wallContextInspector(),
              if (!widget.nativeKitV2 && (widget.planTool == MeasurePlanTool.openings || blueprint) &&
                  _selectedOpening != null && _dragOpeningId == null)
                _openingContextInspector(),
              // A single compact control opens the full material picker.
              if (widget.planTool == MeasurePlanTool.overview) ...[
                if (_materialsExpanded)
                  Positioned(
                    left: 8,
                    bottom: 51,
                    width: math.min(274.0, _viewport.width - 16),
                    child: _MaterialPanel(
                      category: _materialCategory,
                      selectedRoomName: _selectedRoomMeta?.name,
                      selectedMaterialId: _selectedMaterialId,
                      selectionMode: _materialPickMode,
                      expanded: true,
                      onToggle: () => setState(() => _materialsExpanded = false),
                      onCategory: _selectMaterialCategory,
                      onApply: _applyMaterial,
                      onOpenMaterials: widget.onOpenMaterials,
                    ),
                  ),
                Positioned(
                  left: 10,
                  bottom: 10,
                  child: ZMeasureCanvasAction(
                    key: const ValueKey('floating-materials-toggle'),
                    icon: _materialsExpanded
                        ? Icons.close_rounded : Icons.palette_outlined,
                    tooltip: _materialsExpanded
                        ? 'Скрыть материалы' : 'Материалы и покрытия',
                    active: _materialsExpanded,
                    onPressed: () => setState(
                      () => _materialsExpanded = !_materialsExpanded),
                  ),
                ),
              ],
              Positioned(
                right: 8,
                top: 8,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_drawingWall || widget.planTool == MeasurePlanTool.openings) ...[
                      ZMeasureCanvasAction(
                        key: const ValueKey('wall-camera-navigation'),
                        icon: _moveCameraInsteadOfDrawing
                            ? Icons.edit_outlined
                            : Icons.pan_tool_alt_outlined,
                        tooltip: _moveCameraInsteadOfDrawing
                            ? 'Вернуться к построению стен'
                            : 'Переместить или увеличить план',
                        active: _moveCameraInsteadOfDrawing,
                        onPressed: _toggleCameraNavigation,
                      ),
                      const SizedBox(width: 5),
                    ],
                    if (blueprint)
                      ActionChip(label:const Text('CAD · мм',style:TextStyle(color:Color(0xff39332f),fontWeight:FontWeight.w600)),
                        backgroundColor:const Color(0xfffffaf3),side:const BorderSide(color:Color(0xffdbd1c5)),onPressed:_cadLayers),
                    if (widget.nativeKitV2 && (canProject || blueprint)) ...[
                      Semantics(button:true,label:_liveProjection?'Перейти в CAD':'Показать вид сверху',
                        child:ZMeasureCanvasAction(
                        key: const ValueKey('cashmere-live-plan-toggle'),
                        compact: true, subtleActive: true,
                        icon: _liveProjection ? Icons.architecture : Icons.view_in_ar_outlined,
                        tooltip: _liveProjection ? 'Перейти в CAD' : 'Показать вид сверху',
                        active: _liveProjection,
                        onPressed: _toggleProjection,
                      )),
                      if (live)
                        ZMeasureCanvasAction(
                          key: const ValueKey('plan-clean-view'),
                          compact: true, subtleActive: true,
                          icon: _cleanPlan ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                          tooltip: _cleanPlan ? 'Вернуть подписи и коллизии' : 'Скрыть подписи и коллизии',
                          active: _cleanPlan,
                          onPressed: () => setState(() => _cleanPlan = !_cleanPlan),
                        ),
                      if (!blueprint && NativeProjectScreen.enabled && floor.walls.isNotEmpty)
                        ZMeasureCanvasAction(
                          key: const ValueKey('native-orthographic-plan-preview'),
                          compact: true, subtleActive: true,
                          icon: Icons.map_outlined,
                          tooltip: 'Открыть ортографический вид',
                          active: _openingNativePlan,
                          onPressed: _previewNativePlan,
                        ),
                      const SizedBox(width: 5),
                    ],
                    ZMeasureCanvasAction(
                      compact: widget.nativeKitV2,
                      subtleActive: widget.nativeKitV2,
                      key: const ValueKey('plan-layers-button'),
                      icon: Icons.layers_outlined,
                      tooltip: 'Слои и коллизии',
                      active: _collisionKinds.isNotEmpty ||
                        _visibleCategories.length != PlanDisplayLayer.values.length,
                      onPressed: _layersSheet,
                    ),
                    const SizedBox(width: 5),
                    ZMeasureCanvasAction(
                      compact: widget.nativeKitV2,
                      subtleActive: widget.nativeKitV2,
                      icon: _grid ? Icons.grid_on_outlined : Icons.grid_off_outlined,
                      tooltip: 'Сетка',
                      active: _grid,
                      onPressed: () => setState(() => _grid = !_grid),
                    ),
                    const SizedBox(width: 5),
                    ZMeasureCanvasAction(
                      compact: widget.nativeKitV2,
                      subtleActive: widget.nativeKitV2,
                      icon: _snapping ? Icons.link : Icons.link_off,
                      tooltip: 'Привязки',
                      active: _snapping,
                      onPressed: () => setState(() => _snapping = !_snapping),
                    ),
                  ],
                ),
              ),
              if(_drawingWall&&_wallPointerDragging&&_liveWallSnap!=null&&!_moveCameraInsteadOfDrawing)
                Builder(builder:(ctx){
                  final p=_liveWallSnap!.point;
                  final tip=MatrixUtils.transformPoint(_transform.value,_origin+Offset(p.x,p.y)*_mmToPx);
                  final x=(tip.dx-48).clamp(0.0,math.max(0.0,_viewport.width-96)).toDouble();
                  final y=(tip.dy>155?tip.dy-146:tip.dy+64).clamp(0.0,math.max(0.0,_viewport.height-96)).toDouble();
                  return Positioned(left:x,top:y,child:IgnorePointer(child:RawMagnifier(
                    size:const Size(96,96),magnificationScale:2.5,focalPointOffset:tip-Offset(x+48,y+48),
                    decoration:const MagnifierDecoration(shape:CircleBorder(side:BorderSide(color:ZamerColors.accent,width:2))),
                    child:const Center(child:Icon(Icons.add,color:ZamerColors.accent,size:17)))));
                }),
              // Keep snap feedback by the exact intended wall endpoint,
              // not pinned in the header where it hides editing controls.
              if (_drawingWall && _wallStartNodeId != null &&
                  _liveWallSnap != null && !_moveCameraInsteadOfDrawing)
                if (_liveWallSnap case final snap?)
                  Builder(builder: (context) {
                    const tooltipWidth = 210.0;
                    const tooltipHeight = 56.0;
                    final world = _origin + Offset(
                      snap.point.x * _mmToPx,
                      snap.point.y * _mmToPx,
                    );
                    final tip = MatrixUtils.transformPoint(
                      _transform.value, world);
                    final preferLeft = tip.dx + tooltipWidth + 18 >
                        _viewport.width;
                    final proposedLeft = preferLeft
                        ? tip.dx - tooltipWidth - 18 : tip.dx + 18;
                    final proposedTop = tip.dy + tooltipHeight + 14 >
                            _viewport.height
                        ? tip.dy - tooltipHeight - 14 : tip.dy + 12;
                    return Positioned(
                      key: const ValueKey('measure-live-snap-hud'),
                      left: proposedLeft.clamp(8.0,
                        math.max(8.0, _viewport.width - tooltipWidth - 8))
                          .toDouble(),
                      top: proposedTop.clamp(112.0,
                        math.max(112.0, _viewport.height - tooltipHeight - 8))
                          .toDouble(),
                      width: math.min(tooltipWidth,
                        math.max(1.0, _viewport.width - 16)),
                      child: _liveSnapHud(),
                    );
                  }),

              // Fixed-size feedback above the tool strip: the measured
              // coordinates and snap kind remain legible at any zoom.
              if (widget.planTool == MeasurePlanTool.nodes &&
                  _dragNodeId != null)
                Positioned(
                  left: 12,
                  right: 82,
                  bottom: 62,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xE60B2630),
                        border: Border.all(
                          color: _nodeDragInvalid == null
                              ? ZamerColors.accent.withValues(alpha: .34)
                              : const Color(0xFFF6B35B),
                        ),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 6),
                        child: Text(
                          _nodeDragInvalid ??
                          'X: ${floor.nodeById(_dragNodeId!)?.xMm.round() ?? 0}  '
                          'Y: ${floor.nodeById(_dragNodeId!)?.yMm.round() ?? 0} мм'
                          ' · ${_dragSnap?.kind.label ?? 'Без привязки'}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            color: _nodeDragInvalid == null
                                ? ZamerColors.accent
                                : const Color(0xFFF6B35B),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (widget.planTool == MeasurePlanTool.openings &&
                  _openingSnapHint != null)
                Positioned(
                  left: 12,
                  bottom: 62,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xDF0B2630),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(5),
                        child: Text(_openingSnapHint!,
                          style: const TextStyle(fontSize: 10,
                              color: ZamerColors.accent)),
                      ),
                    ),
                  ),
                ),
              // Opening placement only needs a small contextual hint,
              // not another full-width toolbar over the apartment.
              if (widget.planTool == MeasurePlanTool.openings &&
                  _selectedOpening == null && !_moveCameraInsteadOfDrawing)
                Positioned(
                  key: const ValueKey('compact-opening-hint'),
                  left: 60,
                  top: widget.nativeKitV2 ? 55 : 8,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xE80C1B20),
                        border: Border.all(color: ZamerColors.outlineSoft),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 9, vertical: 6),
                        child: Text('Коснись стены',
                          style: TextStyle(
                            fontSize: 10, color: ZamerColors.textSecondary)),
                      ),
                    ),
                  ),
                ),
              if (_editingGeometry &&
                  widget.planTool != MeasurePlanTool.openings)
                Positioned(
                  key: const ValueKey('compact-wall-tools'),
                  left: widget.nativeKitV2 ? 60 : 8,
                  width: math.min(282.0, math.max(1.0, _viewport.width - (widget.nativeKitV2 ? 68 : 16))),
                  top: widget.nativeKitV2 ? 65 : null,
                  bottom: widget.nativeKitV2 ? null : 8,
                  child: _compactEditingBar(),
                ),
              Positioned(
                // Leave the bottom right corner free for the workspace fan.
                left: widget.nativeKitV2
                    ? (widget.planTool == MeasurePlanTool.overview ? 56 : 8)
                    : null,
                right: widget.nativeKitV2 ? null : 8,
                bottom: !widget.nativeKitV2 && _editingGeometry ? 60 : 8,
                child: _CanvasControls(
                  floor: floor,
                  onFit: () => _fit(animate:true),
                  onZoomIn: () => _zoom(1.18),
                  onZoomOut: () => _zoom(.84),
                ),
              ),
            ],
          );
        },
      );
}

class _RoomDragClipper extends CustomClipper<Path> {
  const _RoomDragClipper(this.points);
  final List<Offset> points;

  @override
  Path getClip(Size size) {
    final path = Path();
    if (points.isEmpty) return path;
    path.moveTo(points.first.dx, points.first.dy);
    for (final point in points.skip(1)) {
      path.lineTo(point.dx, point.dy);
    }
    path.close();
    return path;
  }

  @override
  bool shouldReclip(covariant _RoomDragClipper oldClipper) =>
      oldClipper.points != points;
}

class _ToolRail extends StatelessWidget {
  const _ToolRail({
    required this.tool,
    required this.materialMode,
    required this.onRoomMode,
    required this.onTool,
  });
  final ZMeasureTool tool;
  final bool materialMode;
  final VoidCallback onRoomMode;
  final ValueChanged<ZMeasureTool> onTool;

  @override
  Widget build(BuildContext context) => _RailFrame(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _RailItem(
              icon: Icons.meeting_room_outlined,
              label: 'Помещение',
              selected: materialMode,
              onTap: onRoomMode,
            ),
            const Divider(height: 7, color: ZamerColors.outlineSoft),
            for (final item in ZMeasureTool.values)
              if (item != ZMeasureTool.objects)
                _RailItem(
                  icon: item.icon,
                  label: item.label,
                  selected: !materialMode && tool == item,
                  onTap: () => onTool(item),
                ),
          ],
        ),
      );
}

class _ViewRail extends StatelessWidget {
  const _ViewRail({
    required this.grid,
    required this.snapping,
    required this.onGrid,
    required this.onSnap,
  });
  final bool grid;
  final bool snapping;
  final VoidCallback onGrid;
  final VoidCallback onSnap;

  @override
  Widget build(BuildContext context) => _RailFrame(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _RailItem(
              icon: Icons.grid_4x4_rounded,
              label: 'Сетка',
              selected: false,
              activeDot: grid,
              onTap: onGrid,
            ),
            _RailItem(
              icon: Icons.link_rounded,
              label: 'Привязка',
              selected: false,
              activeDot: snapping,
              onTap: onSnap,
            ),
          ],
        ),
      );
}

class _RailFrame extends StatelessWidget {
  const _RailFrame({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
        width: 54,
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xFF07171D).withValues(alpha: .97),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: ZamerColors.outlineSoft),
        ),
        child: child,
      );
}

class _RailItem extends StatelessWidget {
  const _RailItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.activeDot = false,
  });
  final IconData icon;
  final String label;
  final bool selected;
  final bool activeDot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? ZamerColors.accentInk : ZamerColors.textPrimary;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Material(
        color: selected ? ZamerColors.accent : Colors.transparent,
        borderRadius: BorderRadius.circular(7),
        child: InkWell(
          borderRadius: BorderRadius.circular(7),
          onTap: onTap,
          child: SizedBox(
            width: 46,
            height: 42,
            child: Stack(
              children: [
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 17, color: fg),
                      const SizedBox(height: 2),
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.fade,
                        softWrap: false,
                        style: TextStyle(
                          color: fg,
                          fontSize: 6.7,
                          fontWeight:
                              selected ? FontWeight.w800 : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                if (activeDot)
                  Positioned(
                    right: 3,
                    top: 4,
                    child: Container(
                      width: 4,
                      height: 4,
                      decoration: const BoxDecoration(
                        color: ZamerColors.accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _UndoRedo extends StatelessWidget {
  const _UndoRedo({required this.onUndo, required this.onRedo});
  final VoidCallback? onUndo;
  final VoidCallback? onRedo;
  @override
  Widget build(BuildContext context) => Container(
        height: 34,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: const Color(0xFF07171D).withValues(alpha: .95),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: ZamerColors.outlineSoft),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _square(Icons.arrow_back_rounded, onUndo),
            const SizedBox(width: 3),
            _square(Icons.arrow_forward_rounded, onRedo),
          ],
        ),
      );

  Widget _square(IconData icon, VoidCallback? tap) => Opacity(
        opacity: tap == null ? .3 : 1,
        child: InkWell(
          onTap: tap,
          child: SizedBox(
            width: 31,
            height: 28,
            child: Icon(icon, size: 16, color: ZamerColors.textSecondary),
          ),
        ),
      );
}

class _CanvasControls extends StatelessWidget {
  const _CanvasControls({
    required this.floor,
    required this.onFit,
    required this.onZoomIn,
    required this.onZoomOut,
  });
  final FloorPlan floor;
  final VoidCallback onFit;
  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _small(Icons.remove_rounded, onZoomOut),
          const SizedBox(width: 5),
          _small(Icons.add_rounded, onZoomIn),
          const SizedBox(width: 5),
          _small(Icons.center_focus_strong_rounded, onFit),
        ],
      );

  Widget _small(IconData icon, VoidCallback tap) => InkWell(
        onTap: tap,
        child: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: ZamerColors.surface.withValues(alpha: .96),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: ZamerColors.outlineSoft),
          ),
          child: Icon(icon, size: 18, color: ZamerColors.textPrimary),
        ),
      );
}

class _MiniMapPainter extends CustomPainter {
  const _MiniMapPainter(this.floor);
  final FloorPlan floor;
  @override
  void paint(Canvas canvas, Size size) {
    if (floor.nodes.isEmpty) return;
    final minX = floor.nodes.map((e) => e.xMm).reduce(math.min);
    final maxX = floor.nodes.map((e) => e.xMm).reduce(math.max);
    final minY = floor.nodes.map((e) => e.yMm).reduce(math.min);
    final maxY = floor.nodes.map((e) => e.yMm).reduce(math.max);
    final w = math.max(1.0, maxX - minX);
    final h = math.max(1.0, maxY - minY);
    final s = math.min((size.width - 4) / w, (size.height - 4) / h);
    Offset p(PlanNode n) =>
        Offset(2 + (n.xMm - minX) * s, 2 + (n.yMm - minY) * s);
    final paint = Paint()
      ..color = const Color(0xFFD8DFE0)
      ..strokeWidth = 1.1;
    for (final wall in floor.walls) {
      final a = floor.nodeById(wall.startNodeId);
      final b = floor.nodeById(wall.endNodeId);
      if (a != null && b != null) canvas.drawLine(p(a), p(b), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _MiniMapPainter oldDelegate) => true;
}

class _WallInspector extends StatelessWidget {
  const _WallInspector({
    required this.wall,
    required this.floor,
    required this.onEdit,
    required this.onResize,
    required this.onShift,
    required this.onDelete,
  });
  final PlanWall wall;
  final FloorPlan floor;
  final VoidCallback onEdit;
  final VoidCallback onResize;
  final VoidCallback onShift;
  final VoidCallback onDelete;

  double get _angle {
    final a = floor.nodeById(wall.startNodeId);
    final b = floor.nodeById(wall.endNodeId);
    if (a == null || b == null) return 0;
    var d = math.atan2(b.yMm - a.yMm, b.xMm - a.xMm) * 180 / math.pi;
    if (d < 0) d += 360;
    return d;
  }

  String get _name {
    final i = math.max(0, floor.walls.indexOf(wall));
    return 'Стена ${String.fromCharCode(65 + i % 26)}${i ~/ 26 + 1}';
  }

  @override
  Widget build(BuildContext context) => Container(
        height: 66,
        margin: const EdgeInsets.fromLTRB(8, 5, 8, 0),
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: const Color(0xFF07171D),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: ZamerColors.outlineSoft),
        ),
        child: Row(
          children: [
            Container(
              width: 45,
              height: 52,
              decoration: BoxDecoration(
                color: const Color(0xFF102129),
                borderRadius: BorderRadius.circular(7),
                border: Border.all(color: ZamerColors.outlineSoft),
              ),
              child: const CustomPaint(painter: _WallPreviewPainter()),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Column(
                children: [
                  SizedBox(
                    height: 21,
                    child: Row(
                      children: [
                        Text(
                          _name,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Spacer(),
                        PopupMenuButton<String>(
                          tooltip: 'Действия со стеной',
                          padding: EdgeInsets.zero,
                          iconSize: 17,
                          iconColor: ZamerColors.textSecondary,
                          onSelected: (value) {
                            if (value == 'edit') onEdit();
                            if (value == 'resize') onResize();
                            if (value == 'shift') onShift();
                            if (value == 'delete') onDelete();
                          },
                          itemBuilder: (context) => const [
                            PopupMenuItem(
                              value: 'edit',
                              child: Text('Изменить стену'),
                            ),
                            PopupMenuItem(
                              value: 'resize',
                              child: Text('Изменить длину'),
                            ),
                            PopupMenuItem(
                              value: 'shift',
                              child: Text('Сдвинуть стену'),
                            ),
                            PopupMenuItem(
                              value: 'delete',
                              child: Text('Удалить стену'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Row(
                      children: [
                        _metric(
                          'Длина по оси',
                          '${floor.wallLengthMm(wall).round()} мм',
                          onTap: onResize,
                        ),
                        _metric('Угол', '${_angle.round()}°'),
                        _metric('Толщина', '${wall.thicknessMm.round()} мм'),
                        _metric(
                          'Высота',
                          '${(wall.heightOverrideMm ?? floor.defaultHeightMm).round()} мм',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _metric(String label, String value, {VoidCallback? onTap}) => Expanded(
        child: InkWell(
          key: label == 'Длина по оси' ? const ValueKey('selected-wall-length') : null,
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: Container(
          margin: const EdgeInsets.only(right: 4),
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
          decoration: BoxDecoration(
            color: const Color(0xFF0D2028),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: ZamerColors.outlineSoft),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                label,
                maxLines: 1,
                style: const TextStyle(
                  color: ZamerColors.textMuted,
                  fontSize: 6.7,
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.fade,
                      softWrap: false,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 8.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  if (onTap != null)
                    const Icon(
                      Icons.edit_outlined,
                      size: 9,
                      color: ZamerColors.accent,
                    ),
                ],
              ),
            ],
          ),
        ),
        ),
      );
}

class _WallPreviewPainter extends CustomPainter {
  const _WallPreviewPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final side = Paint()..color = const Color(0xFF68727A);
    final front = Paint()..color = const Color(0xFFD6D7D3);
    final top = Paint()..color = const Color(0xFFF0F0EC);
    final p = Path()
      ..moveTo(12, 12)
      ..lineTo(size.width - 10, 5)
      ..lineTo(size.width - 10, size.height - 10)
      ..lineTo(12, size.height - 4)
      ..close();
    canvas.drawPath(p, front);
    canvas.drawPath(
      Path()
        ..moveTo(6, 17)
        ..lineTo(12, 12)
        ..lineTo(12, size.height - 4)
        ..lineTo(6, size.height - 10)
        ..close(),
      side,
    );
    canvas.drawPath(
      Path()
        ..moveTo(6, 17)
        ..lineTo(12, 12)
        ..lineTo(size.width - 10, 5)
        ..lineTo(size.width - 16, 10)
        ..close(),
      top,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _MaterialPanel extends StatelessWidget {
  const _MaterialPanel({
    required this.category,
    required this.selectedRoomName,
    required this.selectedMaterialId,
    required this.selectionMode,
    required this.expanded,
    required this.onToggle,
    required this.onCategory,
    required this.onApply,
    required this.onOpenMaterials,
  });

  final String category;
  final String? selectedRoomName;
  final String? selectedMaterialId;
  final bool selectionMode;
  final bool expanded;
  final VoidCallback onToggle;
  final ValueChanged<String> onCategory;
  final ValueChanged<VisualMaterialPreset> onApply;
  final VoidCallback onOpenMaterials;

  static const _categories = ['Пол', 'Стены'];

  List<VisualMaterialPreset> get _materials =>
      category == 'Пол'
          ? MaterialCatalog.floorFinishes
          : MaterialCatalog.wallFinishes;

  @override
  Widget build(BuildContext context) {
    final materials = _materials;
    final roomLabel = selectedRoomName == null
        ? 'Нажмите на помещение на плане'
        : 'Помещение: $selectedRoomName';
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      height: expanded ? 132 : 38,
      margin: const EdgeInsets.fromLTRB(8, 5, 8, 6),
      decoration: BoxDecoration(
        color: const Color(0xFF07171D),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: ZamerColors.outlineSoft),
      ),
      child: Column(
        children: [
          SizedBox(
            height: 32,
            child: Row(
              children: [
                for (final item in _categories)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: Material(
                        color: item == category
                            ? ZamerColors.accent
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(6),
                        child: InkWell(
                          onTap: () => onCategory(item),
                          borderRadius: BorderRadius.circular(6),
                          child: Center(
                            child: Text(
                              item,
                              maxLines: 1,
                              overflow: TextOverflow.fade,
                              style: TextStyle(
                                color: item == category
                                    ? ZamerColors.accentInk
                                    : ZamerColors.textSecondary,
                                fontSize: 8.2,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                IconButton(
                  tooltip: expanded ? 'Скрыть материалы' : 'Показать материалы',
                  onPressed: onToggle,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 34,
                    height: 30,
                  ),
                  icon: Icon(
                    expanded
                        ? Icons.keyboard_arrow_down_rounded
                        : Icons.keyboard_arrow_up_rounded,
                    size: 18,
                    color: ZamerColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          if (expanded) SizedBox(
            height: 19,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 7),
              child: Row(
                children: [
                  Icon(
                    selectedRoomName == null
                        ? Icons.touch_app_outlined
                        : Icons.check_circle_rounded,
                    size: 11,
                    color: selectedRoomName == null
                        ? ZamerColors.textMuted
                        : ZamerColors.accent,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      roomLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: selectionMode
                            ? ZamerColors.textPrimary
                            : ZamerColors.textMuted,
                        fontSize: 7.2,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: onOpenMaterials,
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 3),
                      child: Icon(
                        Icons.open_in_new_rounded,
                        size: 11,
                        color: ZamerColors.textMuted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (expanded) Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(5, 1, 5, 5),
              scrollDirection: Axis.horizontal,
              itemCount: materials.length,
              separatorBuilder: (_, __) => const SizedBox(width: 5),
              itemBuilder: (context, index) {
                final material = materials[index];
                return _MaterialCard(
                  material: material,
                  onTap: () => onApply(material),
                  selected: material.id == selectedMaterialId,
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _MaterialCard extends StatelessWidget {
  const _MaterialCard({
    required this.material,
    required this.onTap,
    required this.selected,
  });
  final VisualMaterialPreset material;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(7),
        child: Container(
          width: 68,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: const Color(0xFF0B1D24),
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: selected ? ZamerColors.accent : ZamerColors.outlineSoft,
              width: selected ? 1.6 : 1,
            ),
          ),
          child: Column(
            children: [
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: material.color,
                    borderRadius: BorderRadius.circular(5),
                    image: material.textureAsset == null
                        ? null
                        : DecorationImage(
                            image: AssetImage(material.textureAsset!),
                            fit: BoxFit.cover,
                            filterQuality: FilterQuality.high,
                          ),
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                material.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: selected
                      ? ZamerColors.textPrimary
                      : ZamerColors.textSecondary,
                  fontSize: 6.5,
                  height: 1.05,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      );
}

class _PlanEditPreview extends CustomPainter {
  _PlanEditPreview(this.floor,this.original);
  final FloorPlan floor,original;
  @override
  void paint(Canvas canvas,Size size){
    if(floor.nodes.isEmpty&&floor.planObjects.isEmpty)return;
    final nodes={for(final n in floor.nodes)n.id:Offset(n.xMm,n.yMm)};
    final old={for(final n in original.nodes)n.id:Offset(n.xMm,n.yMm)};
    final ids=original.walls.map((w)=>w.id).toSet();
    final first=nodes.values.firstOrNull??Offset(floor.planObjects.first.xMm,floor.planObjects.first.yMm);
    var box=Rect.fromPoints(first,first);
    for(final o in floor.planObjects){
      final r=math.sqrt(o.widthMm*o.widthMm+o.depthMm*o.depthMm)*.5;
      box=box.expandToInclude(Rect.fromCircle(center:Offset(o.xMm,o.yMm),radius:r));
    }
    for(final p in nodes.values){box=box.expandToInclude(Rect.fromPoints(p,p));}
    final scale=math.min((size.width-22)/math.max(1.0,box.width),(size.height-22)/math.max(1.0,box.height));
    Offset map(Offset p)=>size.center(Offset.zero)+(p-box.center)*scale;
    for(final w in floor.walls){
      final a=nodes[w.startNodeId],b=nodes[w.endNodeId];
      if(a==null||b==null)continue;
      final changed=!ids.contains(w.id)||old[w.startNodeId]!=a||old[w.endNodeId]!=b;
      canvas.drawLine(map(a),map(b),Paint()..color=changed?ZamerColors.accent:Colors.grey..strokeWidth=(scale*w.thicknessMm).clamp(1.5,10.0).toDouble());
    }
    for(final o in floor.planObjects.where((o)=>o.catalogId.startsWith('architecture.'))){
      final p=map(Offset(o.xMm,o.yMm));
      canvas.save();canvas.translate(p.dx,p.dy);canvas.rotate(o.rotationDeg*math.pi/180);
      final ink=Paint()..color=ZamerColors.accent;
      if(o.catalogId=='architecture.1'){canvas.drawCircle(Offset.zero,o.widthMm*scale*.5,ink);}
      else{canvas.drawRect(Rect.fromCenter(center:Offset.zero,width:o.widthMm*scale,height:o.depthMm*scale),ink);}
      canvas.restore();
    }
    for(final n in nodes.entries){
      if(!old.containsKey(n.key))canvas.drawCircle(map(n.value),3,Paint()..color=Colors.white);
    }
  }
  @override bool shouldRepaint(_PlanEditPreview old)=>old.floor!=floor;
}

class _WallEntryStats {
  final clock = Stopwatch();
  int manual = 0, spoken = 0, rejected = 0, closures = 0;
  bool enabled = false;
  String get elapsed {
    final t = clock.elapsed;
    return '${t.inMinutes}:${(t.inSeconds % 60).toString().padLeft(2, "0")}';
  }
  String get summary => 'Ввод стен · $elapsed · вручную $manual · голосом $spoken'
      ' · замыканий $closures · отклонено $rejected';
}

class _SideEntry extends StatefulWidget {
  final _WallEntryStats stats;
  const _SideEntry({required this.stats, required this.inside, required this.initialAngle, this.hint,
    required this.segment, required this.remaining, required this.finished,
    required this.submit});
  final bool inside;
  final double initialAngle;
  final double? hint;
  final int Function() segment;
  final double? Function() remaining;
  final bool Function() finished;
  final Future<String?> Function(double? length, double degrees, bool entered) submit;

  @override
  State<_SideEntry> createState() => _SideEntryState();
}

class _SideEntryState extends State<_SideEntry> {
  late final length = TextEditingController(text: widget.hint?.round().toString());
  late final angle = TextEditingController(text: widget.initialAngle.toStringAsFixed(2));
  final input = FocusNode();
  bool entered = false;
  MeterUnit meter=MeterUnit.manual;
  @override
  void initState() {
    super.initState();
    length.selection = TextSelection(baseOffset: 0, extentOffset: length.text.length);
  }
  String? error;
  bool busy = false;

  @override
  void dispose() {
    ticker?.cancel();
    widget.stats.clock.stop();
    length.dispose();
    angle.dispose();
    input.dispose();
    super.dispose();
  }

  static const voice = MethodChannel('ru.zamer/measure_voice');
  bool listening = false, byVoice = false;
  Timer? ticker;

  void startTimer() {
    final stats = widget.stats;
    if (stats.enabled) return;
    setState(() {
      stats.enabled = true;
      stats.clock.start();
    });
    ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> dictate() async {
    if (listening || busy) return;
    setState(() { listening = true; error = null; });
    input.unfocus();
    try {
      while (mounted) {
        final phrase = await voice.invokeMethod<String>('dictateLength');
        if (!mounted || phrase == null || ModalRoute.of(context)?.isCurrent != true) return;
        final mm = SpokenDimension.parse(phrase);
        final choice = await showDialog<String>(context: context, builder: (ctx) => AlertDialog(
          title: Text(mm == null ? 'Уточните размер' : '$mm мм'),
          content: SingleChildScrollView(child: Text([
            if (phrase.trim().isNotEmpty) '«$phrase»',
            if (mm == null) 'Назовите длину с единицей, например «80 миллиметров».',
          ].join('\n'))),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, 'retry'), child: const Text('Повторить')),
            TextButton(onPressed: () => Navigator.pop(ctx, 'edit'), child: const Text('Вручную')),
            if (mm != null) FilledButton(onPressed: () => Navigator.pop(ctx, 'use'),
                child: const Text('Подставить')),
          ],
        ));
        if (!mounted || choice == null) return;
        if (choice == 'retry') continue;
        if (mm != null && choice == 'use') {
          length.text = mm.toString();
          entered = true;
          byVoice = true;
        }
        length.selection = TextSelection(baseOffset: 0, extentOffset: length.text.length);
        return;
      }
    } on PlatformException {
      if (mounted) error = 'Голосовой ввод недоступен. Введите длину вручную.';
    } on MissingPluginException {
      if (mounted) error = 'Нет распознавания речи. Введите длину вручную.';
    } finally {
      if (mounted) {
        setState(() => listening = false);
        input.requestFocus();
      }
    }
  }

  Future<void> add({double? direction, bool close = false, bool next = false}) async {
    if (busy || listening) return;
    final mm = readingMm(length.text,metres:meter==MeterUnit.metres&&!byVoice);
    final bearing = direction ?? double.tryParse(angle.text.trim().replaceAll(',', '.'));
    if (!close && (mm == null || !mm.isFinite || mm < minWallMm ||
        mm > WallDrawingService.maximumLengthMm || bearing == null || !bearing.isFinite)) {
      if (widget.stats.enabled) widget.stats.rejected++;
      setState(() => error = 'Введите длину от 1 до 100 000 мм и угол');
      return;
    }
    setState(() { busy = true; error = null; });
    final warning = await widget.submit(close ? null : mm, bearing ?? 0, entered && !close);
    if (!mounted) return;
    final stats = widget.stats;
    if (stats.enabled) {
      if (warning != null) {
        stats.rejected++;
      } else if (close) {
        stats.closures++;
      } else if (byVoice) {
        stats.spoken++;
      } else {
        stats.manual++;
      }
    }
    if(warning==null)HapticFeedback.selectionClick();
    if (warning == null && (!next || widget.finished())) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      busy = false;
      error = warning;
      if (warning == null) {
        byVoice = false;
        length.clear();
        entered = false;
        if (direction != null) angle.text = direction.toStringAsFixed(0);
      }
    });
    input.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final remaining = widget.remaining();
    return SafeArea(top: false, child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.viewInsetsOf(context).bottom + 14),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Expanded(child: Text('Стена ${widget.segment() + 1} · ${widget.inside ? "от угла до угла" : "по оси"}',
            style: Theme.of(context).textTheme.titleMedium)),
          MeterButton(unit:meter,onChanged:(value){
            setState((){meter=value;length.clear();entered=false;byVoice=false;});
            input.requestFocus();
          }),
          if (widget.stats.enabled) Text(widget.stats.elapsed)
          else IconButton(tooltip: 'Засечь время ввода стен',
              onPressed: startTimer, icon: const Icon(Icons.timer_outlined)),
        ]),
        const SizedBox(height: 4),
        Row(children: [
          Expanded(flex: 3, child: TextField(
            key: const ValueKey('wall-build-length-mm'), controller: length,
            focusNode: input, autofocus: true, onChanged: (_) { entered = true; byVoice = false; },
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textInputAction: TextInputAction.next,
            // Do not hand focus to the angle field or dismiss the keyboard
            // before the validated wall transaction has completed.
            onEditingComplete: () {},
            onSubmitted: (_) => add(next: true),
            decoration: InputDecoration(labelText: meter==MeterUnit.metres&&!byVoice?'Дальномер, м':'Длина, мм',
              suffixIcon: IconButton(key: const ValueKey('voice-length'),
                tooltip: 'Продиктовать длину', onPressed: busy || listening ? null : dictate,
                icon: const Icon(Icons.mic_none_rounded))),
          )),
          const SizedBox(width: 8),
          Expanded(flex: 2, child: TextField(
            key: const ValueKey('wall-build-angle-deg'), controller: angle,
            keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
            textInputAction: TextInputAction.next,
            onEditingComplete: () {},
            onSubmitted: (_) => add(next: true),
            decoration: const InputDecoration(labelText: 'Угол, °'),
          )),
        ]),
        if (error != null) Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        const SizedBox(height: 8),
        const Text('Стрелка — добавить стену. «Далее» — по указанному углу.'),
        Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
          for (final (bearing, icon, name) in [
            (180, Icons.arrow_back, 'Влево'), (-90, Icons.arrow_upward, 'Вверх'),
            (90, Icons.arrow_downward, 'Вниз'), (0, Icons.arrow_forward, 'Вправо'),
          ])
            IconButton.filledTonal(key: ValueKey('side-$bearing'), tooltip: name, icon: Icon(icon),
              onPressed: busy ? null : () => add(direction: bearing.toDouble(), next: true)),
        ]),
        Wrap(alignment: WrapAlignment.center, spacing: 10, children: [
          if (remaining != null)
            TextButton(key: const ValueKey('close-inside-run'),
              onPressed: busy ? null : () => add(close: true),
              child: Text('Замкнуть · ${remaining.toStringAsFixed(1)} мм')),
          FilledButton(key: const ValueKey('wall-build-next'),
            onPressed: busy ? null : () => add(next: true),
            child: const Text('Далее')),
          TextButton(key: const ValueKey('wall-build-apply'),
            onPressed: busy ? null : () => add(),
            child: const Text('Построить и к плану')),
        ]),
        TextButton(onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('К плану')),
      ]),
    ));
  }
}

class _RoomFlash extends CustomPainter{
  const _RoomFlash(this.face,this.origin,this.scale,this.amount);
  final RoomFace face;final Offset origin;final double scale,amount;
  @override
  void paint(Canvas canvas,Size size){
    if(face.innerPolygon.isEmpty)return;
    canvas.drawPath(Path()..addPolygon([for(final pt in face.innerPolygon)origin+Offset(pt.x,pt.y)*scale],true),
      Paint()..color=const Color(0xffefb16b).withValues(alpha:.28*amount));
  }
  @override
  bool shouldRepaint(_RoomFlash old)=>true;
}
