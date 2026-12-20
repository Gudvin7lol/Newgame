import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import '../widgets/electrical_p43.dart';
import '../widgets/electrical_photos.dart';
import '../widgets/electrical_rack.dart';
import '../services/electrical_job.dart';
import '../widgets/electrical_job.dart';
import '../services/electrical_p36.dart';
import '../widgets/electrical_p36.dart';
import '../widgets/electrical_dashboard.dart';
import '../widgets/electrical_interactive.dart';
import '../services/electrical_trace.dart';
import '../services/electrical_route_bend.dart';
import '../widgets/electrical_route_bend.dart';

import '../models/models.dart';
import '../models/electrical_mounting.dart';
import '../models/electrical_design_draft.dart';
import '../services/electrical_design_engine.dart';
import '../services/electrical_din_layout.dart';
import '../widgets/electrical_din_view.dart';
import '../services/electrical_panel_catalog.dart';
import '../widgets/electrical_panel_view.dart';
import '../services/electrical_generation.dart';
import '../services/electrical_route_service.dart';
import '../widgets/electrical_generation_bar.dart';
import '../services/electrical_schemes.dart';
import '../widgets/electrical_schemes.dart';
import '../services/electrical_auto_groups.dart';
import '../widgets/electrical_auto_groups_view.dart';
import '../widgets/electrical_consumer_draft_editor.dart';
import '../services/electrical_mounting_service.dart';
import '../services/electrical_frame_geometry.dart';
import '../services/electrical_device_catalog.dart' as variants;
import '../services/electrical_room_geometry.dart';
import '../services/electrical_batch_edit.dart';
import '../services/electrical_mechanism_edit.dart';
import '../services/electrical_light_control_service.dart';
import '../services/electrical_key_draft.dart';
import '../services/electrical_light_rooms.dart';
import '../services/electrical_light_review.dart';
import '../widgets/electrical_light_review_sheet.dart';
import '../widgets/electrical_multiway_picker.dart';
import '../services/electrical_plan_tools.dart';
import '../widgets/electrical_auto_routes_view.dart';
import '../services/electrical_snap_service.dart';
import '../widgets/electrical_mounting_editor.dart';
import '../widgets/electrical_point_properties.dart';
import '../widgets/electrical_compact_inspector.dart';
import '../widgets/electrical_junction_editor.dart';
import '../models/electrical_network.dart';
import '../services/electrical_junction_edit_service.dart';
import '../services/geometry_service.dart';
import '../widgets/electrical_plan_painter.dart';
import '../widgets/electrical_icon_assets.dart';
import '../design_system/zamer_electric_glass.dart';
import '../design_system/zamer_tokens.dart';
import '../widgets/electrical_cable_journal_sheet.dart';
import '../widgets/electrical_crossing_sheet.dart';
import '../widgets/electrical_wall_elevation_screen.dart';
import '../widgets/electrical_lab_elevation_screen.dart';
import '../widgets/electrical_wall_face_screen.dart';
import '../models/electrical_wall_face.dart';
import '../models/electrical_finished_reveal.dart';
import '../services/electrical_opening_reveal_service.dart';
import '../services/electrical_datum_assignment_service.dart';
import '../services/electrical_dimension_edit.dart';
import '../services/electrical_wall_datum_service.dart';
import '../services/electrical_wall_face_service.dart';
import '../widgets/cad_plan_painter.dart';
import '../services/plan_visibility_service.dart';
import '../services/plan_viewport_link.dart';
import '../services/electrical_board_draft_service.dart';

enum ElectricalMode { add, wire, select }
enum _LightPick { single, rooms, test }

/// Three task-level surfaces. Editing action (add/wire/select) stays separate.
enum ElectricalWorkspaceView { pointsRoutes, loads, board }
enum ElectricalBoardView { layout, wiring, checks }

class ElectricalScreen extends StatefulWidget {
  const ElectricalScreen({
    super.key,
    required this.floor,
    required this.onChanged,
    this.requestedMode,
    this.requestedType,
    this.initialWorkspaceView = ElectricalWorkspaceView.pointsRoutes,
    this.onWorkspaceViewChanged,
    this.embedded = false,
    this.labCompactUi = false,
    this.sharedViewport,
    this.viewportActive = true,
  });
  final FloorPlan floor;
  final Future<void> Function() onChanged;
  final ElectricalWorkspaceView initialWorkspaceView;
  final ValueChanged<ElectricalWorkspaceView>? onWorkspaceViewChanged;
  final ElectricalMode? requestedMode;
  final ElectricalPointType? requestedType;
  final bool embedded;
  final bool labCompactUi;
  final ValueNotifier<PlanViewportSnapshot?>? sharedViewport;
  final bool viewportActive;

  @override
  State<ElectricalScreen> createState() => _ElectricalScreenState();
}

class _ElectricalScreenState extends State<ElectricalScreen> with TickerProviderStateMixin {
  String? _startLine;
  void _photos([String? target])=>showSitePhotos(context,ElectricalJob(widget.floor),target:target);
  late final AnimationController _reveal;
  RackSession? _rack;
  ElectricalJob? _job;
  void _animatePlan(){
    if(MediaQuery.disableAnimationsOf(context)){_reveal.value=1;}else{_reveal.forward(from:0);}
  }
  void _openRack(){
    final s=RackSession(widget.floor);
    _openInline(()=>_rack=s);
  }
  void _openJob(int tab){
    final job=ElectricalJob(widget.floor)..tab=tab;
    _openInline(()=>_job=job);
    _animatePlan();
  }
  Future<void> _saveRack()async{
    try{
      final layout=_rack!.din;
      final next=FloorPlan.fromJson(widget.floor.toJson())..electricalDesignDraft=layout.apply();
      await _commitPlan(next);
      if(mounted && _rack==null){
        setState(()=>_workspaceView=ElectricalWorkspaceView.board);
        widget.onWorkspaceViewChanged?.call(_workspaceView);
      }
    }on FormatException catch(e){_notice(e.message);}
  }
  Future<void> _saveJob()async{
    try{await _commitPlan(_job!.apply());}
    on FormatException catch(e){_notice(e.message);}
  }
  ElectricalMode _mode = ElectricalMode.add;
  ElectricalWorkspaceView _workspaceView = ElectricalWorkspaceView.pointsRoutes;
  ElectricalBoardView _boardView = ElectricalBoardView.layout;
  String? _visitedLine;
  ElectricalWorkspaceView? _visitedFrom;

  void _locateLine(PanelPlan panel,int i,String id){
    if(panel.before!=jsonEncode(widget.floor.toJson())) {
      _notice('План изменился. Выбери группу заново.');
      return;
    }
    final line=panel.lines[i];
    if(!line.pointIds.contains(id)) return;
    setState((){
      _visitedFrom=_workspaceView;
      _visitedLine=line.id;
      _selectedId=id;
      _measurePoint=_measureCable=_wireStartId=_routeCircuitFilterId=null;
      _labMulti=_addArcOpen=false;
      _labSelection.clear();
      _camera=null;
      _mode=ElectricalMode.select;
      _workspaceView=ElectricalWorkspaceView.pointsRoutes;
      for(final point in widget.floor.electricalPoints){
        if(line.pointIds.contains(point.id)) _revealLabType(point.type);
      }
      if(CableTrace(widget.floor,id).cables.isNotEmpty) _show3dRoutes=true;
    });
    widget.onWorkspaceViewChanged?.call(_workspaceView);
  }

  Widget _directory(PanelPlan panel,{ElectricalDinLayout? din})=>CircuitDirectory(
    data:panel,din:din,locate:(i,id)=>_locateLine(panel,i,id),
    load:_editConsumerDraftDirect,device:(i)=>_editDevice(panel,i),
    phase:(i)=>_selectManualPhase(panel.lines[i]));

  Widget _lineStepper(ElectricalLineProposal line,int index,ElectricalPoint point){
    final ids=line.pointIds;
    final n=ids.indexOf(point.id);
    void step(int by)=>setState((){
      _selectedId=ids[(n+by)%ids.length];
      _measurePoint=_measureCable=null;
    });
    return Row(children:[
      Expanded(child:Align(alignment:Alignment.centerLeft,child:TextButton.icon(
        key:const ValueKey('line-return'),icon:const Icon(Icons.arrow_back,size:16),
        label:Text(_visitedFrom==ElectricalWorkspaceView.board?'К щиту':'К нагрузкам'),
        onPressed:(){
          setState((){
            _workspaceView=_visitedFrom??ElectricalWorkspaceView.loads;
            _visitedLine=null;
            _selectedId=null;
          });
          widget.onWorkspaceViewChanged?.call(_workspaceView);
        }))),
      if(ids.length>1)IconButton(icon:const Icon(Icons.chevron_left),onPressed:()=>step(-1)),
      Text('C${index+1} · ${n+1}/${ids.length}',style:ZamerTypography.caption),
      if(ids.length>1) IconButton(key:const ValueKey('line-next'),icon:const Icon(Icons.chevron_right),onPressed:()=>step(1)),
    ]);
  }
  bool _addArcOpen = false;
  int _fanOuterIndex = 0;
  double _fanScrollAccumulation = 0;
  late final AnimationController _labArcScroll;
  Offset _labArcTangent = Offset.zero;
  bool _ceilingBox = false, _busyPlan = false;
  PlanCableSession? _routes;
  RouteBend? _bend;
  void _editPath(String cableId,String pointId){
    try{
      final edit=RouteBend(widget.floor,cableId,pointId);
      final camera=_camera;
      _openInline((){
        _bend=edit;
        _camera=camera;
      });
    }on FormatException catch(e){_notice(e.message);}
  }
  ElectricalPoint? _pairNext;
  String? _inlineBefore, _wireSpec;
  List<ElectricalPoint>? _boxes;
  ElectricalWorkspaceView? _inlineBack;
  ElectricalGeneration? _generation;
  bool _signalMode=false;
  bool? _signalOnly;
  SignalPlan? _signal;
  bool get _inline => _job!=null || _rack!=null || _signalMode || _bend!=null || _generation!=null || _routes != null || _pairNext != null || _boxes != null;
  bool? get _layer=>_rack!=null?false:_signalMode?true:_inline?null:
    _visitedLine!=null && _visitedFrom==ElectricalWorkspaceView.board?false:_signalOnly;
  bool _master(String? id)=>widget.floor.electricalDesignDraft?.masters.containsKey(id)==true;

  Future<void> _masterSetup(ElectricalPoint point)async{
    final before=jsonEncode(widget.floor.toJson());
    final groups=ElectricalLightControlService.validGroups(widget.floor);
    final old=widget.floor.electricalDesignDraft?.masters[point.id];
    final picked={...?old};
    var all=picked.isEmpty;
    final result=await showModalBottomSheet<String>(context:context,useSafeArea:true,showDragHandle:true,
      builder:(ctx)=>StatefulBuilder(builder:(ctx,refresh)=>SafeArea(child:ListView(shrinkWrap:true,
        padding:const EdgeInsets.fromLTRB(18,0,18,14),children:[
          Text('Мастер-выключатель',style:Theme.of(ctx).textTheme.titleLarge),
          const Text('В тесте одно нажатие гасит выбранный свет. Если всё погашено, включает его. Розетки не затрагиваются.'),
          const Text('В щите появится управление светом. Подбор контактора или реле и защиты требует проверки.',style:TextStyle(fontSize:12)),
          SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Все группы, включая новые'),value:all,
            onChanged:(v)=>refresh((){all=v;if(!v && picked.isEmpty)picked.addAll(groups.map((g)=>g.id));})),
          if(!all)for(final g in groups)CheckboxListTile(contentPadding:EdgeInsets.zero,title:Text(g.name),
            value:picked.contains(g.id),onChanged:(v)=>refresh((){if(v==true){picked.add(g.id);}else{picked.remove(g.id);}})),
          if(groups.isEmpty)const Text('Подключи свет к обычным выключателям, чтобы проверить мастер.'),
          FilledButton(key:const ValueKey('master-save'),onPressed:!all&&!groups.any((g)=>picked.contains(g.id))?null:
            ()=>Navigator.pop(ctx,'save'),child:const Text('Сохранить')),
          if(old!=null)TextButton(onPressed:()=>Navigator.pop(ctx,'remove'),child:const Text('Вернуть обычную клавишу')),
        ]))));
    if(result==null||!mounted)return;
    if(before!=jsonEncode(widget.floor.toJson())){_notice('План изменился. Выбери выключатель заново.');return;}
    final next=FloorPlan.fromJson(widget.floor.toJson());
    final design=next.electricalDesignDraft??=ElectricalDesignDraft();
    if(result=='remove'){design.masters.remove(point.id);}else{
      design.masters[point.id]=all?<String>[]:groups.where((g)=>picked.contains(g.id)).map((g)=>g.id).toList();
    }
    await _commitPlan(next,selected:point.id);
  }

  void _pressMaster(String id){
    HapticFeedback.selectionClick();
    final targets=MasterLight.targets(widget.floor,id);
    _activeLightGroups=MasterLight.toggle(_activeLightGroups,targets);
    _rockers.removeWhere((r)=>targets.contains(r.$1));
    for(final g in widget.floor.lightGroups.where((g)=>targets.contains(g.id)&&_activeLightGroups.contains(g.id))){
      _rockers.add((g.id,g.pointId,g.channel));
    }
  }
  final GlobalKey _planCanvasKey = GlobalKey();
  final GlobalKey _fanGeometryKey = GlobalKey();
  Offset? _placingAt;
  ElectricalPointType _type = ElectricalPointType.socket;
  String _cable = 'ВВГнг-LS 3×1.5';
  String _routeMode = 'orthogonal';
  String? _wireStartId;
  String? _selectedId;
  bool _lightPreview=false;
  final _rockers=<(String,String,int)>{};
  String? _measurePoint,_measureCable;
  (bool,bool,bool)? _routeLayers;
  Widget _lampHalo(ElectricalPoint point,_Tx tx,double target){
    final center=tx.origin+Offset(point.xMm*tx.scale,point.yMm*tx.scale)
      + ElectricalRoomGeometry.markerOffset(widget.floor,point,tx.scale);
    final radius=(tx.scale*800).clamp(44.0,115.0).toDouble();
    return Positioned(key:ValueKey('halo-${point.id}'),left:center.dx-radius,top:center.dy-radius,
      width:radius*2,height:radius*2,child:IgnorePointer(child:RepaintBoundary(
        child:TweenAnimationBuilder<double>(
          duration:MediaQuery.disableAnimationsOf(context)?Duration.zero:const Duration(milliseconds:330),
          curve:Curves.easeOutCubic,tween:Tween(begin:0.0,end:target.clamp(0.0,1.0).toDouble()),
          builder:(_,level,child)=>level<=0?const SizedBox.shrink():DecoratedBox(
            key:ValueKey('glow-${point.id}'),
            decoration:BoxDecoration(gradient:RadialGradient(radius:.12+.38*level,stops:const [0,.45,1],
              colors:[const Color(0xffffd45a).withValues(alpha:.70*level),
                const Color(0xffffd45a).withValues(alpha:.33*level),const Color(0x00ffd45a)]))),
        ))));
  }
  void _clickKey(ElectricalLightGroup group,ElectricalLightControlRef ref){
    final id=(group.id,ref.pointId,ref.channel);
    if(!_rockers.add(id)) _rockers.remove(id);
    _activeLightGroups=ElectricalLightControlService.actuate(widget.floor,_activeLightGroups,group.id,ref);
  }
  Widget _keysPanel(List<ElectricalLightGroup> groups){
    final names={for(final p in widget.floor.electricalPoints)p.id:_pointName(p)};
    return SizedBox(height:84,child:ListView(scrollDirection:Axis.horizontal,children:[
      for(final g in groups) for(final ref in g.controllers)
        TestRocker(key:ValueKey('rocker-${g.id}-${ref.pointId}-${ref.channel}'),
          down:_rockers.contains((g.id,ref.pointId,ref.channel)),on:_activeLightGroups.contains(g.id),
          label:'${names[ref.pointId]??g.name} · ${ref.channel}',
          press:(){
            HapticFeedback.selectionClick();
            setState((){
              _previewControllerId=ref.pointId;
              _previewLampId=null;
              _clickKey(g,ref);
            });
          }),
    ]));
  }
  Widget _routeEye(){
    final visible=_show3dRoutes||_showLegacyLines||_showCrossings;
    return IconButton(key:const ValueKey('quick-routes'),tooltip:visible?'Скрыть трассы':'Показать трассы',
      color:visible?ZamerColors.accent:null,
      icon:AnimatedSwitcher(duration:const Duration(milliseconds:170),child:Icon(
        visible?Icons.visibility_outlined:Icons.visibility_off_outlined,key:ValueKey(visible),size:20)),
      onPressed:()=>setState((){
        if(visible){
          _routeLayers=(_show3dRoutes,_showLegacyLines,_showCrossings);
          _show3dRoutes=_showLegacyLines=_showCrossings=false;
          _measurePoint=null;
        }else{
          _show3dRoutes=_routeLayers?.$1??true;
          _animatePlan();
          _showLegacyLines=_routeLayers?.$2??widget.floor.electricalRuns.isNotEmpty;
          _showCrossings=_routeLayers?.$3??false;
          _routeLayers=null;
        }
      }));
  }
  Widget _cableBar(CableTrace trace,ElectricalPoint point){
    final c=trace.current(_measureCable)!;
    final path=trace.routes[c.id]!;
    final measuring=_measurePoint==point.id;
    String name(String id){
      final p=widget.floor.electricalPoints.where((p)=>p.id==id).firstOrNull;
      return p==null?'?':_pointName(p);
    }
    return AnimatedSize(duration:const Duration(milliseconds:200),alignment:Alignment.topCenter,
      child:Column(children:[
        Row(children:[
          Expanded(child:Text(measuring?'${name(c.fromPointId)} → ${name(c.toPointId)}':
            'Трассы группы · ${trace.cables.length}',style:ZamerTypography.caption,maxLines:1,overflow:TextOverflow.ellipsis)),
          IconButton(key:const ValueKey('route-photo'),tooltip:'Фото кабеля',
            onPressed:()=>_photos('c:${c.id}'),icon:const Icon(Icons.add_a_photo_outlined,size:19)),
          IconButton(key:const ValueKey('edit-path'),tooltip:'Изменить трассу на плане',
            onPressed:()=>_editPath(c.id,point.id),icon:const Icon(Icons.edit_road_outlined,size:20)),
          TextButton.icon(key:const ValueKey('route-measure'),icon:Icon(measuring?Icons.close:Icons.straighten,size:17),
            label:Text(measuring?'Скрыть':'Размеры'),onPressed:()=>setState((){
              _measurePoint=measuring?null:point.id;
              _measureCable=c.id;
            })),
        ]),
        if(measuring) ...[
          SizedBox(height:38,child:ListView(scrollDirection:Axis.horizontal,children:[
            for(final (n,cable) in trace.cables.indexed)
              Padding(padding:const EdgeInsets.only(right:5),child:ChoiceChip(showCheckmark:false,
                visualDensity:VisualDensity.compact,label:Text('К${widget.floor.electricalNetwork!.cables.indexOf(cable)+1} · ${PlanCables.signal.contains(cable.cableSpec)?cable.cableSpec:name(cable.toPointId)}'),
                selected:cable.id==c.id,onSelected:(_)=>setState(()=>_measureCable=cable.id))),
          ])),
          SingleChildScrollView(scrollDirection:Axis.horizontal,child:Text([
            'Старт +${path.vertices.first.zMm.round()} мм',
            for(var k=1;k<path.vertices.length;k++) CableTrace.leg(path.vertices[k-1],path.vertices[k]),
            'Финиш +${path.vertices.last.zMm.round()} мм'
          ].join('   ·   '),style:ZamerTypography.caption)),
        ],
      ]));
  }
  Set<String> _activeLightGroups=<String>{};
  final _previewDimmerLevels=<String,double>{};
  String? _previewControllerId;
  ElectricalKeyDraft? _keys;
  final _testedPoints = <String>{};
  ElectricalLightGroup? _singleDraft;
  ElectricalLightGroup? get _lightDraft => _keys?.current ?? _singleDraft;
  String? _lightBefore;
  final _singleTargets = <String>{};
  Set<String> get _lightTargets => _keys?.slots[_keys!.index] ?? _singleTargets;
  bool get _hasDraftLights => _keys?.hasLamps ?? _lightTargets.isNotEmpty;
  _LightPick _lightPick = _LightPick.single;
  ElectricalLightRooms? _lightRooms;
  bool _draftLit = false;
  final _selectionHistory = <({int key, List<Set<String>> slots})>[];
  String? _lightHint;
  String? _returnToPoint;
  bool _savingLight = false;

  ElectricalPoint? _editingLamp;
  ElectricalLightGroup? _lampTarget;
  String? _previewLampId;
  ({String? point, PlanViewportSnapshot? camera})? _pausedTest;

  bool get _inLightMode => _lightPreview || _lightDraft != null || _editingLamp != null;

  bool _previewMatches(ElectricalLightGroup group) => _previewLampId != null
      ? group.lightIds.contains(_previewLampId)
      : _previewControllerId != null && group.usesPoint(_previewControllerId!);

  bool _inLightPlan(ElectricalPoint p) {
    if (ElectricalLightControlService.isLight(p)) {
      return _editingLamp == null || p.id == _editingLamp!.id;
    }
    if (_lightDraft != null) return _lightDraft!.usesPoint(p.id);
    return p.type == ElectricalPointType.switchPoint ||
        p.modules.any((m) => m == ElectricalModuleType.switch1 || m == ElectricalModuleType.switch2);
  }

  Set<String> get _busyLights => {
    for (final g in widget.floor.lightGroups)
      if (!(_keys?.owns(g.id) ?? (g.id == _lightDraft?.id))) ...g.lightIds,
    ...?_keys?.otherLamps,
  };

  String _pointName(ElectricalPoint p) =>
      p.label.trim().isEmpty ? p.type.label : p.label.trim();

  String _keyTitle(ElectricalLightGroup group, String pointId) {
    final point = widget.floor.electricalPoints.where((p) => p.id == pointId).firstOrNull;
    if (point == null) return group.name;
    return group.controllers.where((r) => r.pointId == pointId).map((ref) {
      var index = point.mechanismRecords.indexWhere((m) => m.id == ref.mechanismId);
      if (index < 0 && point.modules.length > 1) {
        final copy = ElectricalPoint.fromJson(point.toJson());
        try {
          ElectricalMechanismEdit.initialize(copy);
          index = copy.mechanismRecords.indexWhere((m) => m.id == ref.mechanismId);
        } on FormatException {
          return 'Проверь механизм';
        }
      }
      final post = point.modules.length > 1 && index >= 0 ? 'Пост ${index+1} · ' : '';
      return '${post}Клавиша ${ref.channel}';
    }).join(' / ');
  }
  bool _labMulti = false;
  final _labSelection = <String>{};
  /// Physical cable routes and sketch lines are hidden by default.
  final _iconAssets = ElectricalIconAssets();
  bool _showMountingDimensions = false;
  bool _show3dRoutes = false;
  bool _showCrossings = false;
  bool _showLegacyLines = false;
  bool _showLights = true;
  bool _showPower = true;
  bool _showJunctions = true;
  bool _showPointLabels = true;
  bool _showLabFurniture = true;
  bool _highlightNamedGroup = false;

  Set<ElectricalPointType> get _visiblePointTypes {
    if (_inLightMode || _inline) return ElectricalPointType.values.toSet();
    final all = <ElectricalPointType>{};
    if (_showLights) all.addAll([
      ElectricalPointType.ceilingLight,
      ElectricalPointType.wallLight,
    ]);
    if (_showPower) all.addAll([
      ElectricalPointType.socket,
      ElectricalPointType.switchPoint,
      ElectricalPointType.tvSocket,
      ElectricalPointType.dataSocket,
      ElectricalPointType.frame,
      ElectricalPointType.appliance,
      ElectricalPointType.panel,
    ]);
    if (_showJunctions) all.add(ElectricalPointType.junctionBox);
    return all;
  }
  String? _routeCircuitFilterId;
  String? _dragPointId;
  bool _dragUndoPushed = false;
  String? _dragProblem;
  final _undo = <String>[];
  final _redo = <String>[];
  PlanViewportSnapshot? _camera;
  Size _viewportSize = Size.zero;
  final Map<int, Offset> _touches = <int, Offset>{};
  math.Point<double>? _pinchWorldAnchor;
  double _pinchStartDistance = 1;
  double _pinchStartScale = .1;
  bool _pinchingCamera = false;
  bool _labCameraPan = false;
  bool _labSuppressTap = false;
  String? _labDragBefore;

  @override
  void initState() {
    super.initState();
    _reveal=AnimationController(vsync:this,duration:const Duration(milliseconds:510),value:1);
    _labArcScroll = AnimationController.unbounded(vsync: this, value: 0);
    _loadIcons();
    _workspaceView = widget.initialWorkspaceView;
    _show3dRoutes = widget.labCompactUi && (widget.floor.electricalNetwork?.cables.any(
        (c) => c.route3dId != null) ?? false);
    _showLegacyLines = widget.labCompactUi && widget.floor.electricalRuns.isNotEmpty;
    _mode = widget.requestedMode ?? _mode;
    _type = widget.requestedType ?? _type;
    if (widget.embedded && widget.viewportActive) _camera = widget.sharedViewport?.value;
  }

  Future<void> _loadIcons() async {
    try {
      await _iconAssets.load();
      if (mounted) setState(() {});
    } catch (error, stack) {
      FlutterError.reportError(FlutterErrorDetails(exception: error, stack: stack,
        library: 'zamer electrical icons'));
    }
  }

  @override
  void dispose() {
    _reveal.dispose();
    _labArcScroll.dispose();
    _iconAssets.dispose();
    super.dispose();
  }

  ElectricalPlanPainter _dimensionPainter(Size size) {
    final tx = _tx(size);
    return ElectricalPlanPainter(floor: widget.floor, scale: tx.scale,
      origin: tx.origin, selectedPointId: _selectedId,
      measureCableId:_measurePoint==_selectedId && _show3dRoutes?_measureCable:null,
      showMountingDimensions: _showMountingDimensions,
      visiblePointTypes: _visiblePointTypes,
                    showPointLabels: _showPointLabels,
                    highlightNamedGroup: _highlightNamedGroup,
                    detailedMountingDimensions: widget.labCompactUi, cornerDimensions: widget.labCompactUi,
      faceMarkers: widget.labCompactUi, reservedRect: _fanRect(size));
  }

  Rect _fanRect(Size size) => widget.labCompactUi
    ? Rect.fromLTWH(size.width - (_addArcOpen ? 220 : 160),
        size.height - (_addArcOpen ? 220 : 160),
        _addArcOpen ? 208 : 148, _addArcOpen ? 208 : 148)
    : Rect.fromLTWH(
    size.width - (_addArcOpen ? 296 : 180),
    size.height - (_addArcOpen ? 292 : 180),
    _addArcOpen ? 296 : 180, _addArcOpen ? 292 : 180);

  @override
  void didUpdateWidget(covariant ElectricalScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.embedded && widget.viewportActive &&
        (!oldWidget.viewportActive || widget.sharedViewport != oldWidget.sharedViewport)) {
      _camera = widget.sharedViewport?.value;
    }
    if (widget.requestedMode != oldWidget.requestedMode &&
        widget.requestedMode != null) {
      _mode = widget.requestedMode!;
      _wireStartId = null;
    }
    if (widget.requestedType != oldWidget.requestedType &&
        widget.requestedType != null) {
      _type = widget.requestedType!;
    }
  }

  void _publishCamera() {
    if (!widget.embedded || !widget.viewportActive) return;
    final camera = _camera;
    final link = widget.sharedViewport;
    if (camera == null || !camera.valid || link == null) return;
    if (link.value case final old?) {
      if (old.nearlyEquals(camera)) return;
    }
    link.value = camera;
  }

  void _touchDown(PointerDownEvent e) {
    if (widget.labCompactUi && _touches.isEmpty) _labSuppressTap = false;
    _touches[e.pointer] = e.localPosition;
    if (_touches.length != 2 || _viewportSize.isEmpty) return;
    final points = _touches.values.toList();
    final midpoint = (points[0] + points[1]) / 2;
    final tx = _tx(_viewportSize);
    _pinchWorldAnchor = math.Point<double>(
      (midpoint.dx - tx.origin.dx) / tx.scale,
      (midpoint.dy - tx.origin.dy) / tx.scale,
    );
    _pinchStartScale = tx.scale;
    _pinchStartDistance = math.max(1, (points[1] - points[0]).distance);
    _pinchingCamera = true;
    if (widget.labCompactUi) {
      _labSuppressTap = true;
      _cancelLabGesture();
      return;
    }
    // If a second finger arrives during electrical-point dragging, restore
    // the point's previous geometry before turning this into camera pinch.
    // Otherwise a half-dragged socket can survive without an undo/save.
    if (_dragPointId != null && _dragUndoPushed && _undo.isNotEmpty) {
      final before = jsonDecode(_undo.removeLast()) as Map;
      widget.floor.restoreFrom(
        FloorPlan.fromJson(Map<String, dynamic>.from(before)));
    }
    _dragPointId = null;
    _dragUndoPushed = false;
    _dragProblem = null;
    _placingAt = null;
    _wireStartId = null;
  }

  void _touchMove(PointerMoveEvent e) {
    if (!_touches.containsKey(e.pointer)) return;
    _touches[e.pointer] = e.localPosition;
    if (!_pinchingCamera || _touches.length != 2 ||
        _pinchWorldAnchor == null || _viewportSize.isEmpty) return;
    final points = _touches.values.toList();
    final midpoint = (points[0] + points[1]) / 2;
    final spread = math.max(1, (points[1] - points[0]).distance);
    final fit = widget.labCompactUi ? _fitTx(_viewportSize).scale : .004;
    // Keep at least 85% of the fit-to-plan size, without lowering the
    // maximum detail zoom. This limit depends on the actual project bounds.
    final minimum = widget.labCompactUi ? (fit * .85).clamp(.004, .8).toDouble() : .004;
    final scale = (_pinchStartScale * spread / _pinchStartDistance)
        .clamp(minimum, .8).toDouble();
    final origin = Offset(
      midpoint.dx - _pinchWorldAnchor!.x * scale,
      midpoint.dy - _pinchWorldAnchor!.y * scale,
    );
    final center = Offset(_viewportSize.width / 2, _viewportSize.height / 2);
    final camera = PlanViewportSnapshot(
      centerXMm: (center.dx - origin.dx) / scale,
      centerYMm: (center.dy - origin.dy) / scale,
      pixelsPerMm: scale,
    );
    if (!camera.valid) return;
    setState(() => _camera = camera);
    _publishCamera();
  }

  void _touchEnd(PointerEvent e) {
    _touches.remove(e.pointer);
    if (_touches.isEmpty) {
      _pinchingCamera = false;
      _pinchWorldAnchor = null;
      _publishCamera();
    }
  }

  String _id(String p) => '$p-${DateTime.now().microsecondsSinceEpoch}';

  void _pushUndo() {
    _undo.add(jsonEncode(widget.floor.toJson()));
    if (_undo.length > 50) _undo.removeAt(0);
    _redo.clear();
  }

  Future<void> _undoAction() async {
    if (_undo.isEmpty) return;
    _redo.add(jsonEncode(widget.floor.toJson()));
    widget.floor.restoreFrom(
      FloorPlan.fromJson(
        Map<String, dynamic>.from(jsonDecode(_undo.removeLast()) as Map),
      ),
    );
    _wireStartId = null;
    _selectedId = null;
    _labSelection.clear();
    await widget.onChanged();
    if (mounted) setState(() {});
  }

  Future<void> _redoAction() async {
    if (_redo.isEmpty) return;
    _undo.add(jsonEncode(widget.floor.toJson()));
    widget.floor.restoreFrom(
      FloorPlan.fromJson(
        Map<String, dynamic>.from(jsonDecode(_redo.removeLast()) as Map),
      ),
    );
    _wireStartId = null;
    _selectedId = null;
    _labSelection.clear();
    await widget.onChanged();
    if (mounted) setState(() {});
  }

  _Tx _tx(Size size) {
    final linked = widget.embedded ? (_camera ?? widget.sharedViewport?.value)
        : widget.labCompactUi ? _camera : null;
    if (linked != null && linked.valid) {
      final scale = linked.pixelsPerMm;
      return _Tx(scale: scale, origin: Offset(
        size.width / 2 - linked.centerXMm * scale,
        size.height / 2 - linked.centerYMm * scale,
      ));
    }
    return _fitTx(size);
  }

  _Tx _fitTx(Size size) {
    final pts = <math.Point<double>>[];
    for (final n in widget.floor.nodes) pts.add(math.Point(n.xMm, n.yMm));
    for (final e in widget.floor.electricalPoints)
      pts.add(math.Point(e.xMm, e.yMm));
    if (pts.isEmpty)
      return _Tx(scale: 0.08, origin: Offset(size.width / 2, size.height / 2));
    var minX = pts.first.x,
        maxX = pts.first.x,
        minY = pts.first.y,
        maxY = pts.first.y;
    for (final p in pts.skip(1)) {
      minX = math.min(minX, p.x);
      maxX = math.max(maxX, p.x);
      minY = math.min(minY, p.y);
      maxY = math.max(maxY, p.y);
    }
    final w = math.max(1000.0, maxX - minX);
    final h = math.max(1000.0, maxY - minY);
    final scale = math.min((size.width - 36) / w, (size.height - 36) / h);
    return _Tx(
      scale: scale,
      origin: Offset(
        (size.width - w * scale) / 2 - minX * scale,
        (size.height - h * scale) / 2 - minY * scale,
      ),
    );
  }

  ElectricalPoint? _near(math.Point<double> p, double thresholdMm) {
    if (widget.labCompactUi) {
      final scale = _activePlanScale();
      return ElectricalRoomGeometry.hitMarker(widget.floor,
        widget.floor.electricalPoints.where((e) =>
            _inLightMode ? _inLightPlan(e) : _visiblePointTypes.contains(e.type)),
        Offset(p.x,p.y),scale,thresholdMm*scale,selectedId:_selectedId);
    }
    ElectricalPoint? best;
    var dBest = thresholdMm;
    for (final e in widget.floor.electricalPoints) {
      if (!_visiblePointTypes.contains(e.type)) continue;
      final dx = e.xMm - p.x;
      final dy = e.yMm - p.y;
      final d = math.sqrt(dx * dx + dy * dy);
      if (d < dBest) {
        dBest = d;
        best = e;
      }
    }
    return best;
  }

  _WallHit? _nearestWall(math.Point<double> p, {double maxDistanceMm = 550, String? lockedWallId}) {
    _WallHit? best;
    for (final wall in widget.floor.walls) {
      if (lockedWallId != null && wall.id != lockedWallId) continue;
      if (widget.labCompactUi && (wall.demolition || wall.isCurved || wall.projectLayer == ProjectLayer.demolition)) continue;
      final a = widget.floor.nodeById(wall.startNodeId);
      final b = widget.floor.nodeById(wall.endNodeId);
      if (a == null || b == null) continue;
      final dx = b.xMm - a.xMm;
      final dy = b.yMm - a.yMm;
      final l2 = dx * dx + dy * dy;
      if (l2 < 1) continue;
      final t = (((p.x - a.xMm) * dx + (p.y - a.yMm) * dy) / l2)
          .clamp(0.0, 1.0)
          .toDouble();
      final x = a.xMm + dx * t;
      final y = a.yMm + dy * t;
      final ddx = p.x - x;
      final ddy = p.y - y;
      final distance = math.sqrt(ddx * ddx + ddy * ddy);
      if (distance > maxDistanceMm) continue;
      final len = math.sqrt(l2);
      final hit = _WallHit(
        wall: wall,
        point: math.Point(x, y),
        offsetMm: len * t,
        distanceMm: distance,
      );
      if (best == null || hit.distanceMm < best.distanceMm) best = hit;
    }
    return best;
  }

  bool _hasSwitch(
    ElectricalPointType type, [
    List<ElectricalModuleType>? modules,
  ]) =>
      type == ElectricalPointType.switchPoint ||
      (modules ?? const <ElectricalModuleType>[]).any(
        (m) =>
            m == ElectricalModuleType.switch1 ||
            m == ElectricalModuleType.switch2,
      );

  _WallHit? _clearOfDoor(_WallHit hit, bool switchDevice) {
    if (!switchDevice) return hit;
    final wall = hit.wall;
    final a = widget.floor.nodeById(wall.startNodeId);
    final b = widget.floor.nodeById(wall.endNodeId);
    if (a == null || b == null) return null;
    final len = widget.floor.wallLengthMm(wall);
    double offset = hit.offsetMm;
    const clearance = 120.0;
    for (final door in wall.openings.where((o) => o.type == OpeningType.door)) {
      final before = door.offsetFromStartMm - clearance;
      final after = door.offsetFromStartMm + door.widthMm + clearance;
      if (offset >= before && offset <= after) {
        final options = [before - 1, after + 1]
            .where((v) => v >= clearance && v <= len - clearance)
            .where(
              (v) => wall.openings
                  .where((o) => o.type == OpeningType.door)
                  .every(
                    (o) =>
                        v < o.offsetFromStartMm - clearance ||
                        v > o.offsetFromStartMm + o.widthMm + clearance,
                  ),
            )
            .toList();
        if (options.isEmpty) return null;
        options.sort(
          (x, y) => (x - offset).abs().compareTo((y - offset).abs()),
        );
        offset = options.first;
      }
    }
    final t = len <= 0 ? 0.0 : offset / len;
    return _WallHit(
      wall: wall,
      point: math.Point(
        a.xMm + (b.xMm - a.xMm) * t,
        a.yMm + (b.yMm - a.yMm) * t,
      ),
      offsetMm: offset,
      distanceMm: hit.distanceMm,
    );
  }

  math.Point<double> _screenToMm(Offset p, Size size) {
    final t = _tx(size);
    return math.Point<double>(
      (p.dx - t.origin.dx) / t.scale,
      (p.dy - t.origin.dy) / t.scale,
    );
  }

  double _activePlanScale() => _viewportSize.isEmpty
      ? .08 : _tx(_viewportSize).scale;

  _WallHit _snapWallHit(_WallHit hit) {
    final wall = hit.wall;
    final a = widget.floor.nodeById(wall.startNodeId);
    final b = widget.floor.nodeById(wall.endNodeId);
    if (a == null || b == null) return hit;
    final length = widget.floor.wallLengthMm(wall);
    final station = ElectricalSnapService.wallOffset(
        widget.floor, wall, hit.offsetMm, _activePlanScale());
    if (length <= 0) return hit;
    final t = station / length;
    return _WallHit(
      wall: wall,
      point: math.Point<double>(
        a.xMm + (b.xMm - a.xMm) * t,
        a.yMm + (b.yMm - a.yMm) * t,
      ),
      offsetMm: station,
      distanceMm: hit.distanceMm,
    );
  }

  void _movePoint(ElectricalPoint point, math.Point<double> raw) {
    if (_needsWall(point.type) || (point.type == ElectricalPointType.junctionBox && point.wallId != null)) {
      final lockedWallId = widget.labCompactUi ? point.wallId : null;
      final rawHit = _nearestWall(raw, lockedWallId: lockedWallId,
          maxDistanceMm: ElectricalSnapService.captureMm(
              _activePlanScale(), capturePx: 32));
      final hit = rawHit == null
          ? null
          : _clearOfDoor(_snapWallHit(rawHit),
              _hasSwitch(point.type, point.modules));
      if (hit != null) {
        if (lockedWallId == null) point.wallSide = _sideOfWall(hit.wall, raw, point.wallSide);
        point.xMm = hit.point.x;
        point.yMm = hit.point.y;
        point.wallId = hit.wall.id;
        point.wallOffsetMm = hit.offsetMm;
      }
      return;
    }
    final guided = point.type == ElectricalPointType.ceilingLight
        ? ElectricalSnapService.light(
            widget.floor, raw, _activePlanScale(),
            movingPointId: point.id).position
        : raw;
    final step = ElectricalSnapService.stepMm(_activePlanScale());
    point.xMm = point.type == ElectricalPointType.ceilingLight
        ? guided.x : (guided.x / step).round() * step;
    point.yMm = point.type == ElectricalPointType.ceilingLight
        ? guided.y : (guided.y / step).round() * step;
    point.wallId = null;
    point.wallOffsetMm = null;
  }

  int _sideOfWall(PlanWall wall, math.Point<double> raw, int fallback) {
    // The lone face of an exterior wall must point into its room, even when
    // the tap falls on the outer half of the thick wall stroke.
    final roomEdges = GeometryService.roomFaces(widget.floor)
        .expand((room) => room.edges)
        .where((edge) => edge.wallId == wall.id)
        .toList();
    if (roomEdges.length == 1) {
      return roomEdges.single.fromNodeId == wall.startNodeId ? 1 : -1;
    }
    final a = widget.floor.nodeById(wall.startNodeId);
    final b = widget.floor.nodeById(wall.endNodeId);
    if (a == null || b == null) return fallback;
    final cross =
        (b.xMm - a.xMm) * (raw.y - a.yMm) - (b.yMm - a.yMm) * (raw.x - a.xMm);
    final length = math.sqrt(
      math.pow(b.xMm - a.xMm, 2) + math.pow(b.yMm - a.yMm, 2),
    );
    return cross.abs() < wall.thicknessMm * length * 0.6
        ? fallback
        : (cross > 0 ? 1 : -1);
  }

  void _cancelLabGesture() {
    final snapshot = _labDragBefore;
    if (snapshot != null) {
      widget.floor.restoreFrom(FloorPlan.fromJson(
        Map<String, dynamic>.from(jsonDecode(snapshot) as Map)));
    }
    setState(() {
      _bend?.end(cancel:true);
      _labDragBefore = null;
      _labCameraPan = false;
      _dragPointId = null;
      _dragUndoPushed = false;
      _dragProblem = null;
      _placingAt = null;
    });
  }

  void _labPanStart(DragStartDetails d, Size size) {
    if (_pinchingCamera || _touches.length > 1 || _labSuppressTap) return;
    final tx = _tx(size);
    final bend=_bend;
    if(bend!=null){
      if(_busyPlan)return;
      final p=(d.localPosition-tx.origin)/tx.scale;
      final hit=bend.hit(p,19/tx.scale);
      if(hit!=null){
        setState((){_labCameraPan=false;bend.begin(hit,p);});
        return;
      }
    }
    final hit = _near(_screenToMm(d.localPosition, size), 20 / tx.scale);
    final movingSelected = !_inline && !_inLightMode && !_labMulti && _mode == ElectricalMode.select &&
        hit != null && hit.id == _selectedId;
    setState(() {
      _camera = PlanViewportSnapshot(
        centerXMm: (size.width / 2 - tx.origin.dx) / tx.scale,
        centerYMm: (size.height / 2 - tx.origin.dy) / tx.scale,
        pixelsPerMm: tx.scale);
      _labCameraPan = !movingSelected;
      _dragPointId = movingSelected ? hit?.id : null;
      _labDragBefore = null;
      _dragProblem = null;
      _dragUndoPushed = false;
    });
  }

  void _labPanUpdate(DragUpdateDetails d, Size size) {
    if (_pinchingCamera || _touches.length > 1 || _labSuppressTap) return;
    if(_bend?.dragging==true){
      final tx=_tx(size);
      setState(()=>_bend!.move((d.localPosition-tx.origin)/tx.scale));
      return;
    }
    if (!_labCameraPan) {
      _dragUpdate(d, size);
      return;
    }
    final camera = _camera;
    if (camera == null || !camera.valid) return;
    setState(() => _camera = PlanViewportSnapshot(
      centerXMm: camera.centerXMm - d.delta.dx / camera.pixelsPerMm,
      centerYMm: camera.centerYMm - d.delta.dy / camera.pixelsPerMm,
      pixelsPerMm: camera.pixelsPerMm));
    _publishCamera();
  }

  Future<void> _labPanEnd(DragEndDetails d) async {
    if(_bend?.dragging==true){
      setState(()=>_bend!.end(cancel:_labSuppressTap||_pinchingCamera));
      return;
    }
    if (_labCameraPan) {
      setState(() => _labCameraPan = false);
      return;
    }
    if (_labSuppressTap || _pinchingCamera) {
      _cancelLabGesture();
      return;
    }
    await _dragEnd(d);
  }

  void _dragStart(DragStartDetails d, Size size) {
    if (_pinchingCamera || _touches.length > 1) return;
    if (_mode != ElectricalMode.select) return;
    final mm = _screenToMm(d.localPosition, size);
    final t = _tx(size);
    final point = _near(mm, math.max(160.0, 28 / math.max(t.scale, 0.001)));
    setState(() {
      _dragPointId = point?.id;
      _selectedId = point?.id;
      _dragUndoPushed = false;
      _dragProblem = null;
    });
  }

  void _dragUpdate(DragUpdateDetails d, Size size) {
    if (_pinchingCamera || _touches.length > 1) return;
    if (_mode != ElectricalMode.select || _dragPointId == null) return;
    final point = widget.floor.electricalPoints
        .where((p) => p.id == _dragPointId).firstOrNull;
    if (point == null) return;
    if (widget.labCompactUi && (point.mounting != null || point.datumAssignment != null)) {
      setState(() => _dragProblem = 'Точная монтажная база: измени числовой размер.');
      return;
    }
    // Evaluate a detached point: invalid drag frames must never mutate plan.
    final proposed = ElectricalPoint.fromJson(point.toJson());
    _movePoint(proposed, _screenToMm(d.localPosition, size));
    final issue = ElectricalFrameGeometry.placementIssue(
        widget.floor, proposed) ??
        ElectricalFrameGeometry.conflictWithFrames(widget.floor, proposed);
    if (issue != null) {
      setState(() => _dragProblem = issue);
      return;
    }
    final changed = proposed.xMm != point.xMm ||
        proposed.yMm != point.yMm ||
        proposed.wallId != point.wallId ||
        proposed.wallSide != point.wallSide ||
        proposed.wallOffsetMm != point.wallOffsetMm;
    if (!changed) {
      if (_dragProblem != null) setState(() => _dragProblem = null);
      return;
    }
    if (!_dragUndoPushed) {
      if (widget.labCompactUi) {
        _labDragBefore = jsonEncode(widget.floor.toJson());
      } else {
        _pushUndo();
      }
      _dragUndoPushed = true;
    }
    point.xMm = proposed.xMm;
    point.yMm = proposed.yMm;
    point.wallId = proposed.wallId;
    point.wallOffsetMm = proposed.wallOffsetMm;
    point.wallSide = proposed.wallSide;
    if (widget.labCompactUi) {
      point.mounting = null;
      point.datumAssignment = null;
    }
    setState(() => _dragProblem = null);
  }

  Future<void> _dragEnd(DragEndDetails d) async {
    if (_mode != ElectricalMode.select || _dragPointId == null) return;
    final error = _dragProblem;
    if (widget.labCompactUi) {
      final before = _labDragBefore;
      if (error != null) {
        _cancelLabGesture();
      } else {
        _labDragBefore = null;
        _dragPointId = null;
        _dragUndoPushed = false;
        _dragProblem = null;
        if (before != null && before != jsonEncode(widget.floor.toJson())) {
          _undo.add(before);
          if (_undo.length > 50) _undo.removeAt(0);
          _redo.clear();
          await _saveMoved();
        }
        if (mounted) setState(() {});
      }
      if (mounted && error != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Перемещение отменено: $error')));
      }
      return;
    }
    if (error != null && _dragUndoPushed && _undo.isNotEmpty) {
      final snapshot = jsonDecode(_undo.removeLast()) as Map;
      widget.floor.restoreFrom(
          FloorPlan.fromJson(Map<String, dynamic>.from(snapshot)));
    } else if (error == null && _dragUndoPushed) {
      await widget.onChanged();
    }
    if (mounted) {
      setState(() {
        _dragPointId = null;
        _dragUndoPushed = false;
        _dragProblem = null;
      });
      if (error != null) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Перемещение отменено: $error')));
      }
    }
  }

  bool _needsWall(ElectricalPointType type) => {
    ElectricalPointType.wallLight,
    ElectricalPointType.switchPoint,
    ElectricalPointType.socket,
    ElectricalPointType.tvSocket,
    ElectricalPointType.dataSocket,
    ElectricalPointType.frame,
    ElectricalPointType.panel,
    ElectricalPointType.appliance,
  }.contains(type);

  double _defaultHeight(ElectricalPointType type) {
    if ({
      ElectricalPointType.socket,
      ElectricalPointType.tvSocket,
      ElectricalPointType.dataSocket,
      ElectricalPointType.frame,
    }.contains(type)) {
      return widget.floor.defaultSocketHeightMm;
    }
    return switch (type) {
      ElectricalPointType.ceilingLight => widget.floor.defaultHeightMm,
      ElectricalPointType.wallLight => widget.floor.defaultWallLightHeightMm,
      ElectricalPointType.switchPoint => widget.floor.defaultSwitchHeightMm,
      ElectricalPointType.junctionBox => _ceilingBox ? widget.floor.defaultHeightMm : 2200,
      ElectricalPointType.panel => 1500,
      ElectricalPointType.appliance => widget.floor.defaultSocketHeightMm,
      _ => widget.floor.defaultSocketHeightMm,
    };
  }

  List<ElectricalModuleType> _defaultModules(ElectricalPointType type) =>
      switch (type) {
        ElectricalPointType.switchPoint => [ElectricalModuleType.switch1],
        ElectricalPointType.tvSocket => [ElectricalModuleType.tv],
        ElectricalPointType.dataSocket => [ElectricalModuleType.data],
        ElectricalPointType.frame => [
          ElectricalModuleType.socket220,
          ElectricalModuleType.socket220,
        ],
        ElectricalPointType.junctionBox => [ElectricalModuleType.blank],
        _ => [ElectricalModuleType.socket220],
      };

  Future<void> _tap(TapUpDetails d, Size size) async {
    if (_pinchingCamera || (widget.labCompactUi && _labSuppressTap)) return;
    if (_busyPlan) return;
    if (_inline) {
      final mm = _screenToMm(d.localPosition, size);
      final radius = 23 / _tx(size).scale;
      if(_bend!=null){
        final hit=_bend!.hit(Offset(mm.x,mm.y),radius);
        if(hit!=null)setState(()=>_bend!.select(hit));
        return;
      }
      final point = _near(mm, radius);
      if(_rack!=null){
        if(point!=null)setState(()=>_rack!.locate(point.id));
        return;
      }
      if(_job!=null){
        if(point!=null)setState(()=>_job!.select(point.id));
        return;
      }
      try {
        if(_signalMode){
          _animatePlan();
          final next=SignalPlan(widget.floor,mm.x,mm.y,hub:point);
          setState(()=>_signal=next);
        }else if (_generation != null) {
          setState(()=>_generation!.hit(point?.id,mm,radius));
        } else if (_routes != null) {
          setState(() => _routes!.hit(point?.id, Offset(mm.x, mm.y)));
        } else if (_boxes != null) {
          final hit = _boxes!.where((p) => (Offset(p.xMm-mm.x,p.yMm-mm.y)).distance < radius).firstOrNull;
          if (hit != null) setState(() => _boxes!.remove(hit));
        } else if (_pairNext != null) {
          final next = _pairNext!;
          if (point == null || !PlanTools.canPair(widget.floor,point)) {
            _notice('Выбери свободный одноклавишный выключатель со знаком +.');
            return;
          }
          await _commitPlan(PlanTools.convert(widget.floor,next,partner:point.id), selected:next.id);
        }
      } on FormatException catch (e) {
        if (!mounted) return;
        if(_signalMode){setState(()=>_signal=null);_notice(e.message);}
        else if (_routes != null) { setState(() => _routes!.issue=e.message); }
        else { _notice(e.message); }
      }
      return;
    }
    if (_inLightMode) {
      if (_savingLight) return;
      if (_lightDraft != null && _lightPick == _LightPick.rooms) {
        _tapLightRoom(d.localPosition, size);
        return;
      }
      final point = _near(_screenToMm(d.localPosition, size), 24 / _tx(size).scale);
      if (_lightDraft != null && _lightPick == _LightPick.test) {
        if (point != null && _lightDraft!.usesPoint(point.id)) _toggleDraftLight(point.id);
        return;
      }
      if (_editingLamp != null) {
        if (point != null) await _pickLampController(point);
        return;
      }
      if (_lightPreview) {
        final groups = ElectricalLightControlService.validGroups(widget.floor);
        setState(() {
          _lightHint = null;
          _previewLampId = null;
          _previewControllerId = null;
          if (point == null) return;
          if (ElectricalLightControlService.isLight(point)) {
            _previewLampId = point.id;
            final group = groups.where((g) => g.lightIds.contains(point.id)).firstOrNull;
            _previewControllerId = group?.pointId;
            if (group == null) _lightHint = '${_pointName(point)} · нет связи с выключателем';
            return;
          }
          _previewControllerId = point.id;
          if(_master(point.id)){_pressMaster(point.id);return;}
          final linked = groups.where((g) => g.usesPoint(point.id)).toList();
          if (linked.length == 1 && ElectricalLightControlService.options(point).length == 1) {
            _clickKey(linked.single,linked.single.controllers.firstWhere((r)=>r.pointId==point.id));
          }
        });
      } else if (point != null && ElectricalLightControlService.isLight(point)) {
        final owner = widget.floor.lightGroups.where((g) =>
            !(_keys?.owns(g.id) ?? (g.id == _lightDraft!.id)) && g.lightIds.contains(point.id)).firstOrNull;
        setState(() {
          if (owner != null) {
            _lightHint = 'Уже подключено · ${owner.name}';
            return;
          }
          _lightHint = null;
          _rememberLightSelection();
          final keys = _keys;
          if (keys != null) {
            for (var i = 0; i < keys.slots.length; i++) {
              if (i != keys.index && keys.slots[i].remove(point.id)) {
                _lightHint = 'Перенесено с клавиши ${i+1} на клавишу ${keys.index+1}';
              }
            }
          }
          if (!_lightTargets.add(point.id)) _lightTargets.remove(point.id);
        });
      }
      return;
    }
    if (widget.labCompactUi && _labMulti) {
      final tx = _tx(size);
      final point = _near(_screenToMm(d.localPosition,size),20/tx.scale);
      if (point == null) return;
      if (!ElectricalBatchEdit.supports(point)) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Для групповой высоты выбери настенные механизмы.')));
        return;
      }
      setState(() {
        if (!_labSelection.add(point.id)) _labSelection.remove(point.id);
      });
      return;
    }
    if (_mode == ElectricalMode.select) {
      for (final label in _dimensionPainter(size).dimensionLayouts(size)) {
        final heightHit = label.heightRect != Rect.zero && label.heightRect.contains(d.localPosition);
        final distanceHit = label.distanceRect != Rect.zero && label.distanceRect.contains(d.localPosition);
        final baseHit = widget.labCompactUi && label.baseRect != Rect.zero &&
            label.baseRect.contains(d.localPosition);
        if (!heightHit && !distanceHit && !baseHit) continue;
        final point = widget.floor.electricalPoints.where((p) => p.id == label.pointId).firstOrNull;
        if (point == null) continue;
        setState(() => _selectedId = point.id);
        if (heightHit) { await _quickPointHeight(point); }
        else if (baseHit) { await _chooseLabDatum(point); }
        else if (widget.labCompactUi) { await _chooseLabDatum(point); }
        else { await _editMountingDirect(point); }
        return;
      }
    }
    final t = _tx(size);
    final mm = math.Point<double>(
      (d.localPosition.dx - t.origin.dx) / t.scale,
      (d.localPosition.dy - t.origin.dy) / t.scale,
    );
    if (_mode == ElectricalMode.add) {
      final scale = _activePlanScale();
      final guided = _type == ElectricalPointType.ceilingLight
          ? ElectricalSnapService.light(widget.floor, mm, scale).position
          : mm;
      final step = ElectricalSnapService.stepMm(scale);
      var x = _type == ElectricalPointType.ceilingLight
          ? guided.x : ((guided.x / step).round() * step).toDouble();
      var y = _type == ElectricalPointType.ceilingLight
          ? guided.y : ((guided.y / step).round() * step).toDouble();
      String? wallId;
      double? wallOffset;
      var wallSide = 1;
      if (_needsWall(_type) || (widget.labCompactUi && !_ceilingBox && _type == ElectricalPointType.junctionBox)) {
        final rawHit = _nearestWall(mm,
            maxDistanceMm: ElectricalSnapService.captureMm(
                scale, capturePx: 32));
        final hit = rawHit == null
            ? null
            : _clearOfDoor(_snapWallHit(rawHit),
                _hasSwitch(_type, _defaultModules(_type)));
        if (hit == null) {
          if (mounted)
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Выбери свободное место на стене вне дверного проёма.',
                ),
              ),
            );
          return;
        }
        x = hit.point.x;
        y = hit.point.y;
        wallId = hit.wall.id;
        wallOffset = hit.offsetMm;
        wallSide = _sideOfWall(hit.wall, mm, 1);
      }
      final created = ElectricalPoint(
        id: _id('ep'),
        type: _type,
        xMm: x,
        yMm: y,
        heightMm: _defaultHeight(_type),
        wallId: wallId,
        wallOffsetMm: wallOffset,
        wallSide: wallSide,
        deviceCatalogId: _type == ElectricalPointType.junctionBox && widget.labCompactUi
            ? (_ceilingBox ? 'box.ceiling' : 'box.wall') : null,
        modules: _defaultModules(_type),
      );
      final frameIssue = ElectricalFrameGeometry.placementIssue(
          widget.floor, created) ??
          ElectricalFrameGeometry.conflictWithFrames(widget.floor, created);
      if (frameIssue != null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(frameIssue)),
          );
        }
        return;
      }
      _pushUndo();
      widget.floor.electricalPoints.add(created);
      _revealLabType(created.type);
      await widget.onChanged();
      if (mounted) setState(() => _selectedId = created.id);
      if (_type == ElectricalPointType.frame && mounted)
        await _pointSheet(created);
      return;
    }

    final point = _near(mm,
        ElectricalSnapService.captureMm(t.scale, capturePx: 20));
    if (point == null) {
      if (_mode == ElectricalMode.select) setState(() { _selectedId=null;_measurePoint=null;_visitedLine=null; });
      return;
    }
    if (_mode == ElectricalMode.select) {
      setState(() {
        if(_selectedId!=point.id){_measurePoint=null;_visitedLine=null;}
        _selectedId = point.id;
        });
      // Embedded CAD uses a persistent one-row inspector. Keep the legacy
      // stand-alone editor interaction compatible with existing projects/tests.
      if (!widget.embedded && !widget.labCompactUi) await _pointSheet(point);
      return;
    }
    if (_mode == ElectricalMode.wire) {
      if (_wireStartId == null) {
        setState(() => _wireStartId = point.id);
        return;
      }
      if (_wireStartId == point.id) {
        setState(() => _wireStartId = null);
        return;
      }
      final exists = widget.floor.electricalRuns.any(
        (r) =>
            (r.startPointId == _wireStartId && r.endPointId == point.id) ||
            (r.startPointId == point.id && r.endPointId == _wireStartId),
      );
      if (!exists) {
        _pushUndo();
        _showLegacyLines = true;
        widget.floor.electricalRuns.add(
          ElectricalRun(
            id: _id('er'),
            startPointId: _wireStartId!,
            endPointId: point.id,
            cable: !widget.labCompactUi ? _cable : _wireSpec ?? PlanCables.forPair(
              widget.floor.electricalPoints.firstWhere((p) => p.id == _wireStartId), point),
            routeMode: _routeMode,
          ),
        );
        await widget.onChanged();
      }
      setState(() => _wireStartId = point.id);
    }
  }

  String _mm(double value) => value == value.truncateToDouble()
      ? value.toStringAsFixed(0)
      : value.toString();

  Future<void> _editConsumerDraftDirect(ElectricalPoint point) async {
    final before=jsonEncode(widget.floor.toJson());
    var previous=widget.floor.electricalDesignDraft?.consumers[point.id];
    if(previous==null && widget.labCompactUi){
      final derived=PanelPlan(widget.floor).result.consumers[point.id];
      if(derived!=null) previous=ElectricalConsumerDraft.fromJson({...derived.toJson(),'roomId':null});
    }
    final next = await showModalBottomSheet<ElectricalConsumerDraft>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => ElectricalConsumerDraftEditor(
        point: point, initial: previous),
    );
    if (!mounted || next == null) return;
    if(before!=jsonEncode(widget.floor.toJson())){
      _notice('План изменился. Открой нагрузку заново.');
      return;
    }
    final copy=FloorPlan.fromJson(widget.floor.toJson());
    final design=copy.electricalDesignDraft??=ElectricalDesignDraft();
    design.consumers[point.id]=next;
    if(!next.estimated && next.installedWatts!=null){
      copy.electricalPoints.firstWhere((p)=>p.id==point.id).powerW=next.installedWatts!;
    }
    await _commitPlan(copy,selected:point.id);
  }

  Future<void> _editSupplySettings() async {
    final initial = widget.floor.electricalDesignDraft?.settings ??
        const ElectricalSupplyDraft();
    var phases = initial.phasesCount;
    final rated = TextEditingController(
        text: initial.inputBreakerAmps?.toString() ?? '');
    final allowed = TextEditingController(
        text: initial.approvedInputPowerKw?.toString() ?? '');
    final factor = TextEditingController(text: initial.powerFactor.toString());
    try {
      final next = await showDialog<ElectricalSupplyDraft>(
        context: context,
        builder: (dialog) => StatefulBuilder(
          builder: (dialog, setDialogState) => AlertDialog(
            title: const Text('Параметры ввода (проектные)'),
            content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 1, label: Text('1 фаза')),
                    ButtonSegment(value: 3, label: Text('3 фазы')),
                  ],
                  selected: {phases},
                  onSelectionChanged: (v) =>
                      setDialogState(() => phases = v.first),
                ),
                TextField(
                  controller: allowed,
                  keyboardType: const TextInputType.numberWithOptions(
                      decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Подтверждённая выделенная мощность',
                    suffixText: 'кВт'),
                ),
                TextField(
                  controller: rated,
                  keyboardType: const TextInputType.numberWithOptions(
                      decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Вводной аппарат (если известен)',
                    suffixText: 'А'),
                ),
                TextField(
                  controller: factor,
                  keyboardType: const TextInputType.numberWithOptions(
                      decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'cos φ (допущение)'),
                ),
                const SizedBox(height: 6),
                const Text('Номинал вводного аппарата не выводится '
                    'автоматически из выделенной мощности.'),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialog),
                  child: const Text('Отмена')),
              FilledButton(
                onPressed: () {
                  try {
                    double? optional(TextEditingController c) =>
                        c.text.trim().isEmpty ? null :
                        double.tryParse(c.text.replaceAll(',', '.')) ?? double.nan;
                    final value = ElectricalSupplyDraft(
                      phasesCount: phases,
                      phaseVoltageV:initial.phaseVoltageV, lineVoltageV:initial.lineVoltageV,
                      phaseImbalanceGoalPercent:initial.phaseImbalanceGoalPercent,
                      inputBreakerAmps: optional(rated),
                      approvedInputPowerKw: optional(allowed),
                      powerFactor:
                        double.tryParse(factor.text.replaceAll(',', '.')) ??
                            double.nan,
                    );
                    value.validate();
                    Navigator.pop(dialog, value);
                  } on FormatException catch (error) {
                    ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(error.message)));
                  }
                },
                child: const Text('Сохранить'),
              ),
            ],
          ),
        ),
      );
      if (next == null || !mounted) return;
      final copy=FloorPlan.fromJson(widget.floor.toJson());
      (copy.electricalDesignDraft ??= ElectricalDesignDraft()).settings=next;
      await _commitPlan(copy,selected:_selectedId);
    } finally {
      rated.dispose();
      allowed.dispose();
      factor.dispose();
    }
  }

  Future<void> _selectManualPhase(ElectricalLineProposal line) async {
    final draft = widget.floor.electricalDesignDraft;
    if (draft == null) return;
    final current = draft.lineOverrides[line.id];
    final snapshot=current?.pointIdsSnapshot;
    if(snapshot!=null && (snapshot.length!=line.pointIds.length || !snapshot.toSet().containsAll(line.pointIds))) {
      _notice('Состав группы изменился. Сначала проверь назначение линии.');
      return;
    }
    final choice = await showModalBottomSheet<ElectricalPhase>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(title: Text('Фаза • ${_lineTitle(line)}')),
          for (final (phase, label) in const [
            (ElectricalPhase.unassigned, 'Автобалансировка'),
            (ElectricalPhase.l1, 'Закрепить L1'),
            (ElectricalPhase.l2, 'Закрепить L2'),
            (ElectricalPhase.l3, 'Закрепить L3'),
          ])
            ListTile(
              title: Text(label),
              trailing: line.phase == phase
                  ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(sheet, phase),
            ),
        ],
      )),
    );
    if (choice == null || !mounted) return;
    final locks = <String>{...?current?.lockedFields};
    if (choice == ElectricalPhase.unassigned) {
      locks.remove('phase');
    } else {
      locks.add('phase');
    }
    final next = ElectricalLineManualDraft(
      lineId: line.id,
      phase: choice,
      curve:current?.curve, poles:current?.poles, breakingKa:current?.breakingKa, rcdType:current?.rcdType,
      protection: current?.protection ?? ElectricalProtection.unknown,
      rcdId: current?.rcdId,
      breakerAmps: current?.breakerAmps,
      cableSectionMm2: current?.cableSectionMm2,
      adjustedAmpacityAmps: current?.adjustedAmpacityAmps,
      rcdLeakageMa: current?.rcdLeakageMa,
      rcdRatedAmps: current?.rcdRatedAmps,
      moduleRow: current?.moduleRow,
      moduleIndex: current?.moduleIndex,
      pointIdsSnapshot: List<String>.from(line.pointIds)..sort(),
      lockedFields: locks,
    );
    _pushUndo();
    draft.lineOverrides[line.id] = next;
    await widget.onChanged();
    if (mounted) setState(() {});
  }

  Future<void> _editFinishedDimension(ElectricalPoint point) async {
    final assignment = point.datumAssignment!;
    List<ElectricalWallDatum> bases;
    try {
      bases = ElectricalWallDatumService.catalog(widget.floor,
          assignment.wallId, assignment.wallSide).datums
          .where((d) => d.finishedReference).toList();
    } on FormatException catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      return;
    }
    if (bases.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Чистовые базы недоступны. Проверь стороны и отделку стен.')));
      return;
    }
    var baseId = bases.any((d) => d.id == assignment.datumId)
        ? assignment.datumId : bases.first.id;
    final input = TextEditingController(text: assignment.fromDatumMm.toStringAsFixed(3));
    String? error;
    final before = jsonEncode(widget.floor.toJson());
    ElectricalPoint? next;
    try {
      final route = DialogRoute<ElectricalPoint>(context: context,
        builder: (context) => StatefulBuilder(builder: (context, update) => AlertDialog(
          title: const Text('Размер до центра'),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<String>(value: baseId, isExpanded: true,
              decoration: const InputDecoration(labelText: 'Чистовая база'),
              items: [for (final d in bases) DropdownMenuItem(value: d.id,
                child: Text(d.title, maxLines: 2, overflow: TextOverflow.ellipsis))],
              onChanged: (value) {
                if (value == null) return;
                try {
                  final current = ElectricalDatumAssignmentService.prepare(
                    widget.floor, point.id, assignment.wallId, assignment.wallSide, value);
                  update(() {
                    baseId = value;
                    input.text = current.fromDatumMm.toStringAsFixed(3);
                    error = null;
                  });
                } on FormatException catch (e) {
                  update(() => error = e.message);
                }
              }),
            const SizedBox(height: 12),
            TextField(key: const ValueKey('electrical-finished-distance'),
              controller: input, keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
              decoration: InputDecoration(labelText: 'От базы до центра, мм', errorText: error)),
            const SizedBox(height: 8),
            const Text('Знак «−» — в сторону начала стены, «+» — конца. Высота задаётся отдельно от чистого пола.'),
          ])),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
            FilledButton(onPressed: () {
              try {
                final distance = double.tryParse(input.text.trim().replaceAll(',', '.'));
                if (distance == null) throw const FormatException('Введите расстояние в мм.');
                final proposed = ElectricalDimensionEdit.propose(widget.floor, point, baseId, distance);
                Navigator.pop(context, proposed);
              } on FormatException catch (e) { update(() => error = e.message); }
            }, child: const Text('Применить'))],
        )));
      next = await Navigator.of(context).push(route);
      await route.completed;
    } finally { input.dispose(); }
    if (!mounted || next == null) return;
    if (before != jsonEncode(widget.floor.toJson())) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('План изменился. Открой размер заново.')));
      return;
    }
    _pushUndo();
    final index = widget.floor.electricalPoints.indexWhere((p) => p.id == point.id);
    widget.floor.electricalPoints[index] = next;
    await _saveMoved();
    if (mounted) setState(() {});
  }

  Future<void> _chooseLabDatum(ElectricalPoint point) async {
    final wallId = point.wallId;
    if (wallId == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Сначала закрепи точку на стене.')));
      return;
    }
    final before = jsonEncode(widget.floor.toJson());
    final candidates = <(ElectricalWallDatum, double)>[];
    String? issue;
    try {
      final catalog = ElectricalWallDatumService.catalog(
        widget.floor, wallId, point.wallSide);
      for (final datum in catalog.datums.where((d) => d.finishedReference)) {
        try {
          final preview = ElectricalDatumAssignmentService.prepare(
            widget.floor, point.id, wallId, point.wallSide, datum.id);
          candidates.add((datum, preview.fromDatumMm));
        } on FormatException { /* Only offer usable references for this point. */ }
      }
      candidates.sort((a, b) => a.$2.abs().compareTo(b.$2.abs()));
      if (candidates.isEmpty) issue = catalog.issues.firstOrNull;
    } on FormatException catch (e) { issue = e.message; }
    final selected = point.datumAssignment;
    final choice = await showModalBottomSheet<String>(
      context: context, showDragHandle: true, useSafeArea: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(top: false, child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
        child: Column(mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: const EdgeInsets.all(8), child: Text(
            'База монтажного размера',
            style: Theme.of(sheet).textTheme.titleLarge)),
          const Padding(padding: EdgeInsets.symmetric(horizontal: 8),
            child: Text('Выбор базы не перемещает электроточку. '
              'Размер отсчитывается до центра.')),
          if (candidates.isEmpty)
            Padding(padding: const EdgeInsets.all(8), child: Text(
              issue ?? 'Нет заданных чистовых углов или откосов.')),
          for (final (datum, distance) in candidates)
            ListTile(
              key: ValueKey('electrical-lab-datum-${datum.id}'),
              leading: Icon(datum.kind == ElectricalDatumKind.finishedCorner
                ? Icons.architecture_outlined : Icons.door_front_door_outlined),
              title: Text(datum.title),
              subtitle: Text('${distance.abs().toStringAsFixed(1)} мм до центра'),
              trailing: selected?.datumId == datum.id
                ? const Icon(Icons.check_rounded) : null,
              onTap: () => Navigator.pop(sheet, 'datum:${datum.id}'),
            ),
          const Divider(),
          if (selected == null)
            ListTile(key: const ValueKey('electrical-lab-datum-axis'),
              leading: const Icon(Icons.straighten),
              title: const Text('Размер по оси стены'),
              subtitle: const Text('Не чистовой угол'),
              onTap: () => Navigator.pop(sheet, 'axis')),
          if (selected != null)
            ListTile(key: const ValueKey('electrical-lab-datum-clear'),
              leading: const Icon(Icons.link_off),
              title: const Text('Снять чистовую привязку'),
              onTap: () => Navigator.pop(sheet, 'clear')),
          ListTile(key: const ValueKey('electrical-lab-datum-faces'),
            leading: const Icon(Icons.layers_outlined),
            title: const Text('Уточнить отделку и откосы'),
            onTap: () => Navigator.pop(sheet, 'faces')),
          const Padding(padding: EdgeInsets.all(8), child: Text(
            'Расчётная база не заменяет обмер на объекте.')),
        ]),
      )),
    );
    if (!mounted || choice == null) return;
    if (before != jsonEncode(widget.floor.toJson())) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('План изменился. Выбери базу заново.')));
      return;
    }
    if (choice == 'faces') { await _showWallFaces(); return; }
    if (choice == 'axis') { await _editAxisMounting(point); return; }
    try {
      await _assignElectricalDatum(point.id, wallId, point.wallSide,
        choice == 'clear' ? null : choice.substring('datum:'.length));
    } on FormatException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _editMountingDirect(ElectricalPoint point) async {
    if (point.datumAssignment != null) {
      await _editFinishedDimension(point);
      return;
    }
    if (widget.labCompactUi && point.wallId != null) {
      await _chooseLabDatum(point);
      return;
    }
    await _editAxisMounting(point);
  }

  Future<void> _editAxisMounting(ElectricalPoint point) async {
    if (point.wallId == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Сначала закрепи точку на стене.'),
      ));
      return;
    }
    final next = await Navigator.of(context).push<ElectricalMounting>(
      MaterialPageRoute(
        builder: (_) => ElectricalMountingEditor(
          floor: widget.floor, point: point),
      ),
    );
    if (!mounted || next == null) return;
    try {
      // Verify a detached copy before pushing undo history.
      ElectricalMountingService.apply(widget.floor,
          ElectricalPoint.fromJson(point.toJson()), next);
    } on FormatException catch (error) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.message)));
      return;
    }
    _pushUndo();
    ElectricalMountingService.apply(widget.floor, point, next);
    await _saveMoved();
    if (mounted) setState(() => _selectedId = point.id);
  }

  Future<void> _editPropertiesDirect(ElectricalPoint point) async {
    final next = await showModalBottomSheet<ElectricalPoint>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => ElectricalPointProperties(
        point: point,
        floor: widget.labCompactUi ? widget.floor : null,
        circuits: widget.floor.electricalPoints
            .map((p) => p.circuit).toSet().toList(),
      ),
    );
    if (!mounted || next == null) return;
    await _savePointProperties(point, next);
  }

  Future<void> _switchType(ElectricalPoint point) async {
    final next = ElectricalPoint.fromJson(point.toJson());
    ElectricalMechanismEdit.initialize(next);
    final old = next.mechanismRecords.single;
    final id = await showModalBottomSheet<String>(
      context: context, showDragHandle: true, useSafeArea: true,
      builder: (sheet) => SafeArea(top: false, child: ListView(shrinkWrap: true, children: [
        const ListTile(title: Text('Тип выключателя')),
        for (final (id, title, detail) in const [
          ('switch.one', 'Обычный', 'Управление из одного места'),
          ('switch.twoWay', 'Проходной', 'Выбери этот тип в двух разных точках'),
          ('switch.intermediate', 'Перекрёстный', 'Дополнительная точка между двумя проходными'),
        ])
          if (id != 'switch.intermediate' || !ElectricalLightControlService.pointInUse(widget.floor,point.id))
          ListTile(key: ValueKey('light-type-$id'), title: Text(title), subtitle: Text(detail),
            trailing: (old.catalogId ?? 'switch.one') == id ? const Icon(Icons.check) : null,
            onTap: () => Navigator.pop(sheet, id)),
      ])),
    );
    if (!mounted || id == null || id == (old.catalogId ?? 'switch.one')) return;
    ElectricalMechanismEdit.update(next, 0, catalogId: id, label: old.label, group: old.group);
    next.deviceCatalogId = id;
    await _savePointProperties(point, next);
  }

  Future<void> _savePointProperties(ElectricalPoint point, ElectricalPoint next) async {
    final lightIssue=ElectricalLightControlService.editProblem(widget.floor,next);
    final frameIssue = ElectricalFrameGeometry.placementIssue(
        widget.floor, next) ??
        ElectricalFrameGeometry.conflictWithFrames(widget.floor, next);
    if (frameIssue != null) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(frameIssue)));
      return;
    }
    if (lightIssue != null) {
      final links = widget.floor.lightGroups.where((g) => g.usesPoint(point.id)).toList();
      final options = ElectricalLightControlService.options(next);
      if (next.type == ElectricalPointType.switchPoint && options.length == 1 &&
          links.length == 1 && links.single.relayId == null && next.modules.length == 1 &&
          next.modules.single == ElectricalModuleType.switch1) {
        if (options.single.kind == ElectricalLightControlKind.twoWay && links.single.controllers.length == 1) {
          _openInline(() => _pairNext = next);
          return;
        }
        if (options.single.kind == ElectricalLightControlKind.direct) {
          final confirmed = await showDialog<bool>(context:context,builder:(ctx) => AlertDialog(
            title:const Text('Сделать обычным?'),
            content:const Text('Свет останется на этой клавише. Другие выключатели группы останутся на плане без связи с ней.'),
            actions:[
              TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Отмена')),
              FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Изменить')),
            ]));
          if (confirmed != true || !mounted) return;
          try {
            await _commitPlan(PlanTools.convert(widget.floor,next),selected:next.id);
          } on FormatException catch (e) {
            if (mounted) _notice(e.message);
          }
          return;
        }
      }
      _notice(lightIssue);
      return;
    }
    _pushUndo();
    point.label = next.label;
    point.circuit = next.circuit;
    final design = widget.floor.electricalDesignDraft;
    final load = design?.consumers[point.id];
    if (load != null && point.powerW != next.powerW) {
      design!.consumers[point.id] = ElectricalConsumerDraft.fromJson({
        ...load.toJson(), 'estimated': false,
        'installedWatts': next.powerW > 0 ? next.powerW : null,
      });
    }
    point.powerW = next.powerW;
    point.heightMm = next.heightMm;
    point.modules
      ..clear()
      ..addAll(next.modules);
    point.frameVertical = next.frameVertical;
    point.modulePitchMm = next.modulePitchMm;
    point.type = next.type;
    point.deviceCatalogId = next.deviceCatalogId;
    point.mechanismRecords..clear()..addAll(next.mechanismRecords);
    point.mechanismSequence=next.mechanismSequence;
    await _saveMoved();
    if (!mounted) return;
    setState(() => _selectedId = point.id);
    if (widget.labCompactUi) return; // Selection and toolbar undo are already visible.
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: const Text('Точка сохранена'),
      action: SnackBarAction(label: 'Отменить',
          textColor: const Color(0xFFF1AF91), onPressed: _undoAction),
    ));
  }

  Future<void> _pointSheet(ElectricalPoint p) async {
    final canMount =
        p.isWallDevice || p.type == ElectricalPointType.junctionBox;
    final issue = canMount
        ? ElectricalMountingService.problem(widget.floor, p)
        : null;
    final mounting = issue == null ? p.mounting : null;
    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      p.label.isEmpty ? p.type.label : p.label,
                      style: Theme.of(sheet).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Закрыть карточку',
                    onPressed: () => Navigator.pop(sheet),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              Text(
                '${p.circuit.trim().isEmpty ? 'Без группы' : p.circuit} · '
                'Высота ${_mm(p.heightMm)} мм от чистого пола',
              ),
              if (mounting != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '${_mm(mounting.distanceMm)} мм · ${mounting.datumName}',
                  ),
                ),
              if (issue != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    issue,
                    style: TextStyle(color: p.mounting == null
                      ? Theme.of(sheet).colorScheme.onSurfaceVariant
                      : Theme.of(sheet).colorScheme.error),
                  ),
                ),
              const SizedBox(height: 16),
              if (canMount)
                FilledButton.icon(
                  key: const ValueKey('edit-mounting'),
                  onPressed: () => Navigator.pop(sheet, 'mount'),
                  icon: const Icon(Icons.straighten),
                  label: const Text('Размеры и положение'),
                ),
              if (p.type == ElectricalPointType.junctionBox)
                OutlinedButton.icon(
                  key: const ValueKey('junction-connections'),
                  onPressed: () => Navigator.pop(sheet, 'junction'),
                  icon: const Icon(Icons.account_tree_outlined),
                  label: const Text('Кабели и клеммы'),
                ),
              OutlinedButton.icon(
                key: const ValueKey('electrical-consumer-classify'),
                onPressed: () => Navigator.pop(sheet, 'consumer'),
                icon: const Icon(Icons.category_outlined),
                label: const Text('Потребитель и расчёт'),
              ),
              OutlinedButton.icon(
                key: const ValueKey('edit-point-properties'),
                onPressed: () => Navigator.pop(sheet, 'properties'),
                icon: const Icon(Icons.tune),
                label: const Text('Свойства и группа'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(sheet, 'delete'),
                child: const Text('Удалить точку'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'mount') {
      await _editMountingDirect(p);
      return;
    } else if (action == 'properties') {
      await _editPropertiesDirect(p);
      return;
    } else if (action == 'consumer') {
      await _editConsumerDraftDirect(p);
      return;
    } else if (action == 'junction') {
      await _openJunction(p);
      return;
    } else if (action == 'delete') {
      await _deleteSelectedPoint(p);
      return;
    }
    await widget.onChanged();
    if (!mounted) return;
    setState(() => _selectedId = action == 'delete' ? null : p.id);
    if (widget.labCompactUi) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          action == 'delete'
              ? 'Точка удалена вместе с её линиями'
              : 'Точка сохранена',
        ),
        action: SnackBarAction(label: 'Отменить',
          textColor: const Color(0xFFF1AF91), onPressed: _undoAction),
      ),
    );
  }

  Future<void> _heightDefaults() async {
    final sockets = TextEditingController(
      text: widget.floor.defaultSocketHeightMm.round().toString(),
    );
    final switches = TextEditingController(
      text: widget.floor.defaultSwitchHeightMm.round().toString(),
    );
    final sconces = TextEditingController(
      text: widget.floor.defaultWallLightHeightMm.round().toString(),
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Высоты по умолчанию'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: sockets,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Розетки / TV / интернет',
                suffixText: 'мм',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: switches,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Выключатели',
                suffixText: 'мм',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: sconces,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Бра',
                suffixText: 'мм',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final a = double.tryParse(sockets.text.replaceAll(',', '.'));
    final b = double.tryParse(switches.text.replaceAll(',', '.'));
    final c = double.tryParse(sconces.text.replaceAll(',', '.'));
    if (a == null || b == null || c == null || a < 0 || b < 0 || c < 0) return;
    _pushUndo();
    widget.floor.defaultSocketHeightMm = a;
    widget.floor.defaultSwitchHeightMm = b;
    widget.floor.defaultWallLightHeightMm = c;
    await widget.onChanged();
    if (mounted) setState(() {});
  }

  Future<void> _saveWallFace(
      String wallId, int side, WallFaceFinish? finish) async {
    final wall = widget.floor.wallById(wallId);
    if (wall == null) throw const FormatException('Стена удалена.');
    ElectricalWallFaceService.validate(widget.floor, wall, side, finish);
    final previous = ElectricalWallFaceService.saved(wall, side);
    if (previous?.thicknessMm == finish?.thicknessMm &&
        previous?.source == finish?.source &&
        previous?.note == finish?.note &&
        (finish == null || (
          previous?.axisStartNodeId == wall.startNodeId &&
          previous?.axisEndNodeId == wall.endNodeId
        ))) return;
    _pushUndo();
    ElectricalWallFaceService.apply(widget.floor, wallId, side, finish);
    await widget.onChanged();
    if (mounted) setState(() {});
  }

  Future<void> _saveFinishedReveal(String wallId, String openingId,
      int side, ElectricalFinishedReveal? reveal) async {
    ElectricalOpeningRevealService.validate(
        widget.floor, wallId, openingId, side, reveal);
    final wall = widget.floor.wallById(wallId)!;
    final opening = wall.openings.singleWhere((o) => o.id == openingId);
    final old = ElectricalOpeningRevealService.saved(opening, side);
    final existingValid = ElectricalOpeningRevealService.problem(
        widget.floor, wallId, openingId, side) == null;
    if ((old == null && reveal == null) ||
        (existingValid && old != null && reveal != null &&
          old.startUMm == reveal.startUMm &&
          old.endUMm == reveal.endUMm &&
          old.source == reveal.source &&
          old.uncertaintyMm == reveal.uncertaintyMm &&
          old.note == reveal.note)) return;
    _pushUndo();
    ElectricalOpeningRevealService.apply(
        widget.floor, wallId, openingId, side, reveal);
    await widget.onChanged();
    if (mounted) setState(() {});
  }

  Future<void> _assignElectricalDatum(
      String pointId, String wallId, int side, String? datumId) async {
    final matches = widget.floor.electricalPoints
        .where((p) => p.id == pointId).toList();
    if (matches.length != 1) {
      throw const FormatException('Электроточка удалена или повторяется.');
    }
    final point = matches.single;
    if (datumId == null && point.datumAssignment == null) return;
    final detached = datumId == null ? null :
        ElectricalDatumAssignmentService.prepare(
            widget.floor, pointId, wallId, side, datumId);
    final existing = point.datumAssignment;
    if (existing != null && detached != null &&
        existing.geometrySnapshot == detached.geometrySnapshot &&
        existing.datumId == detached.datumId &&
        existing.pointUMm == detached.pointUMm &&
        existing.pointHeightMm == detached.pointHeightMm) return;
    _pushUndo();
    ElectricalDatumAssignmentService.apply(
        widget.floor, pointId, detached);
    await widget.onChanged();
    if (mounted) setState(() {});
  }

  Future<void> _showWallFaces() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => ElectricalWallFaceScreen(
        floor: widget.floor,
        onSaveFace: _saveWallFace,
        onSaveReveal: _saveFinishedReveal,
        onAssignDatum: _assignElectricalDatum,
      )),
    );
  }

  Future<void> _showWallElevation() async {
    if (widget.labCompactUi) {
      final selected = widget.floor.electricalPoints
          .where((p) => p.id == _selectedId).firstOrNull;
      await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => ElectricalLabElevationScreen(
          floor: widget.floor, initialWallId: selected?.wallId,
          initialSide: selected?.wallSide, initialPointId: selected?.id,
          onEditDistance: (id) async {
            final point = widget.floor.electricalPoints.where((p) => p.id == id).firstOrNull;
            if (point != null) await _editMountingDirect(point);
          },
          onEditHeight: (id) async {
            final point = widget.floor.electricalPoints.where((p) => p.id == id).firstOrNull;
            if (point != null) await _quickPointHeight(point);
          },
          onSelect: (id) { if (mounted) setState(() => _selectedId = id); },
        )));
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => ElectricalWallElevationScreen(
        floor: widget.floor,
        initialCircuitId: _routeCircuitFilterId,
        initialWallId: widget.floor.electricalPoints
            .where((p) => p.id == _selectedId).firstOrNull?.wallId,
      )),
    );
  }

  Future<void> _showCrossingsReview() async {
    await showModalBottomSheet<void>(
      context: context, isScrollControlled: true, showDragHandle: true,
      builder: (_) => ElectricalCrossingSheet(
        floor: widget.floor,
        initialCircuitId: _routeCircuitFilterId,
        onCircuitChanged: (id) {
          if (!mounted) return;
          setState(() => _routeCircuitFilterId = id);
        },
      ),
    );
  }

  void _notice(String message) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(duration:const Duration(seconds:3),content:Text(message)));
  }

  void _openInline(VoidCallback open) {
    ScaffoldMessenger.of(context).clearSnackBars();
    setState(() {
      _inlineBack = _workspaceView;
      _inlineBefore = jsonEncode(widget.floor.toJson());
      _workspaceView = ElectricalWorkspaceView.pointsRoutes;
      _mode = ElectricalMode.select;
      _labMulti = _addArcOpen = false;
      _labSelection.clear();
      _wireStartId = _selectedId = _routeCircuitFilterId = null;
      _camera = null;
      open();
    });
    widget.onWorkspaceViewChanged?.call(_workspaceView);
  }

  void _finishInline() {
    _rack=null;_job=null;_reveal.value=1;
    _signalMode=false;
    _signal=null;
    _bend=null;
    _generation = null;
    _routes = null;
    _boxes = null;
    _pairNext = null;
    _inlineBack = null;
    _inlineBefore = null;
  }

  Future<void> _cancelInline() async {
    if (_busyPlan) return;
    if(_job?.dirty==true||_rack?.changed==true){
      final discard=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
        title:const Text('Отменить изменения?'),
        content:const Text('Есть несохранённые изменения.'),
        actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Остаться')),
          TextButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Выйти без сохранения'))]));
      if(!mounted||discard!=true)return;
    }
    setState(() {
      _workspaceView = _inlineBack ?? ElectricalWorkspaceView.pointsRoutes;
      _selectedId = _bend?.pointId??_pairNext?.id;
      _finishInline();
    });
    widget.onWorkspaceViewChanged?.call(_workspaceView);
  }

  void _generate({bool automatic=false}) {
    try {
      final draft=ElectricalGeneration(widget.floor,automatic:automatic);
      _openInline(()=>_generation=draft);
      _animatePlan();
    } on FormatException catch(e) { _notice(e.message); }
  }

  Future<void> _applyGeneration() async {
    final draft=_generation;
    if(draft==null || _busyPlan)return;
    try {
      final next=draft.apply(widget.floor);
      await _commitPlan(next,showRoutes:true,selected:draft.focus?.box.id);
      if(mounted && _generation==null) {
        _notice('Добавлено групп · ${draft.chosen.length}${draft.boardChanged?" · щит обновлён":""}');
      }
    } on FormatException catch(e) { _notice(e.message); }
  }

  Future<void> _saveMoved() async {
    if(!widget.labCompactUi || _undo.isEmpty){
      await widget.onChanged();
      return;
    }
    final before=_undo.last;
    try {
      ElectricalRouteService.followMovedPoints(widget.floor);
      await widget.onChanged();
    } catch(e) {
      widget.floor.restoreFrom(FloorPlan.fromJson(jsonDecode(before) as Map<String,dynamic>));
      if(_undo.isNotEmpty && _undo.last==before)_undo.removeLast();
      if(mounted)_notice(e is FormatException?e.message:'Не удалось сохранить перемещение.');
    }
  }

  void _autoRoutes({bool journal = false}) {
    try {
      final session = PlanCableSession(widget.floor,journal:journal);
      _openInline(() => _routes=session);
    } on FormatException catch (e) {
      _notice(e.message);
    }
  }

  void _boxStart() {
    final boxes = PlanTools.boxes(widget.floor);
    if (boxes.isEmpty) {
      _notice('Нет свободных комнат с точками. Проверь стены и уже добавленные коробки.');
      return;
    }
    _openInline(() => _boxes=boxes);
  }

  Future<void> _openJunction(ElectricalPoint p) async {
    final before = jsonEncode(widget.floor.toJson());
    final updated = await Navigator.of(context).push<ElectricalNetwork>(
        MaterialPageRoute(builder: (_) => ElectricalJunctionEditor(
          floor: widget.floor, junctionPointId: p.id, diagram: widget.labCompactUi,
          locate:(){
            if(!mounted||!widget.floor.electricalPoints.any((e)=>e.id==p.id))return;
            setState((){
              _workspaceView=ElectricalWorkspaceView.pointsRoutes;
              _selectedId=p.id;
              _measurePoint=_measureCable=_wireStartId=_routeCircuitFilterId=null;
              _labMulti=_addArcOpen=false;
              _labSelection.clear();
              _mode=ElectricalMode.select;
              _camera=null;
              _revealLabType(p.type);
              if(CableTrace(widget.floor,p.id).cables.isNotEmpty)_show3dRoutes=true;
            });
            widget.onWorkspaceViewChanged?.call(_workspaceView);
          })));
    if (!mounted || updated == null) return;
    if (before != jsonEncode(widget.floor.toJson())) {
      _notice('План изменился. Открой коробку заново.');
      return;
    }
    try {
      ElectricalJunctionEditService.validateForSave(widget.floor,p.id,updated);
      final next=FloorPlan.fromJson(widget.floor.toJson())..electricalNetwork=updated;
      await _commitPlan(next,selected:p.id,showRoutes:updated.routes3d.isNotEmpty);
      if (mounted && !widget.labCompactUi && jsonEncode(widget.floor.toJson())!=before) {
        _notice('Соединения сохранены как черновая схема');
      }
    } on FormatException catch (e) {
      if(mounted) _notice(e.message);
    }
  }

  Future<void> _editDevice(PanelPlan panel,int i) async {
    final next=await showModalBottomSheet<FloorPlan>(
      context:context,useSafeArea:true,showDragHandle:true,isScrollControlled:true,
      builder:(_)=>DeviceForm(data:panel,index:i));
    if(!mounted || next==null) return;
    if(panel.before!=jsonEncode(widget.floor.toJson())) {
      _notice('План изменился. Открой линию заново.');
      return;
    }
    await _commitPlan(next);
  }

  Future<void> _commitPlan(FloorPlan next, {String? selected,bool showRoutes=false}) async {

    if (_busyPlan) return;
    final floor = widget.floor;
    final before = jsonEncode(floor.toJson());
    if (_inlineBefore != null && before != _inlineBefore) {
      _notice('План изменился. Открой инструмент заново.');
      return;
    }
    if(widget.labCompactUi && _generation==null && _routes==null && _bend==null) {
      try { ElectricalRouteService.followMovedPoints(next); }
      on FormatException catch(e){ _notice(e.message);return; }
    }
    final changed = before != jsonEncode(next.toJson());
    if (changed) {
      _busyPlan = true;
      floor.restoreFrom(next);
      try {
        await widget.onChanged();
      } catch (_) {
        floor.restoreFrom(FloorPlan.fromJson(jsonDecode(before) as Map<String,dynamic>));
        if (mounted) _notice(_routes == null ? 'Изменения не сохранены.' :
          'Не удалось сохранить трассы. Изменения отменены.');
        return;
      } finally {
        _busyPlan = false;
      }
    }
    if (!mounted) return;
    setState(() {
      if (changed) {
        _undo.add(before);
        if (_undo.length > 50) _undo.removeAt(0);
        _redo.clear();
      }
      if (_routes != null || showRoutes) {
        _signalOnly=_signalMode?true:null;
        _show3dRoutes = true;
        _routeCircuitFilterId = null;
      }
      if (_signalMode||_boxes != null || _generation!=null) _showJunctions = true;
      _selectedId = selected;
      _wireStartId = null;
      _mode = ElectricalMode.select;
      _addArcOpen = false;
      _finishInline();
    });
  }

  Future<void> _showCableJournal() async {
    if (widget.labCompactUi) {
      _autoRoutes(journal:true);
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ElectricalCableJournalSheet(
        floor: widget.floor,
        initialCircuitId: _routeCircuitFilterId,
        onCircuitChanged: (circuitId) {
          if (!mounted) return;
          setState(() {
            _routeCircuitFilterId = circuitId;
            _show3dRoutes = true;
          });
        },
      ),
    );
  }

  void _reconcileVisibleSelection() {
    final visible = _visiblePointTypes;
    bool isVisible(String? id) => id == null || widget.floor.electricalPoints
        .any((p) => p.id == id && visible.contains(p.type));
    if (!isVisible(_selectedId)) _selectedId = null;
    _labSelection.removeWhere((id) => !isVisible(id));
    if (!isVisible(_wireStartId)) _wireStartId = null;
  }

  void _revealLabType(ElectricalPointType type) {
    if (!widget.labCompactUi) return;
    if (type == ElectricalPointType.ceilingLight || type == ElectricalPointType.wallLight) {
      _showLights = true;
    } else if (type == ElectricalPointType.junctionBox) {
      _showJunctions = true;
    } else {
      _showPower = true;
    }
  }

  Future<void> _showLabLayers() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(builder: (context, updateSheet) {
        void change(VoidCallback action) {
          if (!mounted) return;
          setState(() {
            action();
            _reconcileVisibleSelection();
          });
          updateSheet(() {});
        }
        Widget toggle(String id, String label, bool value, ValueChanged<bool> action) =>
          SwitchListTile(
            key: ValueKey('electrical-lab-layer-$id'),
            title: Text(label), value: value,
            onChanged: (v) => change(() => action(v)),
            dense: true,
          );
        return SafeArea(top: false, child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Expanded(child: Text('Слои плана', style: Theme.of(context).textTheme.titleLarge)),
              TextButton(key: const ValueKey('electrical-lab-layer-reset'),
                onPressed: () => change(() {
                  _showLights = _showPower = _showJunctions = _showPointLabels = _showLabFurniture = true;
                  _showMountingDimensions = _show3dRoutes = _showLegacyLines =
                      _showCrossings = _highlightNamedGroup = false;
                  _measurePoint=null;_routeLayers=null;
                  _routeCircuitFilterId = null;
                }), child: const Text('Сбросить')),
            ]),
            toggle('power', 'Розетки, выключатели, щит', _showPower, (v) => _showPower = v),
            toggle('lights', 'Освещение', _showLights, (v) => _showLights = v),
            toggle('junctions', 'Распределительные коробки', _showJunctions, (v) => _showJunctions = v),
            const Divider(),
            toggle('furniture', 'Мебель и сантехника', _showLabFurniture, (v) => _showLabFurniture = v),
            toggle('labels', 'Названия точек', _showPointLabels, (v) => _showPointLabels = v),
            toggle('dimensions', 'Все монтажные размеры', _showMountingDimensions, (v) => _showMountingDimensions = v),
            toggle('group', 'Подсветка одноимённой группы', _highlightNamedGroup, (v) => _highlightNamedGroup = v),
            const Divider(),
            toggle('physical', 'Физические трассы', _show3dRoutes, (v) => _show3dRoutes = v),
            toggle('legacy', 'Черновые линии', _showLegacyLines, (v) => _showLegacyLines = v),
            toggle('crossings', 'Маркеры пересечений', _showCrossings, (v) => _showCrossings = v),
            const Divider(),
            ListTile(leading: const Icon(Icons.architecture_outlined),
              title: const Text('Стороны и отделка стен'),
              onTap: () { Navigator.pop(sheet); _showWallFaces(); }),
            ListTile(leading: const Icon(Icons.call_split),
              title: const Text('Журнал пересечений'),
              onTap: () { Navigator.pop(sheet); _showCrossingsReview(); }),
            SizedBox(width: double.infinity, child: FilledButton(
              key: const ValueKey('electrical-lab-layer-done'),
              onPressed: () => Navigator.pop(sheet), child: const Text('Готово'))),
          ]),
        ));
      }),
    );
  }

  ElectricalLightGroup? _ownerOf(String lampId) =>
      widget.floor.lightGroups.where((g) => g.lightIds.contains(lampId)).firstOrNull;

  String _controllerLabel(ElectricalLightGroup group) {
    final p = widget.floor.electricalPoints.where((p) => p.id == group.pointId).firstOrNull;
    if (p == null) return 'Проверь выключатель';
    final extra = group.controllers.length - 1;
    return '${_pointName(p)} · ${_keyTitle(group, p.id)}${extra > 0 ? ' +$extra' : ''}';
  }

  void _startLampEdit(ElectricalPoint lamp) {
    setState(() {
      _pausePreviewForEdit();
      _editingLamp = lamp;
      _lampTarget = _ownerOf(lamp.id);
      _lightBefore = jsonEncode(widget.floor.toJson());
      _returnToPoint = lamp.id;
      _selectedId = null;
      _lightHint = null;
      _wireStartId = null;
      _mode = ElectricalMode.select;
      _labMulti = false;
      _labSelection.clear();
      _addArcOpen = false;
    });
  }

  Future<void> _pickLampController(ElectricalPoint point) async {
    final lamp = _editingLamp;
    if (lamp == null || lamp.id == point.id) return;
    if(_master(point.id)){
      setState(()=>_lightHint='Мастер управляет группами. Выбери обычный выключатель.');
      return;
    }
    final options = ElectricalLightControlService.options(point);
    if (options.isEmpty) {
      setState(() => _lightHint = 'В этой точке нет доступной клавиши');
      return;
    }
    ElectricalLightGroup? linked(ElectricalLightControlOption o) =>
        widget.floor.lightGroups.where(o.matches).firstOrNull;
    String status(ElectricalLightControlOption o) {
      final g = linked(o);
      if (g == null) return 'Свободна';
      if (g.lightIds.contains(lamp.id)) return 'Сейчас подключена сюда';
      return 'Уже подключено светильников · ${g.lightIds.length}';
    }

    final key = options.length == 1 ? options.single :
        await showModalBottomSheet<ElectricalLightControlOption>(
          context: context, showDragHandle: true, useSafeArea: true,
          isScrollControlled: true,
          builder: (sheet) => SafeArea(top: false, child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * .72),
            child: ListView(shrinkWrap: true, children: [
              ListTile(title: Text(_pointName(point)), subtitle: const Text('Выбери клавишу')),
              for (final o in options)
                ListTile(
                  key: ValueKey('lamp-key-${o.pointId}-${o.mechanismId}-${o.channel}'),
                  title: Text(point.modules.length > 1 ? o.name : 'Клавиша ${o.channel}'),
                  subtitle: Text(status(o)),
                  trailing: _lampTarget != null && o.matches(_lampTarget!)
                      ? const Icon(Icons.check) : const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pop(sheet, o),
                ),
            ]),
          )),
        );
    if (!mounted || key == null || _editingLamp != lamp) return;
    ElectricalLightGroup? next = linked(key);
    if (next == null) {
      if (key.kind == ElectricalLightControlKind.intermediate) {
        setState(() => _lightHint = 'Сначала выбери проходной выключатель');
        return;
      }
      final fresh = ElectricalLightGroup(id: _id('light-group'),
        name: options.length == 1 ? _pointName(point) : key.name,
        pointId: key.pointId, mechanismId: key.mechanismId,
        channel: key.channel, lightIds: const []);
      next = switch (key.kind) {
        ElectricalLightControlKind.twoWay => await _chooseAdditionalControllers(fresh),
        ElectricalLightControlKind.button => await _chooseImpulseControllers(fresh),
        _ => fresh,
      };
    }
    if (!mounted || next == null || _editingLamp != lamp) return;
    setState(() {
      _lampTarget = next;
      _lightHint = null;
    });
  }

  Widget _lampEditBar(ElectricalPoint lamp) {
    final old = _ownerOf(lamp.id);
    final target = _lampTarget;
    final changed = target?.id != old?.id;
    final hasSwitch = widget.floor.electricalPoints.any((p) =>
        ElectricalLightControlService.options(p).isNotEmpty);
    final hint = !changed
        ? !hasSwitch ? 'Сначала добавь выключатель на план'
          : old == null ? 'Нажми на выключатель на плане' : 'Нажми на другой выключатель или выбери клавишу'
        : target == null ? 'Лампа останется на плане без выключателя'
          : target.lightIds.isEmpty ? 'Подтверди выбор выключателя'
          : 'Будут включаться вместе · всего ${target.lightIds.length + 1}';
    return Padding(padding: const EdgeInsets.all(8), child: ZamerGlassSurface(
      radius: 16, padding: const EdgeInsets.all(10),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(target == null ? _pointName(lamp) : _controllerLabel(target),
              maxLines: 2, overflow: TextOverflow.ellipsis, style: ZamerTypography.bodySmall)),
          if (old != null && target != null)
            TextButton(key: const ValueKey('lamp-unlink'),
              onPressed: _savingLight ? null : () => setState(() {
                _lampTarget = null;
                _lightHint = null;
              }), child: const Text('Отвязать')),
        ]),
        Text(_lightHint ?? hint, style: ZamerTypography.caption, maxLines: 2,
            overflow: TextOverflow.ellipsis),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(child: OutlinedButton(key: const ValueKey('lamp-cancel'),
            onPressed: _savingLight ? null : _cancelLightEdit, child: const Text('Отмена'))),
          const SizedBox(width: 8),
          Expanded(child: FilledButton(key: const ValueKey('lamp-save'),
            onPressed: !changed || _savingLight ? null : _saveLightGroup,
            child: Text(target == null && old != null ? 'Отвязать' :
                old == null ? 'Подключить' : 'Перенести'))),
        ]),
      ]),
    ));
  }

  void _startLightPreview([ElectricalPoint? point]) {
    final lamp = point != null && ElectricalLightControlService.isLight(point);
    final linked = ElectricalLightControlService.validGroups(widget.floor)
        .where((g) => lamp ? g.lightIds.contains(point?.id) : g.usesPoint(point?.id ?? '')).toList();
    setState(() {
      _returnToPoint = point?.id;
      _lightHint = null;
      _lightPreview = true;
      _activeLightGroups = {if (linked.length == 1) linked.single.id};
      _rockers.clear();
      if(linked.length==1){
        final ref=linked.single.controllers.firstWhere((r)=>r.pointId==(lamp?linked.single.pointId:point?.id));
        _rockers.add((linked.single.id,ref.pointId,ref.channel));
      }
      _previewDimmerLevels.clear();
      _previewLampId = lamp ? point?.id : null;
      _previewControllerId = lamp ? linked.firstOrNull?.pointId : point?.id;
      _selectedId = null;
      _wireStartId = null;
      _labMulti = false;
      _labSelection.clear();
      _mode = ElectricalMode.select;
      _addArcOpen = false;
    });
  }

  void _closeLightPreview() {
    setState(() {
      _lightPreview = false;
      _activeLightGroups.clear();
      _previewDimmerLevels.clear();
      _previewLampId = null;
      _previewControllerId = null;
      _selectedId = _returnToPoint;
      _returnToPoint = null;
      _lightHint = null;
    });
  }

  void _setPreviewDimmer(ElectricalLightGroup group,double raw){
    if(!_lightPreview||!ElectricalLightControlService.isDimmer(widget.floor,group))return;
    if(!ElectricalLightControlService.validGroups(widget.floor).any((g)=>g.id==group.id))return;
    final level=ElectricalLightControlService.normalizedLevel(raw);
    setState((){
      if(level<=0){_activeLightGroups.remove(group.id);}
      else{_previewDimmerLevels[group.id]=level;_activeLightGroups.add(group.id);}
    });
  }

  Widget _lightPreviewBar(ElectricalLightReview review, int litCount) {
    final groups = review.groups;
    final selected = groups.where(_previewMatches).toList();
    final lamp = widget.floor.electricalPoints.where((p) => p.id == _previewLampId).firstOrNull;
    final current = widget.floor.electricalPoints.where((p) => p.id == _previewControllerId).firstOrNull;
    final master=current!=null&&_master(current.id);
    final targets=master?MasterLight.targets(widget.floor,current.id):<String>{};
    final glowing=targets.any(_activeLightGroups.contains);
    final hasSwitch = review.hasSwitch;
    final spare = review.freeKeys.where((k) => lamp == null &&
        k.pointId == current?.id && k.kind != ElectricalLightControlKind.intermediate).toList();
    final pending = review.pending;
    return Padding(padding:const EdgeInsets.all(8),child:ZamerGlassSurface(
      radius:16,padding:const EdgeInsets.all(10),
      child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children:[
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(current == null ? 'Тест света' : _pointName(current),
              maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700)),
            Text('Горит $litCount из ${review.lampCount}', style: ZamerTypography.caption),
          ])),
          if(master || selected.isNotEmpty && groups.length>selected.length)
            IconButton(tooltip:'Все клавиши',onPressed:()=>setState((){
              _previewControllerId=null;_previewLampId=null;
            }),icon:const Icon(Icons.view_week_outlined)),
          TextButton(key: const ValueKey('light-preview-reset'),
            onPressed: _activeLightGroups.isEmpty ? null : () => setState(() { _activeLightGroups.clear();_rockers.clear(); }),
            child: const Text('Погасить всё')),
          IconButton(key:const ValueKey('light-preview-close'),tooltip:'Завершить проверку',
            onPressed:_closeLightPreview,icon:const Icon(Icons.close)),
        ]),
        Row(children: [
          Expanded(child: TextButton.icon(
            key: const ValueKey('light-review-open'),
            style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4)),
            icon: Icon(review.issues.isEmpty ? Icons.list_alt : Icons.warning_amber_rounded, size: 18),
            label: FittedBox(child: Text(pending == 0 ? 'Все связи' : review.issues.isEmpty ? 'Без связи · $pending' : 'Проверить · $pending')),
            onPressed: () => _openLightReview(review),
          )),
          Expanded(child: TextButton.icon(
            key: const ValueKey('light-preview-all'),
            style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4)),
            icon: const Icon(Icons.lightbulb_outline, size: 18),
            label: const FittedBox(child: Text('Включить всё')),
            onPressed: groups.isEmpty ? null : () => setState(() {
              _activeLightGroups = groups.map((g) => g.id).toSet();
              _rockers..clear()..addAll(groups.map((g)=>(g.id,g.pointId,g.channel)));
              _previewLampId = null;
              _previewControllerId = null;
              _lightHint = null;
            }),
          )),
        ]),
        if(selected.isEmpty && groups.isNotEmpty && current==null && lamp==null) _keysPanel(groups),
        if(master) SizedBox(height:84,child:Row(children:[
          TestRocker(key:const ValueKey('master-key'),on:glowing,down:glowing,
            label:glowing?'Погасить':'Включить',press:()=>setState(()=>_pressMaster(current.id))),
          Expanded(child:Text(targets.isEmpty?'Нет подключённых групп':'Мастер · групп ${targets.length}')),
        ])) else if (selected.isEmpty) ...[
          Text(_lightHint ?? (current != null ? 'Выключатель пока не подключён'
              : !hasSwitch ? 'Добавь выключатель на план'
              : groups.isEmpty ? 'Нажми на выключатель, чтобы подключить свет'
              : 'Нажми клавишу внизу или выключатель на плане')),
          if (current != null || (hasSwitch && (groups.isEmpty || lamp != null)))
            FilledButton.icon(key: const ValueKey('light-preview-connect'),
              onPressed: () {
                if (lamp != null) {
                  _startLampEdit(lamp);
                } else if (current == null) {
                  _openLightGroups();
                } else {
                  _connectSwitch(current);
                }
              }, icon: const Icon(Icons.link),
              label: Text(lamp == null ? 'Подключить свет' : 'Выбрать выключатель')),
        ] else ...[
          if (selected.length + spare.length > 1)
            const Text('Выбери клавишу', style: ZamerTypography.caption),
          SizedBox(height:84,child:ListView(
          scrollDirection:Axis.horizontal,children:[
            for(final group in selected)
              Padding(padding:const EdgeInsets.only(right:6),child:ElectricalLightControlService.isImpulse(widget.floor,group)
                ?ActionChip(key:ValueKey('light-preview-impulse-${group.id}'),
                  avatar:Icon(_activeLightGroups.contains(group.id)?Icons.lightbulb:Icons.touch_app,size:18),
                  label:Text(_activeLightGroups.contains(group.id)?'Импульс · свет включён':'Импульс · свет выключен'),
                  onPressed:()=>setState(()=>_activeLightGroups=ElectricalLightControlService.toggle(widget.floor,_activeLightGroups,group.id)))
                :TestRocker(key:ValueKey('light-preview-key-${group.id}'),
                  label:_keyTitle(group,_previewControllerId!),on:_activeLightGroups.contains(group.id),
                  down:_rockers.contains((group.id,_previewControllerId!,group.controllers.firstWhere((r)=>r.pointId==_previewControllerId).channel)),
                  press:(){
                    HapticFeedback.selectionClick();
                    setState(()=>_clickKey(group,group.controllers.firstWhere((r)=>r.pointId==_previewControllerId)));
                  })),
            for (final o in spare)
              Padding(padding: const EdgeInsets.only(right: 6), child: ActionChip(
                key: ValueKey('light-preview-free-${o.pointId}-${o.mechanismId}-${o.channel}'),
                avatar: const Icon(Icons.add_link, size: 18),
                label: Text(current!.modules.length > 1 ? o.name : 'Клавиша ${o.channel} · Подключить'),
                onPressed: () => _useFreeKey(o),
              )),
          ],
        )),
        ],
        for(final group in selected.where((g)=>ElectricalLightControlService.isDimmer(widget.floor,g)))
          Row(children:[
            const Icon(Icons.brightness_6_outlined,size:20),
            Expanded(child:Slider(key:ValueKey('light-preview-dimmer-${group.id}'),
              min:0,max:1,divisions:100,
              value:_activeLightGroups.contains(group.id)?(_previewDimmerLevels[group.id]??1):0,
              onChanged:(v)=>_setPreviewDimmer(group,v))),
            SizedBox(width:44,child:Text(
              '${((_activeLightGroups.contains(group.id)?(_previewDimmerLevels[group.id]??1):0)*100).round()}%',
              textAlign:TextAlign.end)),
          ]),
      ])));
  }

  // Keep the live test session while the user explicitly edits a link.
  void _pausePreviewForEdit() {
    if (!_lightPreview) return;
    _pausedTest = (point: _returnToPoint, camera: _camera);
    _lightPreview = false;
    _camera = null;
  }

  Future<void> _useFreeKey(ElectricalLightControlOption key) async {
    if (key.kind == ElectricalLightControlKind.intermediate) return;
    final p = widget.floor.electricalPoints.where((p) => p.id == key.pointId).firstOrNull;
    if (p == null || widget.floor.lightGroups.any(key.matches)) return;
    final options = ElectricalLightControlService.options(p);
    if (!options.any((o) => o.ref.same(key.ref))) return;
    await _beginLightEdit(ElectricalLightGroup(
      id: _id('light-group'), name: options.length == 1 ? _pointName(p) : key.name,
      pointId: key.pointId, mechanismId: key.mechanismId,
      channel: key.channel, lightIds: const [],
    ));
  }

  Future<void> _openLightReview(ElectricalLightReview review) async {
    final before = jsonEncode(widget.floor.toJson());
    final choice = await showModalBottomSheet<Object>(
      context: context, showDragHandle: true, isScrollControlled: true, useSafeArea: true,
      builder: (_) => ElectricalLightReviewSheet(review: review, floor: widget.floor,
          controllerLabel: _controllerLabel, active: _activeLightGroups),
    );
    if (!mounted || choice == null || !_lightPreview) return;
    if (before != jsonEncode(widget.floor.toJson())) {
      setState(() {});
      return;
    }
    if (choice is ElectricalPoint) {
      _startLampEdit(choice);
    } else if (choice is ElectricalLightControlOption) {
      await _useFreeKey(choice);
    } else if (choice is ElectricalLightGroup) {
      if (!review.groups.contains(choice)) {
        await _openLightGroups();
        return;
      }
      setState(() {
        _camera = null;
        _lightHint = null;
        _activeLightGroups = {choice.id};
        _previewLampId = choice.lightIds.first;
        _previewControllerId = choice.pointId;
      });
    }
  }

  void _finishLightEdit({bool saved = false}) {
    if (_savingLight) return;
    final paused = _pausedTest;
    setState(() {
      if (paused != null) {
        _pausedTest = null;
        _lightPreview = true;
        _returnToPoint = paused.point;
        _selectedId = null;
        if (saved) {
          final valid = ElectricalLightControlService.validGroups(widget.floor);
          final ids = valid.map((g) => g.id).toSet();
          _activeLightGroups.removeWhere((id) => !ids.contains(id));
          _previewDimmerLevels.removeWhere((id, _) => !ids.contains(id));
          final id = _editingLamp != null ? _lampTarget?.id :
              _lightTargets.isNotEmpty ? _lightDraft?.id :
              _keys?.groups.where((g) => ids.contains(g.id)).firstOrNull?.id;
          final group = valid.where((g) => g.id == id).firstOrNull;
          _previewControllerId = group?.pointId;
          _previewLampId = _editingLamp?.id ?? group?.lightIds.first;
          if (group != null) _activeLightGroups.add(group.id);
          _camera = null;
        } else {
          _camera = paused.camera;
        }
      } else {
        _selectedId = _returnToPoint;
        _returnToPoint = null;
      }
      _editingLamp = null;
      _lampTarget = null;
      _resetLightTools();
      _singleDraft = null;
      _lightHint = null;
      _lightBefore = null;
      _lightTargets.clear();
    });
  }

  void _cancelLightEdit() => _finishLightEdit();

  Future<void> _connectSwitch(ElectricalPoint point) async {
    final keys = ElectricalLightControlService.options(point);
    final direct = keys.length > 1 && keys.every((k) =>
        k.kind == ElectricalLightControlKind.direct && k.mechanismId == keys.first.mechanismId);
    if (!direct && (keys.length != 1 || keys.single.kind == ElectricalLightControlKind.intermediate)) {
      await _openLightGroups(only: point);
      return;
    }
    final key = keys.first;
    final existing = widget.floor.lightGroups.where(key.matches).firstOrNull;
    await _beginLightEdit(existing ?? ElectricalLightGroup(
      id: _id('light-group'), name: _pointName(point), pointId: point.id,
      mechanismId: key.mechanismId, channel: key.channel, lightIds: const [],
    ), sourceId: point.id);
  }

  Future<void> _openLightGroups({ElectricalPoint? only}) async {
    final floor=widget.floor;
    final points = only == null ? floor.electricalPoints : [only];
    final options = points.where((p)=>!_master(p.id)).expand(ElectricalLightControlService.options)
        .where((o) => o.kind != ElectricalLightControlKind.intermediate).toList();
    final linked = floor.lightGroups.where((g) => only == null || g.usesPoint(only.id));
    final free = options.where((o) => !floor.lightGroups.any(o.matches)).toList();
    final action=await showModalBottomSheet<({ElectricalLightGroup group,bool delete})>(
      context:context,showDragHandle:true,useSafeArea:true,isScrollControlled:true,
      builder:(sheet)=>SafeArea(top:false,child:ConstrainedBox(
        constraints:BoxConstraints(maxHeight:MediaQuery.sizeOf(sheet).height*.75),
        child:ListView(shrinkWrap:true,padding:const EdgeInsets.fromLTRB(12,0,12,16),children:[
          ListTile(title: Text(only == null ? 'Подключить свет' : _pointName(only)),
            subtitle: Text(only == null ? 'Выбери выключатель, затем отметь светильники на плане' : 'Выбери клавишу')),
          for (final g in linked)
            ListTile(key: ValueKey('light-group-${g.id}'),
              leading: const Icon(Icons.link),
              title: Text(only == null ? g.name : _keyTitle(g, only.id)),
              subtitle: Text(ElectricalLightControlService.problem(floor,g) ??
                  floor.electricalPoints.where((p) => g.lightIds.contains(p.id)).map(_pointName).join(', '),
                  maxLines: 2, overflow: TextOverflow.ellipsis),
              onTap:()=>Navigator.pop(sheet,(group:g,delete:false)),
              trailing:IconButton(tooltip:'Удалить группу',icon:const Icon(Icons.delete_outline),
                onPressed:()=>Navigator.pop(sheet,(group:g,delete:true)))),
          if (linked.isNotEmpty && free.isNotEmpty) const Divider(),
          if (linked.isEmpty && free.isEmpty) ListTile(title: Text(only == null
              ? 'Добавь выключатель на план'
              : 'Сначала выбери проходной выключатель, затем добавь к нему перекрёстный')),
          for (final o in free)
              ListTile(key:ValueKey('light-controller-${o.pointId}-${o.mechanismId}-${o.channel}'),
                title: Text(only != null && only.modules.length == 1 ? 'Клавиша ${o.channel}' : o.name),
                trailing:const Icon(Icons.add),
                onTap:()=>Navigator.pop(sheet,(group:ElectricalLightGroup(
                  id:_id('light-group'),name:o.name,pointId:o.pointId,
                  mechanismId:o.mechanismId,channel:o.channel,lightIds:const []),delete:false))),
        ]),
      )),
    );
    if(!mounted||action==null)return;
    if(action.delete){
      final confirmed=await showDialog<bool>(context:context,builder:(dialog)=>AlertDialog(
        title:const Text('Удалить группу света?'),
        content:const Text('Светильники и выключатели останутся на плане.'),
        actions:[TextButton(onPressed:()=>Navigator.pop(dialog,false),child:const Text('Отмена')),
          FilledButton(onPressed:()=>Navigator.pop(dialog,true),child:const Text('Удалить'))]));
      if(!mounted||confirmed!=true)return;
      _pushUndo();floor.lightGroups.remove(action.group);
      await widget.onChanged();if(mounted)setState((){});return;
    }
    await _beginLightEdit(action.group, sourceId: only?.id);
  }

  Future<void> _beginLightEdit(ElectricalLightGroup initial, {String? sourceId}) async {
    final floor = widget.floor;
    var draft = initial;
    final firstKind=ElectricalLightControlService.kindFor(floor,draft.controllers.first);
    if(firstKind==ElectricalLightControlKind.twoWay||firstKind==ElectricalLightControlKind.button){
      final edited=firstKind==ElectricalLightControlKind.button
        ?await _chooseImpulseControllers(draft):await _chooseAdditionalControllers(draft);
      if(!mounted||edited==null)return;
      draft=edited;
    }
    setState((){
      _pausePreviewForEdit();
      _resetLightTools();
      _singleDraft = draft;
      _keys = ElectricalKeyDraft.open(floor, draft);
      _lightBefore=jsonEncode(floor.toJson());
      _returnToPoint = sourceId ?? draft.pointId;
      _lightHint = null;
      _singleTargets..clear()..addAll(draft.lightIds);
      _labMulti=false;_labSelection.clear();_mode=ElectricalMode.select;
      _addArcOpen=false;_wireStartId=null;_selectedId=null;
    });
  }

  Future<ElectricalLightGroup?> _chooseImpulseControllers(ElectricalLightGroup draft) async {
    final floor=widget.floor;
    final options=floor.electricalPoints.expand(ElectricalLightControlService.options)
      .where((o)=>o.kind==ElectricalLightControlKind.button&&!o.ref.same(draft.controllers.first)&&
        !floor.lightGroups.any((g)=>g.id!=draft.id&&o.matches(g))).toList();
    final selected=<ElectricalLightControlRef>[...draft.additionalControllers];
    final relay=draft.relayId??'relay-${draft.id}';
    return showModalBottomSheet<ElectricalLightGroup>(context:context,
      showDragHandle:true,useSafeArea:true,isScrollControlled:true,
      builder:(sheet)=>StatefulBuilder(builder:(context,update)=>SafeArea(top:false,
        child:ConstrainedBox(constraints:BoxConstraints(maxHeight:MediaQuery.sizeOf(sheet).height*.78),
          child:Column(mainAxisSize:MainAxisSize.min,children:[
            const ListTile(leading:Icon(Icons.electrical_services),title:Text('Импульсное реле'),
              subtitle:Text('Одна логическая группа, одна или несколько кнопок. Физическое устройство в щите пока не назначено.')),
            ListTile(title:const Text('Первая кнопка'),subtitle:Text(draft.name),trailing:const Icon(Icons.check)),
            Flexible(child:ListView(shrinkWrap:true,children:[
              for(final o in options)
                CheckboxListTile(key:ValueKey('light-impulse-${o.pointId}-${o.mechanismId}-${o.channel}'),
                  title:Text(o.name),value:selected.any(o.ref.same),
                  onChanged:(v)=>update((){
                    if(v==true){if(!selected.any(o.ref.same))selected.add(o.ref);}
                    else{selected.removeWhere(o.ref.same);}
                  })),
              if(options.isEmpty)const ListTile(title:Text('Дополнительных свободных кнопок нет')),
            ])),
            Padding(padding:const EdgeInsets.all(12),child:FilledButton(
              key:const ValueKey('light-impulse-confirm'),
              onPressed:()=>Navigator.pop(sheet,draft.withRelay(relay,selected)),
              child: Text(_editingLamp == null ? 'Выбрать светильники' : 'Продолжить'))),
          ])))));
  }

  Future<ElectricalLightGroup?> _chooseAdditionalControllers(ElectricalLightGroup draft) {
    return Navigator.of(context).push<ElectricalLightGroup>(MaterialPageRoute(
      builder: (_) => ElectricalMultiwayPicker(
        floor: widget.floor, initial: draft, assets: _iconAssets, furniture: _showLabFurniture,
        nextLabel: _editingLamp != null ? 'Продолжить' :
            _lightDraft != null ? 'Готово' : 'Выбрать светильники',
        fit: (size) {
          final t = _fitTx(size);
          return (scale: t.scale, origin: t.origin);
        },
      ),
    ));
  }

  Future<void> _reviseMultiway(ElectricalLightGroup current) async {
    final edited = await _chooseAdditionalControllers(current.withLights(_lightTargets));
    if (!mounted || edited == null || _singleDraft != current) return;
    setState(() {
      _singleDraft = edited;
      _lightPick = _LightPick.single;
      _lightHint = null;
      _lightRooms = null;
      _draftLit = false;
      _testedPoints.clear();
    });
  }

  Future<void> _saveLightGroup() async {
    final draft=_lightDraft;
    final lamp = _editingLamp;
    if ((draft == null && lamp == null) || _savingLight) return;
    final keys = _keys;
    if (keys != null && keys.detached.isNotEmpty) {
      final confirmed = await showDialog<bool>(context: context, builder: (dialog) => AlertDialog(
        title: Text(keys.detached.length == 1 ? 'Освободить клавишу ${keys.detached.single}?'
            : 'Освободить клавиши ${keys.detached.join(', ')}?'),
        content: const Text('Прежние связи будут сняты. Все светильники останутся на плане.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Вернуться')),
          FilledButton(key: const ValueKey('confirm-empty-keys'),
              onPressed: () => Navigator.pop(dialog, true), child: const Text('Сохранить')),
        ],
      ));
      if (!mounted || confirmed != true || keys != _keys || _savingLight) return;
    }
    if(_lightBefore!=jsonEncode(widget.floor.toJson())){
      _cancelLightEdit();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('План изменился. Открой группу ещё раз.')));
      return;
    }
    try{
      final next = lamp == null
          ? keys?.propose(widget.floor) ?? ElectricalLightControlService.put(widget.floor, draft!.withLights(_lightTargets))
          : ElectricalLightControlService.assignLamp(widget.floor, lamp.id, _lampTarget);
      if(jsonEncode(next.toJson())!=_lightBefore){
        setState(() => _savingLight = true);
        try {
          final before = _lightBefore!;
          widget.floor.restoreFrom(next);
          try {
            await widget.onChanged();
          } catch (_) {
            widget.floor.restoreFrom(FloorPlan.fromJson(jsonDecode(before) as Map<String, dynamic>));
            if (mounted) {
              setState(() => _lightHint = 'Не удалось сохранить. Попробуй ещё раз');
            }
            return;
          }
          _undo.add(before);
          if (_undo.length > 50) _undo.removeAt(0);
          _redo.clear();
        } finally {
          if (mounted) setState(() => _savingLight = false);
        }
      }
      if (mounted) _finishLightEdit(saved: true);
    }on FormatException catch(e){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.message)));
    }
  }

  void _resetLightTools() {
    _keys = null;
    _testedPoints.clear();
    _lightPick = _LightPick.single;
    _draftLit = false;
    _lightRooms = null;
    _selectionHistory.clear();
  }

  void _rememberLightSelection() {
    _selectionHistory.add((key: _keys?.index ?? 0, slots: [
      for (final s in _keys?.slots ?? [_singleTargets]) Set<String>.of(s),
    ]));
    if (_selectionHistory.length > 32) _selectionHistory.removeAt(0);
  }

  void _undoLightSelection() {
    if (_savingLight || _selectionHistory.isEmpty) return;
    setState(() {
      final previous = _selectionHistory.removeLast();
      final keys = _keys;
      if (keys != null) keys.index = previous.key;
      final slots = keys?.slots ?? [_singleTargets];
      for (var i = 0; i < slots.length; i++) {
        slots[i]..clear()..addAll(previous.slots[i]);
      }
      _refreshDraftRooms();
      _lightHint = null;
    });
  }

  void _changeLightPick(_LightPick pick) {
    final draft = _lightDraft;
    if (draft == null || _savingLight) return;
    if (pick == _LightPick.test) {
      String? issue;
      if (_keys != null) {
        try {
          _keys!.propose(widget.floor);
        } on FormatException catch (e) {
          issue = e.message;
        }
      } else {
        issue = ElectricalLightControlService.problem(widget.floor, draft.withLights(_lightTargets));
      }
      if (issue != null || _lightBefore != jsonEncode(widget.floor.toJson())) {
        setState(() => _lightHint = issue ?? 'План изменился. Открой группу ещё раз.');
        return;
      }
    }
    setState(() {
      _testedPoints.clear();
      _lightPick = pick;
      _refreshDraftRooms();
      _draftLit = pick == _LightPick.test;
      final keys = _keys;
      if (keys != null) {
        keys.lit.clear();
        if (_draftLit) {
          if (_lightTargets.isEmpty) keys.index = keys.slots.indexWhere((s) => s.isNotEmpty);
          keys.lit.add(keys.index);
        }
      }
      _lightHint = null;
    });
  }

  void _tapLightRoom(Offset position, Size size) {
    final mm = _screenToMm(position, size);
    final room = _lightRooms?.at(Offset(mm.x, mm.y));
    setState(() {
      if (room == null) {
        _lightHint = 'Нажми внутри комнаты или выбери лампы по одной';
        return;
      }
      if (room.available.isEmpty) {
        _lightHint = room.busyCount > 0
            ? 'Все лампы здесь уже подключены к другим клавишам'
            : 'В этой комнате нет доступных ламп';
        return;
      }
      final next = room.toggle(_lightTargets);
      final delta = next.length - _lightTargets.length;
      _rememberLightSelection();
      _lightTargets..clear()..addAll(next);
      final skipped = room.busyCount == 0 ? '' : ' · занято ${room.busyCount}';
      _lightHint = '${room.name} · ${delta > 0 ? 'добавлено' : 'снято'} ${delta.abs()}$skipped';
    });
  }

  String _pickHint() {
    if (_lightHint != null) return _lightHint!;
    if (_lightPick == _LightPick.test) {
      if (_keys != null) return 'Нажимай клавиши ниже, чтобы проверить свет';
      final group = _lightDraft!;
      if (group.additionalControllers.isNotEmpty && group.relayId == null) {
        final state = _draftLit ? 'включён' : 'выключен';
        return 'Проверено ${_testedPoints.length} из ${group.controllers.length} · свет $state. Нажимай выключатели на плане';
      }
      return _draftLit ? 'Свет включён. Нажми выключатель, чтобы погасить'
          : 'Свет выключен. Нажми выключатель, чтобы включить';
    }
    if (_lightPick == _LightPick.rooms) {
      if (_lightRooms!.rooms.isEmpty) return 'Нет замкнутых комнат. Выбирай лампы по одной';
      final count = _lightRooms!.unplaced.length;
      if (count > 0) return 'Нажми внутри комнаты. Ламп вне контура — $count';
      return 'Нажми внутри комнаты. Повторный тап снимет выбор';
    }
    if (!widget.floor.electricalPoints.any(ElectricalLightControlService.isLight)) {
      return 'Сначала добавь светильник на план';
    }
    if (_keys != null) return 'Выбери клавишу и нажми на лампу. Цифра на лампе покажет её клавишу';
    return _lightTargets.isEmpty ? 'Нажми на лампы с плюсом на плане' : 'Повторное нажатие снимает выбор';
  }

  Widget _lightPickButton(_LightPick mode, String label, IconData icon) {
    final chosen = _lightPick == mode;
    final colors = Theme.of(context).colorScheme;
    return Expanded(child: Semantics(selected: chosen, child: TextButton(
      key: ValueKey('light-pick-${mode.name}'),
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        foregroundColor: chosen ? colors.onPrimary : colors.onSurface,
        backgroundColor: chosen ? colors.primary : Colors.transparent,
      ),
      onPressed: _savingLight || (mode == _LightPick.test && !_hasDraftLights)
          ? null : () => _changeLightPick(mode),
      child: FittedBox(child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 16), const SizedBox(width: 4), Text(label),
      ])),
    )));
  }

  void _toggleDraftLight([String? pointId]) {
    if (_savingLight || _lightPick != _LightPick.test) return;
    if (_keys != null) {
      _selectDraftKey(_keys!.index);
      return;
    }
    setState(() {
      if (pointId != null) _testedPoints.add(pointId);
      _lightHint = null;
      _draftLit = !_draftLit;
    });
  }

  void _refreshDraftRooms() {
    _lightRooms = _lightPick == _LightPick.rooms
        ? ElectricalLightRooms.inspect(widget.floor, _lightDraft!.id, reserved: _busyLights)
        : null;
  }

  void _selectDraftKey(int i) {
    final keys = _keys;
    if (keys == null || _savingLight) return;
    setState(() {
      keys.index = i;
      _lightHint = null;
      if (_lightPick == _LightPick.test) {
        if (!keys.lit.add(i)) keys.lit.remove(i);
        _draftLit = keys.lit.contains(i);
      }
      _refreshDraftRooms();
    });
  }

  String _draftPointTitle(ElectricalLightGroup group) {
    final point = widget.floor.electricalPoints.where((p) => p.id == group.pointId).firstOrNull;
    return point == null ? group.name : _pointName(point);
  }

  Widget _draftKeyRow(ElectricalKeyDraft keys) {
    final testing = _lightPick == _LightPick.test;
    final colors = Theme.of(context).colorScheme;
    Widget button(int i) {
      final g = keys.groups[i];
      final active = testing ? keys.lit.contains(i) : keys.index == i;
      final count = keys.slots[i].length;
      final caption = testing
          ? count == 0 ? 'Свободна' : active ? 'Вкл' : 'Выкл'
          : count == 0 ? 'Свободна' : 'Ламп · $count';
      return Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Semantics(selected: active, child: TextButton(
          key: ValueKey('light-controller-${g.pointId}-${g.mechanismId}-${g.channel}'),
          style: TextButton.styleFrom(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            backgroundColor: active ? (testing ? const Color(0xFFFFD576) : colors.primary)
                : colors.onSurface.withValues(alpha: .07),
            foregroundColor: active ? (testing ? const Color(0xFF2C1A00) : colors.onPrimary) : colors.onSurface,
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6)),
          onPressed: _savingLight || (testing && count == 0) ? null : () => _selectDraftKey(i),
          child: FittedBox(child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Клавиша ${g.channel}', style: const TextStyle(fontWeight: FontWeight.w700)),
            Text(caption, style: const TextStyle(fontSize: 11)),
          ])),
        ))));
    }
    return Row(children: [for (var i = 0; i < keys.groups.length; i++) button(i)]);
  }

  Widget _lightEditBar(){
    final draft=_lightDraft!;
    return Padding(padding:const EdgeInsets.all(8),child:ZamerGlassSurface(radius:16,padding:const EdgeInsets.all(10),
      child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children: [
          if (draft.relayId == null && draft.additionalControllers.isNotEmpty)
            Expanded(child: Align(alignment: Alignment.centerLeft, child: TextButton.icon(
              key: const ValueKey('light-change-places'),
              onPressed: _savingLight ? null : () => _reviseMultiway(draft),
              icon: const Icon(Icons.edit_outlined, size: 16),
              label: Text('Точки · ${draft.controllers.length}', maxLines: 1))))
          else
            Expanded(child: Text(_keys == null ? draft.name : _draftPointTitle(draft), maxLines: 1, overflow: TextOverflow.ellipsis,
                style: ZamerTypography.bodySmall)),
          const SizedBox(width: 6),
          if (_keys == null) Text('Выбрано ${_lightTargets.length}', style: ZamerTypography.caption),
          if (_lightPick == _LightPick.test && _keys != null)
            SizedBox(height: 48, child: Center(child: Text('Горит ${_keys!.glowing.length}',
                style: ZamerTypography.caption)))
          else if (_lightPick == _LightPick.test)
            IconButton(key: const ValueKey('light-draft-toggle'),
              tooltip: _draftLit ? 'Погасить' : 'Включить',
              onPressed: _savingLight ? null : _toggleDraftLight,
              icon: Icon(_draftLit ? Icons.lightbulb : Icons.lightbulb_outline,
                  color: _draftLit ? Colors.amber : null))
          else
            IconButton(key: const ValueKey('light-pick-undo'),
              tooltip: 'Отменить последнее выделение',
              onPressed: _selectionHistory.isEmpty || _savingLight ? null : _undoLightSelection,
              icon: const Icon(Icons.undo_rounded, size: 20)),
        ]),
        if (_keys != null) _draftKeyRow(_keys!),
        Row(children: [
          _lightPickButton(_LightPick.single, 'По одной', Icons.touch_app_outlined),
          _lightPickButton(_LightPick.rooms, 'Комнаты', Icons.meeting_room_outlined),
          _lightPickButton(_LightPick.test, 'Тест', Icons.play_circle_outline),
        ]),
        Text(_pickHint(), maxLines: 2, overflow: TextOverflow.ellipsis, style: ZamerTypography.caption),
        if(draft.relayId!=null)const Text('Импульсное реле · логическая связь'),
        const SizedBox(height:6),
        Row(children:[
          Expanded(child:OutlinedButton(onPressed:_savingLight ? null : _cancelLightEdit,child:const Text('Отмена'))),
          const SizedBox(width:8),
          Expanded(child:FilledButton(key:const ValueKey('light-group-save'),
            onPressed: _savingLight || (!_hasDraftLights && (_keys?.detached.isEmpty ?? true))
                ? null : _saveLightGroup,
            child: Text(_keys != null ? 'Сохранить всё' :
                widget.floor.lightGroups.any((g) => g.id == draft.id) ? 'Сохранить' : 'Подключить'))),
        ]),
      ])));
  }

  Widget _routeControls() {
    final id = _routeCircuitFilterId;
    final circuit = widget.floor.electricalNetwork?.circuits
        .where((c) => c.id == id).firstOrNull;
    return Align(
      alignment: Alignment.centerRight,
      child: Wrap(
        alignment: WrapAlignment.end, spacing: 2, runSpacing: 0,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [

          if (widget.labCompactUi) TextButton.icon(key: const ValueKey('electrical-light-groups'),
            icon: const Icon(Icons.lightbulb_outline, size: 19), label: const Text('Свет'),
            onPressed: () => _openLightGroups()),
          TextButton.icon(
            key: const ValueKey('electrical-direct-route'),
            icon: const Icon(Icons.polyline_outlined, size: 19),
            label: Text(_mode == ElectricalMode.wire ? 'Линия' : 'Трасса'),
            onPressed: () => setState(() {
              _wireStartId = null;
              _addArcOpen = false;
              _mode = _mode == ElectricalMode.wire ? ElectricalMode.select : ElectricalMode.wire;
            }),
          ),
          IconButton(
            key: const ValueKey('electrical-wall-elevation'),
            tooltip: 'Развёртка стены',
            icon: const Icon(Icons.architecture_outlined),
            onPressed: _showWallElevation,
          ),
          IconButton(
            key: const ValueKey('electrical-cable-journal'),
            tooltip: 'Кабельный журнал',
            icon: const Icon(Icons.inventory_2_outlined),
            onPressed: _showCableJournal,
          ),
          if (widget.labCompactUi)
            IconButton(
              key: const ValueKey('electrical-plan-layers'),
              tooltip: 'Слои плана',
              icon: Icon(Icons.layers_outlined, color:
                  !_showLights || !_showPower || !_showJunctions || !_showPointLabels || !_showLabFurniture ||
                  _showMountingDimensions || _show3dRoutes || _showLegacyLines ||
                  _showCrossings || _highlightNamedGroup ? ZamerColors.accent : null),
              onPressed: _showLabLayers,
            )
          else
          PopupMenuButton<String>(
            key: const ValueKey('electrical-plan-layers'),
            tooltip: 'Слои проводки',
            icon: const Icon(Icons.layers_outlined),
            onSelected: (choice) {
              if (choice == 'manual') {
                setState(() { _mode = ElectricalMode.wire; _addArcOpen = false; _wireStartId = null; });
                return;
              }
              if (choice == 'faces') {
                _showWallFaces();
                return;
              }
              setState(() {
                if (choice == 'dimensions') _showMountingDimensions = !_showMountingDimensions;
                if (choice == 'legacy') _showLegacyLines = !_showLegacyLines;
                if (choice == 'physical') _show3dRoutes = !_show3dRoutes;
                if (choice == 'lights') _showLights = !_showLights;
                if (choice == 'power') _showPower = !_showPower;
                if (choice == 'junctions') _showJunctions = !_showJunctions;
                if (choice == 'crossings') _showCrossings = !_showCrossings;
                if (choice == 'all') _routeCircuitFilterId = null;
              });
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'manual', child: Text('Нарисовать черновую линию')),
              CheckedPopupMenuItem(
                key: const ValueKey('electrical-toggle-mounting-dimensions'),
                value: 'dimensions', checked: _showMountingDimensions,
                child: const Text('Монтажные размеры'),
              ),
              CheckedPopupMenuItem(
                value: 'lights',
                checked: _showLights,
                child: const Text('Световые точки'),
              ),
              CheckedPopupMenuItem(
                value: 'power',
                checked: _showPower,
                child: const Text('Розетки, выключатели, щит'),
              ),
              CheckedPopupMenuItem(
                value: 'junctions',
                checked: _showJunctions,
                child: const Text('Распределительные коробки'),
              ),
              CheckedPopupMenuItem(
                key: const ValueKey('electrical-toggle-physical-routes'),
                value: 'physical',
                checked: _show3dRoutes,
                child: const Text('Физические трассы'),
              ),
              CheckedPopupMenuItem(
                value: 'legacy',
                checked: _showLegacyLines,
                child: const Text('Черновые линии'),
              ),
              CheckedPopupMenuItem(
                value: 'crossings',
                checked: _showCrossings,
                child: const Text('Маркеры пересечений'),
              ),
              const PopupMenuItem(
                value: 'faces',
                child: Text('Стороны и отделка стен'),
              ),
              PopupMenuItem(
                value: 'review',
                onTap: _showCrossingsReview,
                child: const Text('Журнал пересечений'),
              ),
              if (id != null)
                const PopupMenuItem(
                  value: 'all', child: Text('Все группы'),
                ),
            ],
          ),
          if (id != null)
            TextButton(
              key: const ValueKey('electrical-selected-route-group'),
              onPressed: () => setState(() => _routeCircuitFilterId = null),
              child: Text(circuit?.name ?? 'Сбросить группу',
                overflow: TextOverflow.ellipsis),
            ),
        ],
      ),
    );
  }

  Future<void> _showLoadInventory() async {
    final board = ElectricalBoardDraftService.create(widget.floor);
    final circuits = board.circuits;
    final total = board.knownConnectedWatts;
    final unrated = board.unratedLoads;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: FractionallySizedBox(
          heightFactor: .75,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            children: [
              Text('Нагрузки и распределительный щит',
                style: Theme.of(sheet).textTheme.titleLarge),
              const SizedBox(height: 8),
              Text('Известная подключённая мощность: ${total.toStringAsFixed(0)} Вт'
                   ' · групп: ${circuits.length}'),
              const SizedBox(height: 5),
              Text('Оценка по известным мощностям: '
                   '${board.knownLoadAmps.toStringAsFixed(1)} А '
                   'при ${board.voltageV.toStringAsFixed(0)} В / '
                   'cosφ ${board.powerFactor.toStringAsFixed(2)}. '
                   'Не является расчётным током щита.',
                   style: Theme.of(sheet).textTheme.bodySmall),
              if (unrated > 0) Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Не указана нагрузка у ${unrated} точек. '
                  'Расчёт неполный: розетка без мощности не означает 0 Вт.',
                  style: TextStyle(color: Theme.of(sheet).colorScheme.error),
                ),
              ),
              const SizedBox(height: 12),
              if (circuits.isEmpty)
                const Text('Добавь электроточки и присвой им группы '
                    'и расчётную мощность в карточках точек.'),
              for (final circuit in circuits)
                Card(
                  child: ListTile(
                    title: Text(circuit.load.name),
                    subtitle: Text(
                      '${circuit.load.loadCount} точек · '
                      '${circuit.load.connectedWatts.toStringAsFixed(0)} Вт'
                      ' · ≈${circuit.load.estimatedAmps.toStringAsFixed(1)} А '
                      '(известные нагрузки)\n'
                      '${circuit.runCount} трасс · '
                      '${circuit.routedCableMeters.toStringAsFixed(1)} м · '
                      '${circuit.cableTypes.isEmpty ? 'кабель не указан' : circuit.cableTypes.join(', ')}\n'
                      '${circuit.protectiveDeviceStatus}'),
                    isThreeLine: true,
                    trailing: circuit.incomplete || circuit.hasUnassignedCircuit
                      ? const Icon(Icons.warning_amber_rounded) : null,
                  ),
                ),
              if (board.crossCircuitRuns > 0)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'Ошибка группировки: ${board.crossCircuitRuns} '
                    'кабельных линий связывают точки разных групп.',
                    style: TextStyle(color: Theme.of(sheet).colorScheme.error),
                  ),
                ),
              const SizedBox(height: 12),
              Text('Эскиз секций щита', style: Theme.of(sheet).textTheme.titleMedium),
              const SizedBox(height: 4),
              Text('Условная последовательность функций, без привязки '
                   'к DIN-модулям, номиналам и клеммам.',
                   style: Theme.of(sheet).textTheme.bodySmall),
              const SizedBox(height: 9),
              SizedBox(
                key: const ValueKey('electrical-board-section-draft'),
                height: 84,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final section in board.sections)
                      Container(
                        width: 103,
                        margin: const EdgeInsets.only(right: 6),
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          color: Theme.of(sheet).colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(
                            color: Theme.of(sheet).colorScheme.outlineVariant),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(section.label, maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 12)),
                            const SizedBox(height: 5),
                            Text(section.role, maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 9.5)),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 13),
              Text('Данные, необходимые для проекта щита',
                style: Theme.of(sheet).textTheme.titleMedium),
              for (final item in board.requiredChecks)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.check_box_outline_blank_rounded,
                        size: 17, color: Theme.of(sheet).colorScheme.outline),
                      const SizedBox(width: 7),
                      Expanded(child: Text(item,
                        style: Theme.of(sheet).textTheme.bodySmall)),
                    ],
                  ),
                ),
              const SizedBox(height: 12),
              Text('Подбор автоматов и схема сборки щита',
                style: Theme.of(sheet).textTheme.titleMedium),
              const SizedBox(height: 6),
              const Text('Это предварительная ведомость, не готовая '
                'спецификация защитных аппаратов. Для подбора нужны '
                'сечение и материал жил, способ прокладки, длина линии, '
                'допустимый ток кабеля, ток короткого замыкания, '
                'система заземления, УЗО/дифзащита и действующие нормы. '
                'Номинал автомата только по сумме ватт выбирать нельзя.'),
            ],
          ),
        ),
      ),
    );
  }

  double _runLength(ElectricalRun r) {
    ElectricalPoint? a, b;
    for (final p in widget.floor.electricalPoints) {
      if (p.id == r.startPointId) a = p;
      if (p.id == r.endPointId) b = p;
    }
    if (a == null || b == null) return 0;
    final base = r.routeMode == 'orthogonal'
        ? (a.xMm - b.xMm).abs() + (a.yMm - b.yMm).abs()
        : math.sqrt(math.pow(a.xMm - b.xMm, 2) + math.pow(a.yMm - b.yMm, 2));
    return base / 1000 * (1 + r.reservePct / 100);
  }

  Future<void> _quickPointHeight(ElectricalPoint point) async {
    final oldProblem = ElectricalMountingService.problem(widget.floor, point);
    if (point.mounting != null && oldProblem != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Сначала обнови монтажную базу: $oldProblem')));
      return;
    }
    final controller = TextEditingController(text: _mm(point.heightMm));
    final route = DialogRoute<double>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Высота центра от чистого пола'),
        content: TextField(
          key: const ValueKey('electrical-quick-height-input'),
          autofocus: true,
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(suffixText: 'мм'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog),
              child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(dialog,
              double.tryParse(controller.text.replaceAll(',', '.'))),
              child: const Text('Применить')),
        ],
      ),
    );
    final value = await Navigator.of(context).push(route);
    await route.completed;
    controller.dispose();
    if (value == null || !mounted) return;
    final wall = point.wallId == null
        ? null : widget.floor.wallById(point.wallId!);
    final limit = wall?.heightOverrideMm ?? widget.floor.defaultHeightMm;
    if (!value.isFinite || value < 0 || value > limit) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Высота должна быть от 0 до ${_mm(limit)} мм.')));
      return;
    }
    if ((point.heightMm - value).abs() < .001) return;
    final assignment = point.datumAssignment;
    if (assignment != null) {
      try {
        final issue = ElectricalDatumAssignmentService.problem(widget.floor, point);
        if (issue != null) throw FormatException(issue);
        final next = ElectricalDimensionEdit.propose(widget.floor, point,
          assignment.datumId, assignment.fromDatumMm, heightMm: value);
        _pushUndo();
        final index = widget.floor.electricalPoints.indexWhere((p) => p.id == point.id);
        widget.floor.electricalPoints[index] = next;
    await _saveMoved();
        if (mounted) setState(() {});
      } on FormatException catch (error) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message)));
      }
      return;
    }
    final oldMount = point.mounting;
    ElectricalMounting? newMount;
    if (oldMount != null) {
      newMount = ElectricalMounting(
        wallId: oldMount.wallId,
        datumNodeId: oldMount.datumNodeId,
        datumName: oldMount.datumName,
        datumInsetMm: oldMount.datumInsetMm,
        distanceMm: oldMount.distanceMm,
        heightAboveFinishedFloorMm: value,
        wallSide: oldMount.wallSide,
        geometrySnapshot: oldMount.geometrySnapshot,
        source: oldMount.source,
        finishedFloorAboveSlabMm: oldMount.finishedFloorAboveSlabMm,
        measurementUncertaintyMm: oldMount.measurementUncertaintyMm,
      );
      try {
        ElectricalMountingService.apply(widget.floor,
            ElectricalPoint.fromJson(point.toJson()), newMount);
      } on FormatException catch (error) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(error.message)));
        return;
      }
    }
    final proposed = ElectricalPoint.fromJson(point.toJson());
    if (newMount == null) {
      proposed.heightMm = value;
    } else {
      ElectricalMountingService.apply(widget.floor, proposed, newMount);
    }
    final frameIssue = ElectricalFrameGeometry.placementIssue(
        widget.floor, proposed) ??
        ElectricalFrameGeometry.conflictWithFrames(widget.floor, proposed);
    if (frameIssue != null) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(frameIssue)));
      return;
    }
    _pushUndo();
    if (newMount == null) {
      point.heightMm = value;
    } else {
      ElectricalMountingService.apply(widget.floor, point, newMount);
    }
    await _saveMoved();
    if (mounted) setState(() {});
  }

  void _scrollFanOuter(double delta) {
    _fanScrollAccumulation += delta;
    if (_fanScrollAccumulation.abs() < 28) return;
    final step = _fanScrollAccumulation > 0 ? 1 : -1;
    _fanScrollAccumulation = 0;
    setState(() => _fanOuterIndex = (_fanOuterIndex + step + 10) % 10);
  }

  Offset? _planLocalFromGlobal(Offset global) {
    final render = _planCanvasKey.currentContext?.findRenderObject();
    if (render is! RenderBox || !render.hasSize) return null;
    final local = render.globalToLocal(global);
    if (!(Offset.zero & render.size).contains(local)) return null;
    // A long press released on its own tool must not create a point
    // beneath the overlay controls.
    final fan = _fanGeometryKey.currentContext?.findRenderObject();
    if (fan is RenderBox && fan.hasSize &&
        (Offset.zero & fan.size).contains(fan.globalToLocal(global))) {
      return null;
    }
    return local;
  }

  void _fanLongPressMove(Offset global) {
    final local = _planLocalFromGlobal(global);
    if (_placingAt != local) setState(() => _placingAt = local);
  }

  void _fanLongPressDrop(ElectricalPointType type, Offset global) {
    final local = _planLocalFromGlobal(global);
    setState(() => _placingAt = null);
    if (local == null || _viewportSize.isEmpty) return;
    setState(() {
      _type = type;
      _mode = ElectricalMode.add;
      _addArcOpen = false;
      _labSuppressTap = false;
    });
    _tap(TapUpDetails(kind: PointerDeviceKind.touch,
        localPosition: local), _viewportSize);
  }

  Future<void> _duplicatePoint(ElectricalPoint original) async {
    final raw = Map<String, dynamic>.from(original.toJson())
      ..['id'] = _id('ep')
      ..['mounting'] = null
      ..remove('datumAssignment');
    final copy = ElectricalPoint.fromJson(raw);
    ElectricalMechanismEdit.clearAssignments(copy);
    final wallId = original.wallId;
    if (wallId != null && original.wallOffsetMm != null) {
      final wall = widget.floor.wallById(wallId);
      final a = wall == null ? null : widget.floor.nodeById(wall.startNodeId);
      final b = wall == null ? null : widget.floor.nodeById(wall.endNodeId);
      if (wall == null || a == null || b == null) return;
      final length = widget.floor.wallLengthMm(wall);
      final distance = ElectricalFrameGeometry.halfWidthMm(original) * 2 + 60;
      bool accepted = false;
      for (final signedDistance in <double>[distance, -distance]) {
        final station = original.wallOffsetMm! + signedDistance;
        if (station < 0 || station > length) continue;
        final t = station / length;
        copy.wallOffsetMm = station;
        copy.xMm = a.xMm + (b.xMm - a.xMm) * t;
        copy.yMm = a.yMm + (b.yMm - a.yMm) * t;
        if (ElectricalFrameGeometry.placementIssue(widget.floor, copy) ==
                null &&
            ElectricalFrameGeometry.conflictWithFrames(
                widget.floor, copy) == null) {
          accepted = true;
          break;
        }
      }
      if (!accepted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Нет свободного места для копии на стене.')));
        return;
      }
    } else {
      copy.xMm += 500;
      copy.yMm += 500;
    }
    _pushUndo();
    widget.floor.electricalPoints.add(copy);
    await widget.onChanged();
    if (mounted) setState(() => _selectedId = copy.id);
  }

  Future<void> _flipWallSide(ElectricalPoint point) async {
    final wallId = point.wallId;
    if (wallId == null) return;
    final roomSides = GeometryService.roomFaces(widget.floor)
        .expand((room) => room.edges)
        .where((edge) => edge.wallId == wallId).length;
    if (roomSides < 2) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('У этой стены нет второй внутренней стороны.')));
      return;
    }
    final proposed = ElectricalPoint.fromJson(point.toJson())
      ..wallSide = -point.wallSide;
    final problem = ElectricalFrameGeometry.placementIssue(
        widget.floor, proposed) ??
        ElectricalFrameGeometry.conflictWithFrames(widget.floor, proposed);
    if (problem != null) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(problem)));
      return;
    }
    _pushUndo();
    point.wallSide = proposed.wallSide;
    // Opposite face means the old named datum / mounting face is not valid.
    point.mounting = null;
    point.datumAssignment = null;
    await widget.onChanged();
    if (mounted) setState(() {});
  }

  Future<void> _deleteSelectedPoint(ElectricalPoint point) async {
    if (ElectricalJunctionEditService.pointInUse(
        widget.floor.electricalNetwork, point.id)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Точка подключена к сети. Сначала убери связи.')));
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Удалить электроточку?'),
        content: Text(ElectricalLightControlService.pointInUse(widget.floor,point.id)
          ? 'Остальные приборы останутся на плане. Неполные связи света и ручные линии этой точки будут удалены.'
          : 'Ручные линии, подключённые к точке, будут удалены.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false),
              child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(context, true),
              child: const Text('Удалить')),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await _commitPlan(PlanTools.remove(widget.floor,point.id));
  }

  Future<void> _showPointActions(ElectricalPoint point) async {
    final selectedId = point.id;
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  title: Text(point.label.isEmpty
                      ? point.type.label : point.label),
                  subtitle: const Text('Действия с электроточкой'),
                ),
                for (final action in const <(String, IconData, String)>[
                  ('properties', Icons.tune_rounded, 'Свойства и рамка'),
                  ('datum', Icons.straighten, 'Монтажная привязка'),
                  ('load', Icons.bolt_outlined, 'Группа и нагрузка'),
                  ('elevation', Icons.architecture_outlined, 'Развёртка стены'),
                  ('duplicate', Icons.copy_outlined, 'Создать копию'),
                  ('side', Icons.flip_outlined, 'Сторона стены'),
                ])
                  ListTile(
                    key: ValueKey('electrical-context-${action.$1}'),
                    leading: Icon(action.$2),
                    title: Text(action.$3),
                    onTap: () => Navigator.pop(sheet, action.$1),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    final current = widget.floor.electricalPoints
        .where((p) => p.id == selectedId).firstOrNull;
    if (current == null) return;
    switch (choice) {
      case 'properties': await _editPropertiesDirect(current); return;
      case 'datum':
        if (widget.labCompactUi) { await _chooseLabDatum(current); }
        else { await _editMountingDirect(current); }
        return;
      case 'load': await _editConsumerDraftDirect(current); return;
      case 'elevation': await _showWallElevation(); return;
      case 'duplicate': await _duplicatePoint(current); return;
      case 'side': await _flipWallSide(current); return;
      case 'delete': await _deleteSelectedPoint(current); return;
    }
  }

  void _settleLabArc([double velocity=0]) {
    const stepPixels=148*math.pi/8;
    final current=_labArcScroll.value;
    final momentum=(velocity/stepPixels*.12).clamp(-1.6,1.6).toDouble();
    final target=(current+momentum).roundToDouble();
    _labArcScroll.animateTo(target,
      duration:Duration(milliseconds:(170+momentum.abs()*65).round()),
      curve:Curves.easeOutCubic);
  }

  Widget _labFan() {
    final selected=widget.floor.electricalPoints.where((p)=>p.id==_selectedId).firstOrNull;
    final expanded=_addArcOpen && _mode==ElectricalMode.add;
    const tools=<(ElectricalPointType,String)>[
      (ElectricalPointType.socket,'Розетка'),(ElectricalPointType.switchPoint,'Выкл.'),
      (ElectricalPointType.ceilingLight,'Свет'),(ElectricalPointType.wallLight,'Бра'),
      (ElectricalPointType.frame,'Рамка'),(ElectricalPointType.junctionBox,'Коробка'),
      (ElectricalPointType.panel,'Щит'),(ElectricalPointType.appliance,'Вывод'),
      (ElectricalPointType.tvSocket,'ТВ'),(ElectricalPointType.dataSocket,'LAN'),
    ];
    return TweenAnimationBuilder<double>(
      tween:Tween<double>(begin:0,end:expanded?1:0),
      duration:Duration(milliseconds:expanded?260:200),
      curve:Curves.easeInOutCubic,
      builder:(context,reveal,_) {
        final side=148+60*reveal;
        final center=Offset(side-27,side-27);
        final radius=108+40*reveal;
        Offset at(double r,double angle)=>center+Offset(math.cos(angle),math.sin(angle))*r;
        Widget item({required String key,required Offset pos,required Widget icon,
          required String label,required bool active,required VoidCallback? tap,
          ElectricalPointType? tool,double opacity=1,bool enabled=true}){
          return Positioned(key:ValueKey('position-$key'),left:pos.dx-24,top:pos.dy-24,
            child:IgnorePointer(ignoring:!enabled,child:Opacity(opacity:opacity.clamp(0,1).toDouble(),
              child:GestureDetector(
                key:ValueKey(key),behavior:HitTestBehavior.opaque,
                onTap:tap,
                onLongPressStart:tool==null?null:(_){
                  _labArcScroll.stop();
                  setState(()=>_type=tool);
                },
                onLongPressMoveUpdate:tool==null?null:(d)=>_fanLongPressMove(d.globalPosition),
                onLongPressEnd:tool==null?null:(d)=>_fanLongPressDrop(tool,d.globalPosition),
                onLongPressCancel:tool==null?null:()=>setState(()=>_placingAt=null),
                child:Semantics(button:true,label:label,enabled:enabled&&tap!=null,selected:active,
                  child:SizedBox(width:48,height:48,child:AnimatedContainer(
                    duration:const Duration(milliseconds:150),curve:Curves.easeOut,
                    decoration:BoxDecoration(shape:BoxShape.circle,
                      color:active?ZamerColors.accent.withValues(alpha:.27):Colors.transparent),
                    child:AnimatedScale(scale:active?1.07:1,duration:const Duration(milliseconds:150),
                      curve:Curves.easeOut,
                      child:Opacity(opacity:tap==null ? .35 : 1.0,
                        child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
                          icon,Text(label,maxLines:1,overflow:TextOverflow.ellipsis,
                            style:const TextStyle(fontSize:9,color:Color(0xFFF4EDE5))),
                        ]))),
                  )),
                ),
              ),
            )));
        }
        return SizedBox(key:_fanGeometryKey,width:side,height:side,child:Stack(children:[
          Positioned.fill(child:IgnorePointer(child:CustomPaint(painter:_LabFanArcPainter(center,reveal)))),
          if(reveal>.001) Positioned.fill(child:IgnorePointer(ignoring:!expanded||reveal<.95,
            child:GestureDetector(
              behavior:HitTestBehavior.deferToChild,
              onPanStart:(_){_labArcScroll.stop();_labArcTangent=Offset.zero;},
              onPanUpdate:(details){
                final radial=details.localPosition-center;
                if(radial.distance<1)return;
                _labArcTangent=Offset(-radial.dy,radial.dx)/radial.distance;
                final delta=details.delta.dx*_labArcTangent.dx+details.delta.dy*_labArcTangent.dy;
                _labArcScroll.value+=delta/(148*math.pi/8);
              },
              onPanEnd:(details){
                final v=details.velocity.pixelsPerSecond;
                _settleLabArc(v.dx*_labArcTangent.dx+v.dy*_labArcTangent.dy);
              },
              onPanCancel:()=>_settleLabArc(),
              child:AnimatedBuilder(animation:_labArcScroll,builder:(context,_){
                final position=_labArcScroll.value;
                final base=position.floor();
                return Stack(key:const ValueKey('electrical-two-ring-fan'),children:[
                  for(var j=base-1;j<=base+5;j++)
                    if(j-position>-1 && j-position<5)
                      item(key:'electrical-add-${tools[j%tools.length].$1.name}',
                        pos:at(radius,math.pi+(j-position).clamp(0,4)*math.pi/8),
                        icon:tools[j%tools.length].$1==ElectricalPointType.frame
                          ?const Icon(Icons.view_module_outlined,color:Color(0xFFFFC28C),size:23)
                          :ZamerElectricIcon(kind:electricIconKind(tools[j%tools.length].$1),state:ZamerElectricIconState.fan,size:24),
                        label:tools[j%tools.length].$2,
                        opacity:reveal*math.min(1.0,math.min(j-position+1,5-(j-position))),
                        enabled:j-position>=0&&j-position<=4,
                        active:_type==tools[j%tools.length].$1,
                        tool:tools[j%tools.length].$1,
                        tap:(){
                          final kind=tools[j%tools.length].$1;
                          _labArcScroll.stop();
                          _labArcScroll.value=_labArcScroll.value.roundToDouble();
                          setState((){_type=kind;_mode=ElectricalMode.add;_addArcOpen=false;});
                        }),
                ]);
              }),
            ))),
          item(key:'electrical-fan-select',pos:at(73,math.pi),
            icon:const Icon(Icons.near_me_outlined,color:Color(0xFFF4EDE5),size:23),
            label:'Выбрать',active:_mode==ElectricalMode.select,
            tap:()=>setState((){_mode=ElectricalMode.select;_addArcOpen=false;_wireStartId=null;})),
          item(key:'electrical-fan-add',pos:at(73,math.pi*1.25),
            icon:const Icon(Icons.add_rounded,color:Color(0xFFFFC28C),size:25),
            label:'Добавить',active:_mode==ElectricalMode.add,
            tap:()=>setState((){_mode=ElectricalMode.add;_addArcOpen=!expanded;_selectedId=null;_wireStartId=null;})),
          item(key:'electrical-fan-delete',pos:at(73,math.pi*1.5),
            icon:const Icon(Icons.delete_outline,color:Color(0xFFFF967C),size:23),
            label:'Удалить',active:false,tap:selected==null?null:()=>_deleteSelectedPoint(selected)),
          Positioned(left:center.dx-22,top:center.dy-22,child:SizedBox(width:44,height:44,
            child:Material(color:ZamerColors.accent,shape:const CircleBorder(),
              child:IconButton(key:const ValueKey('electrical-lab-fan-center'),
                tooltip:expanded?'Свернуть веер':'Открыть веер',
                onPressed:()=>setState((){_addArcOpen=!expanded;if(_addArcOpen){_mode=ElectricalMode.add;_selectedId=null;_wireStartId=null;}}),
                icon:AnimatedRotation(turns:reveal*.125,duration:const Duration(milliseconds:80),
                  child:Icon(expanded?Icons.close:Icons.apps_rounded,color:const Color(0xFF251C16),size:23)))))),
        ]));
      },
    );
  }

  Widget _quickFan() {
    if (widget.labCompactUi) return _labFan();
    final selected = widget.floor.electricalPoints
        .where((p) => p.id == _selectedId).firstOrNull;
    const categories = <(ElectricalPointType, String)>[
      (ElectricalPointType.socket, 'Розетка'),
      (ElectricalPointType.switchPoint, 'Выключ.'),
      (ElectricalPointType.ceilingLight, 'Свет'),
      (ElectricalPointType.tvSocket, 'ТВ'),
      (ElectricalPointType.dataSocket, 'Интернет'),
      (ElectricalPointType.panel, 'Щит'),
      (ElectricalPointType.junctionBox, 'Коробка'),
      (ElectricalPointType.appliance, 'Вывод'),
      (ElectricalPointType.frame, 'Рамка'),
      (ElectricalPointType.wallLight, 'Бра'),
    ];
    final expanded = _addArcOpen && _mode == ElectricalMode.add;
    final compact = widget.labCompactUi;
    final center = compact
        ? (expanded ? const Offset(215, 215) : const Offset(124, 124))
        : (expanded ? const Offset(244, 240) : const Offset(128, 128));
    final size = compact
        ? (expanded ? const Size(252, 252) : const Size(160, 160))
        : (expanded ? const Size(284, 280) : const Size(168, 168));
    final innerRadius = compact ? 40.0 : (expanded ? 66.0 : 48.0);
    final actionRadius = compact ? 112.0 : (expanded ? 132.0 : 116.0);
    Widget sector({required String key, required int slot,
        required double inner, required double outer, required Widget icon,
        required String label, required VoidCallback? onTap,
        bool active = false, bool showLabel = true, ElectricalPointType? draggable}) {
      final angle = math.pi + slot * math.pi / 4;
      final position = center + Offset(math.cos(angle), math.sin(angle)) * ((inner + outer) / 2);
      return Positioned.fill(child: ClipPath(
        clipper: _ElectricalFanSectorClipper(center, inner, outer, slot),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          dragStartBehavior: DragStartBehavior.down,
          onTap: onTap,
          onVerticalDragUpdate: draggable == null ? null
              : (details) => _scrollFanOuter(details.delta.dy),
          onLongPressMoveUpdate: draggable == null ? null
              : (d) => _fanLongPressMove(d.globalPosition),
          onLongPressEnd: draggable == null ? null
              : (d) => _fanLongPressDrop(draggable, d.globalPosition),
          child: Semantics(button: true, enabled: onTap != null, label: label,
            selected: active,
            child: CustomPaint(painter: _ElectricalFanSectorPainter(
                center, inner, outer, slot, active),
              child: Stack(children: [Positioned(
                left: position.dx - 28, top: position.dy - 26,
                child: AnimatedOpacity(duration: Duration(milliseconds: compact ? 140 : 0), opacity: onTap == null ? .35 : 1,
                  child: SizedBox(key: ValueKey(key), width: 56, height: 52, child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [icon, if (showLabel) ...[const SizedBox(height: 3),
                      Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontFamily: 'Roboto', fontSize: 10, color: Color(0xFFF4EDE5)))]],
                  ))),
              )]),
            )),
        ),
      ));
    }
    return SizedBox(key: _fanGeometryKey, width: size.width, height: size.height,
      child: Stack(children: [
        if (expanded) Positioned.fill(child: SizedBox(
          key: const ValueKey('electrical-two-ring-fan'),
          child: Stack(children: [for (var i = 0; i < 3; i++)
            sector(key: 'electrical-add-${categories[(_fanOuterIndex + i) % categories.length].$1.name}',
              slot: i, inner: compact ? 116 : 140, outer: compact ? 218 : 230,
              label: categories[(_fanOuterIndex + i) % categories.length].$2,
              icon: categories[(_fanOuterIndex + i) % categories.length].$1 == ElectricalPointType.frame
                  ? const Icon(Icons.view_module_outlined, color: Color(0xFFFFC28C), size: 30)
                  : ZamerElectricIcon(kind: electricIconKind(categories[(_fanOuterIndex + i) % categories.length].$1),
                      state: ZamerElectricIconState.fan, size: 30),
              active: _type == categories[(_fanOuterIndex + i) % categories.length].$1,
              draggable: categories[(_fanOuterIndex + i) % categories.length].$1,
              onTap: () => setState(() {
                _type = categories[(_fanOuterIndex + i) % categories.length].$1;
                _mode = ElectricalMode.add;
                _addArcOpen = false;
              })),
          ]))),
        sector(key: 'electrical-fan-add', showLabel: compact, slot: 0, inner: innerRadius,
          outer: actionRadius, icon: const Icon(Icons.add_rounded, color: Color(0xFFFFC28C), size: 27),
          label: 'Добавить', active: _mode == ElectricalMode.add,
          onTap: () => setState(() {
             _mode = ElectricalMode.add;
             _addArcOpen = compact ? !expanded : true;
             if (compact) { _selectedId = null; _wireStartId = null; }
           })),
        sector(key: 'electrical-fan-select', showLabel: compact, slot: 1, inner: innerRadius,
          outer: actionRadius, icon: const Icon(Icons.near_me_outlined, color: Color(0xFFF4EDE5), size: 25),
          label: 'Выбрать', active: _mode == ElectricalMode.select,
          onTap: () => setState(() {
             _mode = ElectricalMode.select; _addArcOpen = false;
             if (compact) _wireStartId = null;
           })),
        sector(key: 'electrical-fan-delete', showLabel: compact, slot: 2, inner: innerRadius,
          outer: actionRadius, icon: const Icon(Icons.delete_outline, color: Color(0xFFFF967C), size: 25),
          label: 'Удалить', onTap: selected == null ? null : () => _deleteSelectedPoint(selected)),
        Positioned(left: center.dx - 32, top: center.dy - 32,
          child: SizedBox(width: 64, height: 64,
            child: ZamerGlassSurface(primary: true, radius: 32, padding: EdgeInsets.zero,
              child: !expanded && selected == null && !compact
                  ? Center(child: Tooltip(message: _mode == ElectricalMode.add ? _type.label
                      : _mode == ElectricalMode.select ? 'Выбор объектов' : 'Черновая линия',
                    child: _mode == ElectricalMode.add
                        ? ZamerElectricIcon(kind: electricIconKind(_type), state: ZamerElectricIconState.fan, size: 30)
                        : Icon(_mode == ElectricalMode.select ? Icons.near_me_outlined : Icons.polyline_outlined,
                            color: const Color(0xFF251C16))))
                  : IconButton(
                key: ValueKey(selected != null && !expanded
                    ? 'electrical-selection-actions' : 'electrical-fan-collapse'),
                tooltip: expanded ? 'Свернуть веер' : selected != null ? 'Действия с выбранной точкой' : 'Открыть категории',
                onPressed: () {
                  if (selected != null && !expanded) { _showPointActions(selected); }
                  else { setState(() {
                    _addArcOpen = compact && !expanded;
                    if (_addArcOpen) { _mode = ElectricalMode.add; _wireStartId = null; }
                  }); }
                },
                icon: Icon(expanded ? Icons.keyboard_arrow_down : selected != null ? Icons.more_horiz : Icons.keyboard_arrow_up,
                  color: const Color(0xFF251C16), size: 30),
              )))),
        if (expanded) Positioned(
          top: 8, left: 8,
          child: Material(
            color: ZamerColors.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: ZamerColors.outline)),
            child: TextButton.icon(
              key: const ValueKey('electrical-all-point-types'),
              icon: const Icon(Icons.apps_rounded, size: 17),
              label: const Text('Все точки'),
              onPressed: () async {
                final type = await showModalBottomSheet<ElectricalPointType>(
                  context: context,
                  showDragHandle: true,
                  useSafeArea: true,
                  isScrollControlled: true,
                  builder: (sheet) => SafeArea(
                    top: false,
                    child: SingleChildScrollView(child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const ListTile(title: Text('Тип электроточки'),
                          subtitle: Text('Выбери инструмент, затем место на плане.')),
                        for (final (kind, label) in categories)
                          ListTile(
                            key: ValueKey('electrical-type-list-${kind.name}'),
                            leading: kind == ElectricalPointType.frame
                              ? const Icon(Icons.view_module_outlined)
                              : ZamerElectricIcon(kind: electricIconKind(kind),
                                  state: ZamerElectricIconState.fan, size: 30),
                            title: Text(kind.label),
                            trailing: kind == _type ? const Icon(Icons.check_rounded,
                              color: ZamerColors.accent) : null,
                            onTap: () => Navigator.pop(sheet, kind),
                          ),
                      ],
                    )),
                  ),
                );
                if (!mounted || type == null) return;
                setState(() {
                  _type = type;
                  _mode = ElectricalMode.add;
                  _addArcOpen = false;
                });
              },
            ),
          ),
        ),
      ]));
  }

  Offset _placementPreview(Offset raw, Size size) {
    if (!_needsWall(_type) && !(widget.labCompactUi && !_ceilingBox && _type == ElectricalPointType.junctionBox)) return raw;
    final hit = _nearestWall(_screenToMm(raw, size),
        maxDistanceMm: ElectricalSnapService.captureMm(
            _activePlanScale(), capturePx: 32));
    if (hit == null) return raw;
    final snapped = _snapWallHit(hit);
    final tx = _tx(size);
    return tx.origin + Offset(snapped.point.x * tx.scale,
                             snapped.point.y * tx.scale);
  }

  void _placePanStart(DragStartDetails d) {
    if (_pinchingCamera || _touches.length > 1) return;
    setState(() => _placingAt = d.localPosition);
  }

  void _placePanUpdate(DragUpdateDetails d) {
    if (_pinchingCamera || _touches.length > 1) return;
    setState(() => _placingAt = d.localPosition);
  }

  Future<void> _placePanEnd(Size size) async {
    final at = _placingAt;
    setState(() => _placingAt = null);
    if (at == null || _pinchingCamera || _touches.length > 1) return;
    // Reuse the same validated placement path as tap-to-add.
    await _tap(TapUpDetails(kind: PointerDeviceKind.touch,
        localPosition: at), size);
  }

  Widget _workspaceTabs() {
    const labels = <(ElectricalWorkspaceView, String)>[
      (ElectricalWorkspaceView.pointsRoutes, 'Точки и трассы'),
      (ElectricalWorkspaceView.loads, 'Нагрузки'),
      (ElectricalWorkspaceView.board, 'Щит'),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 3),
      child: Row(
        key: const ValueKey('electrical-three-modes'),
        children: [
          for (final (value, label) in labels)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: MotionPress(child:ZamerGlassSurface(
                  selected: _workspaceView == value,
                  primary: _workspaceView == value,
                  padding: EdgeInsets.zero, radius: 13,
                  child: TextButton(
                  key: value == ElectricalWorkspaceView.loads
                      ? const ValueKey('electrical-load-inventory')
                      : ValueKey('electrical-view-${value.name}'),
                  onPressed: _inLightMode ? null : () {
                    setState(() {
                      _workspaceView = value;
                      _visitedLine=null;
                      _addArcOpen = false;
                    });
                    widget.onWorkspaceViewChanged?.call(value);
                  },
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 3, vertical: 9),
                    minimumSize: const Size(0, 42),
                    backgroundColor: Colors.transparent,
                    foregroundColor: _workspaceView == value
                        ? const Color(0xFF251C16) : const Color(0xFFF4EDE5),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(label, style: const TextStyle(
                        fontFamily: 'Roboto', fontSize: 12, fontWeight: FontWeight.w700)),
                  ),
                ),
                )),
              ),
            ),
        ],
      ),
    );
  }

  String _lineTitle(ElectricalLineProposal line) {
    final room = widget.floor.roomMetas.where((r) =>
        r.id == line.roomId || r.faceKey == line.roomId).firstOrNull;
    final point = widget.floor.electricalPoints.where((p) =>
        line.pointIds.contains(p.id)).firstOrNull;
    final group = line.kind == ElectricalConsumerKind.lighting ? 'Освещение' :
        line.kind == ElectricalConsumerKind.sockets ? 'Розетки' :
        line.critical ? 'Неотключаемая линия' : 'Отдельная линия';
    final location = room?.name ?? (point?.label.trim().isNotEmpty == true
        ? point!.label : null);
    return location == null ? group : '$group · $location';
  }

  void _backToLabPlan() {
    setState(() {
      _workspaceView=ElectricalWorkspaceView.pointsRoutes;
      _addArcOpen=false;
      _mode=ElectricalMode.select;
      _wireStartId=null;
    });
    widget.onWorkspaceViewChanged?.call(_workspaceView);
  }

  Widget _labAuxWorkspace() {
    Widget content;
    try {
      content=_workspaceView==ElectricalWorkspaceView.loads?_loadWorkspace():_boardWorkspace();
    } catch (error, stack) {
      debugPrint('Electrical Lab calculation failed: $error\n$stack');
      content=ListView(padding:const EdgeInsets.all(16),children:[
        const ListTile(leading:Icon(Icons.error_outline),
          title:Text('Не удалось рассчитать нагрузки / щит'),
          subtitle:Text('Проект не изменён. Вернись на план или повтори расчёт.')),
        SelectableText(error.toString()),
        const SizedBox(height:12),
        OutlinedButton(onPressed:()=>setState((){}),child:const Text('Повторить расчёт')),
      ]);
    }
    return Column(children:[
      Padding(padding:const EdgeInsets.fromLTRB(12,4,12,4),
        child:Align(alignment:Alignment.centerLeft,
          child:TextButton.icon(key:const ValueKey('electrical-lab-back-plan'),
            onPressed:_backToLabPlan,icon:const Icon(Icons.arrow_back),
            label:const Text('На план')))),
      Expanded(child:SoftEntry(key:ValueKey(_workspaceView),child:content)),
    ]);
  }

  Future<void> _autoGroupLoads() async {
    final floor = widget.floor;
    final before = jsonEncode(floor.toJson());
    final design = await Navigator.of(context).push<ElectricalDesignDraft>(
      MaterialPageRoute(builder: (_) => ElectricalAutoGroupsView(floor: floor)));
    if (!mounted || design == null) return;
    if (widget.floor != floor || jsonEncode(floor.toJson()) != before) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('План изменился. Открой автогруппировку ещё раз.')));
      return;
    }
    final previous = floor.electricalDesignDraft;
    floor.electricalDesignDraft = design;
    try {
      await widget.onChanged();
    } catch (_) {
      floor.electricalDesignDraft = previous;
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Не удалось сохранить группы. Изменения отменены.')));
      return;
    }
    if (!mounted) return;
    setState(() {
      _undo.add(before);
      if (_undo.length > 50) _undo.removeAt(0);
      _redo.clear();
    });
    final applied = jsonEncode(floor.toJson());
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(persist:false,duration:const Duration(seconds:3),showCloseIcon:true,
        content: const Text('Группы обновлены в щите'),
        action: SnackBarAction(label: 'Отменить', onPressed: () {
          if (mounted && _undo.isNotEmpty && _undo.last == before &&
              jsonEncode(widget.floor.toJson()) == applied) _undoAction();
        })));
  }

  Widget _loadWorkspace() {
    final draft = widget.floor.electricalDesignDraft;
    final lab=widget.labCompactUi?PanelPlan(widget.floor):null;
    final result=draft==null?null:lab?.result??ElectricalDesignEngine.calculate(widget.floor,draft);
    final preview = draft == null ? lab?.result??ElectricalDesignEngine.calculate(widget.floor, ElectricalDesignDraft()) : null;
    final inventory = result ?? preview!;
    final names = lab?.names??ElectricalGroupNames(widget.floor);
    return ListView(
      key: const ValueKey('electrical-loads-workspace'),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 18),
      children: [
        Row(children: [
          Expanded(child: Text('Линии и нагрузки',
              style: Theme.of(context).textTheme.titleMedium)),
          OutlinedButton.icon(
            key: const ValueKey('electrical-design-settings'),
            onPressed: _editSupplySettings,
            icon: const Icon(Icons.tune, size: 17),
            label: const Text('Ввод'),
          ),
        ]),
        if(widget.labCompactUi) EnergyHeader(inventory),
        Card(child: Padding(padding: const EdgeInsets.symmetric(horizontal:10,vertical:6), child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if(!widget.labCompactUi) ElectricalPowerSummary(totals: ElectricalGroupTotals(inventory), lines: inventory.lines.length),
          if(!widget.labCompactUi) const SizedBox(height:10),
          FilledButton.icon(key: const ValueKey('electrical-auto-groups'),
            onPressed: _autoGroupLoads, icon: const Icon(Icons.auto_awesome_outlined, size: 18),
            label: const Text('Автогруппировка')),
          if (widget.labCompactUi)
            OutlinedButton.icon(key: const ValueKey('electrical-auto-routes'),
              onPressed: _autoRoutes, icon: const Icon(Icons.alt_route_rounded, size: 18),
              label: const Text('Автотрассы от щита')),
          if(widget.labCompactUi)
            FilledButton.icon(key:const ValueKey('electrical-generate'),onPressed:_generate,
              icon:const Icon(Icons.hub_outlined,size:18),label:const Text('Сформировать электрику')),
        ]))),
        if(lab!=null)...[
          if(draft==null) const Padding(padding:EdgeInsets.symmetric(vertical:8),
            child:Text('Предварительные группы. Раскрой линию и нажми на прибор, чтобы указать нагрузку.',style:ZamerTypography.caption)),
          if(lab.supply.phasesCount==3) PhaseBalance(lab),
          _directory(lab),
          for(final issue in inventory.issues.where((e)=>e.code=='MISSING_CONSUMER_CLASS'))
            if(names.points[issue.subjectId]!=null)
              ListTile(leading:const Icon(Icons.help_outline),title:Text(names.point(issue.subjectId!)),
                subtitle:const Text('Выбрать тип потребителя'),onTap:()=>_editConsumerDraftDirect(names.points[issue.subjectId]!)),
          if(inventory.issues.any((e)=>e.code!='MISSING_CONSUMER_CLASS'&&e.code!='MISSING_LOAD_ASSUMPTIONS'))
            ExpansionTile(title:const Text('Проверки нагрузок'),children:[
              for(final issue in inventory.issues.where((e)=>e.code!='MISSING_CONSUMER_CLASS'&&e.code!='MISSING_LOAD_ASSUMPTIONS'))
                ListTile(dense:true,leading:Icon(issue.severity==ElectricalIssueSeverity.error?Icons.error_outline:Icons.info_outline),
                  title:Text(issue.message)),
            ]),
        ] else if (draft == null) ...[ 
          const Card(child: ListTile(
            title: Text('Инженерный расчёт не настроен'),
            subtitle: Text('Проверь группы перед применением. Параметры сети можно задать в разделе «Ввод».'),
          )),
          // Keep existing user-assigned circuit labels separate from proposals.
          const Text('Группы на плане', style: ZamerTypography.caption),
          Wrap(spacing: 6, runSpacing: 4, children: [
            for (final circuit in ElectricalBoardDraftService.create(widget.floor).circuits)
              Chip(label: Text(circuit.load.name), visualDensity: VisualDensity.compact),
          ]),
          const SizedBox(height: 8),
          if (preview != null) ...[
            Text('Предложение групп · ${preview.lines.length}', style: ZamerTypography.h3),
            const Text('По помещениям и типам точек. Фазы и защита не подтверждены.',
              style: ZamerTypography.caption),
            for (final (index,line) in preview.lines.indexed)
              Card(child: ListTile(leading:CircleAvatar(radius:17,child:Text('C${index+1}',style:const TextStyle(fontSize:12))),
                title: Text(names.line(line, preview)), onTap: _autoGroupLoads,
                subtitle: Text('${line.pointIds.length} точек · '
                  '${line.installedWatts == null ? "мощность не задана полностью" : "${line.installedWatts!.round()} Вт"}'))),
          ],
        ],
        if (lab==null && result != null) ...[
          Card(child: ListTile(
            title: Text('Установленная: ${result.installedWatts == null ? 'неполная' :
                '${(result.installedWatts! / 1000).toStringAsFixed(2)} кВт'}'),
            subtitle: Text('Расчётная: ${result.demandWatts == null ? 'неполная' :
                '${(result.demandWatts! / 1000).toStringAsFixed(2)} кВт'} · '
                '${draft!.settings.phasesCount}Ф. '
                'Данные для проектирования, не допуск к монтажу.'),
          )),
          if (draft.settings.phasesCount == 3)
            Card(child: ListTile(
              title: Text('Фазы • перекос ${result.imbalancePercent == null ?
                  'неизвестен' : '${result.imbalancePercent!.toStringAsFixed(1)}%'}'),
              subtitle: Text(
                'L1 ${result.phaseWatts[ElectricalPhase.l1]!.toStringAsFixed(0)} Вт • '
                'L2 ${result.phaseWatts[ElectricalPhase.l2]!.toStringAsFixed(0)} Вт • '
                'L3 ${result.phaseWatts[ElectricalPhase.l3]!.toStringAsFixed(0)} Вт'),
            )),
          for (final (index,line) in result.lines.indexed)
            Card(child: ListTile(
              leading:CircleAvatar(radius:18,backgroundColor:line.demandWatts==null?const Color(0xff543f33):const Color(0xff24443c),
                child:Text('C${index+1}',style:const TextStyle(fontSize:12,color:Colors.white))),
              title: Text(names.line(line, result), maxLines: 1,
                  overflow: TextOverflow.ellipsis),
              subtitle: Text(
                '${line.pointIds.length} точек • '
                '${line.demandWatts == null ? 'мощность не задана' :
                    '${line.demandWatts!.toStringAsFixed(0)} Вт'} • '
                '${line.phase.name.toUpperCase()}'
                '${draft.lineOverrides[line.id]?.locked('phase') == true ?
                    ' • закреплена' : ''}'),
              trailing: const Icon(Icons.lock_outline),
              onTap: () => _selectManualPhase(line),
            )),
          if (result.issues.isNotEmpty) ...[
            const SizedBox(height: 10),
            if (result.issues.any((i) => i.code == 'MISSING_LOAD_ASSUMPTIONS'))
              TextButton(onPressed: _autoGroupLoads, child: const Text('Заполнить мощности')),
            Text('Проверки и недостающие исходные данные',
                style: Theme.of(context).textTheme.titleMedium),
            for (final issue in result.issues.where((i) => i.code != 'MISSING_LOAD_ASSUMPTIONS').take(12))
              ListTile(
                dense: true,
                leading: Icon(
                  issue.severity == ElectricalIssueSeverity.error
                      ? Icons.error_outline : Icons.info_outline,
                  color: issue.severity == ElectricalIssueSeverity.error
                      ? Theme.of(context).colorScheme.error
                      : Theme.of(context).colorScheme.tertiary),
                title: Text(issue.message),
                subtitle: Text(issue.code),
              ),
          ],
        ],
      ],
    );
  }

  Future<void> _editDin({int? catalog, bool rcd=false}) async {
    final floor = widget.floor;
    final ElectricalDinLayout layout;
    try {
      layout = ElectricalDinLayout(floor);
    } on FormatException catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      return;
    }
    final next = await Navigator.of(context).push<ElectricalDesignDraft>(
        MaterialPageRoute(builder: (_) => catalog==null ? ElectricalDinView(layout: layout) :
          PanelCatalogView(layout,initial:catalog,rcd:rcd)));
    if (!mounted || next == null) return;
    if (widget.floor != floor || jsonEncode(floor.toJson()) != layout.before) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('План изменился. Открой компоновку заново.')));
      return;
    }
    final previous = floor.electricalDesignDraft;
    if (jsonEncode(previous?.toJson()) == jsonEncode(next.toJson())) return;
    floor.electricalDesignDraft = next;
    try {
      await widget.onChanged();
    } catch (_) {
      floor.electricalDesignDraft = previous;
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Не удалось сохранить компоновку. Изменения отменены.')));
      return;
    }
    if (!mounted) return;
    setState(() {
      _undo.add(layout.before);
      if (_undo.length > 50) _undo.removeAt(0);
      _redo.clear();
    });
    final applied = jsonEncode(floor.toJson());
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(persist:false,duration:const Duration(seconds:3),showCloseIcon:true,
        content: const Text('Компоновка сохранена'),
        action: SnackBarAction(label: 'Отменить', onPressed: () {
          if (mounted && _undo.isNotEmpty && _undo.last == layout.before &&
              jsonEncode(widget.floor.toJson()) == applied) _undoAction();
        })));
  }

  Widget _cashmereBoardLayout({
    required List<({String title, String power, String detail,
      String phase, VoidCallback? edit})> groups,
    ElectricalDinLayout? din,
    PanelPlan? panel,
    required VoidCallback openLoads,
  }) {
    const accents = <Color>[
      Color(0xFFA8C5C6), Color(0xFFB6BE8A), Color(0xFFE0BE8B),
      Color(0xFFD59C80), Color(0xFFBBA695), Color(0xFFDEC879),
    ];
    Color tone(int i) => accents[i % accents.length];

    void openGroup(int i) {
      final group = groups[i];
      showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        useSafeArea: true,
        builder: (sheet) => SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            child: Column(mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('C${i + 1} · ${group.title}', style: ZamerTypography.h3),
              const SizedBox(height: 8),
              Text(group.power, style: ZamerTypography.h2),
              Text(group.detail, style: ZamerTypography.bodySmall),
              const SizedBox(height: 8),
              if (panel != null) ...[
                OutlinedButton.icon(key:const ValueKey('din-locate'),icon:const Icon(Icons.map_outlined,size:18),
                  onPressed:(){Navigator.pop(sheet);_locateLine(panel,i,panel.lines[i].pointIds.first);},
                  label:const Text('Показать группу на плане')),
                Text('Защита · ${panel.label(i)}',style:ZamerTypography.body),
                FilledButton.icon(key:const ValueKey('open-rating'),
                  onPressed:(){Navigator.pop(sheet);_editDevice(panel,i);},
                  icon:const Icon(Icons.electrical_services),label:const Text('Автомат и УЗО')),
                TextButton.icon(onPressed:(){Navigator.pop(sheet);_editDin(catalog:i);},
                  icon:const Icon(Icons.view_list_outlined),label:const Text('Подобрать по каталогу')),
              ],
              if (din != null) ...[
                Text('${din.width(i)} мод. · ${din.stale(i) ? "Проверь группу" : din.getItem(i)?.model.isNotEmpty == true ? din.getItem(i)!.model : "Модель не задана"}'),
                const Text('Номинал и защита требуют проверки.', style: ZamerTypography.caption),
              ],
              const SizedBox(height: 14),
              if (group.edit != null)
                FilledButton.icon(
                  onPressed: () { Navigator.pop(sheet); group.edit!(); },
                  icon: const Icon(Icons.tune_rounded),
                  label: const Text('Назначение фазы'),
                ),
              OutlinedButton(
                onPressed: () { Navigator.pop(sheet); openLoads(); },
                child: const Text('Перейти к нагрузкам'),
              ),
            ]),
          ),
        ),
      );
    }

    return Column(
      key: const ValueKey('cashmere-board-rack'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Expanded(child: Text('Щит', style: ZamerTypography.h1)),
          TextButton.icon(
            onPressed: openLoads,
            icon: const Icon(Icons.tune_rounded, size: 17),
            label: const Text('Нагрузки'),
          ),
        ]),
        const SizedBox(height: 6),
        if (widget.labCompactUi) ...[
          if(panel!=null)BoardGuide(panel,supply:_editSupplySettings,loads:openLoads,
            checks:()=>setState(()=>_boardView=ElectricalBoardView.checks),
            path:(i)=>setState((){_startLine=panel.lines[i].id;_boardView=ElectricalBoardView.wiring;})),
          if(panel!=null)MasterGuide(panel,edit:_masterSetup),
          if(din!=null && din.lines.isNotEmpty)
            OutlinedButton.icon(key:const ValueKey('test-rack'),onPressed:_openRack,icon:const Icon(Icons.toggle_on_outlined),
              label:const Text('Тест щита на плане')),
          if(din!=null) AutoPanel(key:ValueKey(din.before),floor:widget.floor,
            save:(next)=>_commitPlan(next)),
          Row(children:[
            Expanded(child:TextButton.icon(key:const ValueKey('panel-catalog'),icon:const Icon(Icons.electrical_services,size:17),
              onPressed:()=>_editDin(catalog:-1),label:const FittedBox(child:Text('Каталог')))),
            Expanded(child:TextButton.icon(key:const ValueKey('electrical-din-layout'),onPressed:_editDin,
              icon:const Icon(Icons.view_week_outlined,size:17),label:const FittedBox(child:Text('Рейки')))),
            Expanded(child:TextButton.icon(key:const ValueKey('panel-protection'),
              onPressed:()=>setState((){_startLine=null;_boardView=ElectricalBoardView.wiring;}),
              icon:const Icon(Icons.account_tree_outlined,size:17),label:const FittedBox(child:Text('Схема')))),
          ]),
          if(din!=null)EnergyHeader(din.result,din:din),
          const SizedBox(height: 8),
        ],
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: ZamerColors.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: ZamerColors.outlineLight),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('${groups.length} групп',
                style: ZamerTypography.h2.copyWith(color: ZamerColors.accent))),
              Flexible(child: Text(din == null ? 'DIN не рассчитан' :
                'Свободно ${din.free} из ${din.capacity} мод.',
                textAlign: TextAlign.end, style: ZamerTypography.caption)),
            ]),
            const SizedBox(height: 12),
            if (groups.isEmpty)
              const Text('Нет групп. Добавь точки и исходные данные.',
                style: ZamerTypography.bodySmall)
            else if (din != null) ...[
              ElectricalDinRails(layout: din, open: openGroup, summary: true,
                openHead:(i)=>_editDin(catalog:i,rcd:i>=0)),
              if(din.design.settings.inputBreakerAmps==null)
                const Text('Ввод не задан · выбери аппарат по документам.',style:ZamerTypography.caption),
              if (!din.complete) const Text('Проверь размещение групп в редакторе DIN.'),
              const SizedBox(height: 10),
            ] else
              LayoutBuilder(builder: (context, constraints) {
                final columns = (constraints.maxWidth / 56).floor().clamp(2, 8).toInt();
                final width = (constraints.maxWidth - 2 - 4 * (columns - 1)) / columns;
                return Column(children: [
                  for (var start = 0; start < groups.length; start += columns)
                    Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      decoration: BoxDecoration(
                        color: ZamerColors.surfaceLow,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: ZamerColors.outline),
                      ),
                      child: Row(children: [
                        for (var col = 0; col < columns; col++) ...[
                          if (col > 0) const SizedBox(width: 4),
                          SizedBox(
                            width: width,
                            height: 62,
                            child: start + col >= groups.length
                              ? const SizedBox.shrink()
                              : Semantics(
                                button: true,
                                label: 'Группа C${start + col + 1}: ${groups[start + col].title}',
                                child: Material(
                                  color: const Color(0xFFE5D9C9),
                                  borderRadius: BorderRadius.circular(7),
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    key: ValueKey('cashmere-board-group-${start + col}'),
                                    onTap: () => openGroup(start + col),
                                    child: Column(children: [
                                      const Spacer(),
                                      Text('C${start + col + 1}',
                                        style: const TextStyle(fontWeight: FontWeight.w800,
                                          fontSize: 13, color: ZamerColors.accentInk)),
                                      const SizedBox(height: 3),
                                      FittedBox(child:Text(panel?.device(start+col)?.breakerAmps!=null
                                        ? panel!.label(start+col) : groups[start+col].phase,
                                        style: const TextStyle(fontSize: 10,
                                          color: Color(0xFF665A4F)))),
                                      const Spacer(),
                                      Container(height: 5, color: tone(start + col)),
                                    ]),
                                  ),
                                ),
                              ),
                          ),
                        ],
                      ]),
                    ),
                ]);
              }),
            const SizedBox(height: 2),
            const Text('Логическая компоновка, не схема монтажа',
              style: ZamerTypography.caption),
          ]),
        ),
        const SizedBox(height: 18),
        if(panel!=null && din!=null) _directory(panel,din:din) else ...[
        Text('Группы · ${groups.length}', style: ZamerTypography.h3),
        const SizedBox(height: 6),
        for (final (i, group) in groups.indexed) ...[
          const Divider(height: 1, color: ZamerColors.divider),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 0, vertical: 2),
            leading: Container(
              width: 38, height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: tone(i).withValues(alpha: .13),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text('C${i + 1}', style: TextStyle(color: tone(i),
                fontWeight: FontWeight.w700)),
            ),
            title: Text(group.title, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: ZamerTypography.body),
            subtitle: Text(panel==null ? group.detail :
              '${panel.label(i)} · ${panel.shared(i) ?? (panel.device(i)?.protection==ElectricalProtection.rcbo?"Дифавтомат":"Автомат")}\n${group.detail}',maxLines: 3,
              overflow: TextOverflow.ellipsis, style: ZamerTypography.caption),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              SizedBox(width: 65, child: Text(group.power, textAlign: TextAlign.end,
                maxLines: 2, overflow: TextOverflow.ellipsis,
                style: ZamerTypography.bodySmall)),
              const Icon(Icons.chevron_right_rounded, size: 18),
            ]),
            onTap: () => openGroup(i),
          ),
        ],
        ],
        const SizedBox(height: 8),
        const Text('Эскиз · по нему нельзя собирать щит. Проверь исходные данные, ширину и параметры защиты.',
          textAlign: TextAlign.center, style: ZamerTypography.caption),
      ],
    );
  }

  Widget _boardWorkspace() {
    final draft = ElectricalBoardDraftService.create(widget.floor);
    final design = widget.floor.electricalDesignDraft;
    final panel=widget.labCompactUi?PanelPlan(widget.floor):null;
    final checks = panel?.result ?? (design == null ? null : ElectricalDesignEngine.calculate(widget.floor, design));
    final names = ElectricalGroupNames(widget.floor);
    final din = widget.labCompactUi ? ElectricalDinLayout(widget.floor) : null;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 2),
          child: Row(
            key: const ValueKey('electrical-board-three-tabs'),
            children: [
              for (final (view, label) in const [
                (ElectricalBoardView.layout, 'Компоновка'),
                (ElectricalBoardView.wiring, 'Схема'),
                (ElectricalBoardView.checks, 'Проверки'),
              ])
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: MotionPress(child:TextButton(
                      key: ValueKey('electrical-board-tab-${view.name}'),
                      onPressed: () => setState((){_boardView=view;_startLine=null;}),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 4, vertical: 8),
                        backgroundColor: _boardView == view
                            ? ZamerColors.accent : ZamerColors.surface,
                        foregroundColor: _boardView == view
                            ? ZamerColors.accentInk : ZamerColors.textPrimary,
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(label,
                            style: const TextStyle(fontSize: 12))),
                    )),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: PageArrival(key:ValueKey(_boardView),reverse:_boardView==ElectricalBoardView.layout,child:ListView(
            key: const ValueKey('electrical-board-workspace'),
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 18),
            children: [
              if (_boardView == ElectricalBoardView.layout)
                _cashmereBoardLayout(
                  din:din,panel:panel,
                  groups: checks != null
                    ? [
                        for (final line in checks.lines)
                          (title: names.line(line, checks),
                           power: line.demandWatts == null ? 'Не задана'
                             : electricalWatts(line.demandWatts),
                           detail: '${line.pointIds.length} точек · ${line.phase.name.toUpperCase()}'
                             '${line.pointIds.any((id) => checks.consumers[id]?.estimated == true) ? " · Оценка" : ""}',
                           phase: line.phase.name.toUpperCase(),
                            edit: design==null ? null : () => _selectManualPhase(line)),
                      ]
                    : [
                        for (final circuit in draft.circuits)
                          (title: circuit.load.name,
                           power: '${circuit.load.connectedWatts.toStringAsFixed(0)} Вт',
                           detail: circuit.load.unratedCount > 0
                             ? 'Есть нагрузки без мощности' : 'Известные нагрузки',
                           phase: '—', edit: null),
                      ],
                  openLoads: () {
                    setState(() => _workspaceView = ElectricalWorkspaceView.loads);
                    widget.onWorkspaceViewChanged?.call(ElectricalWorkspaceView.loads);
                  },
                ),
              if (_boardView==ElectricalBoardView.wiring && panel!=null)
                BoardDiagram(data:panel,din:din,startLine:_startLine,locate:(i,id)=>_locateLine(panel,i,id),openBox:_openJunction,edit:(i)=>_editDevice(panel,i),supply:_editSupplySettings),
              if(_boardView==ElectricalBoardView.wiring && panel!=null)MasterGuide(panel,edit:_masterSetup),
              if (_boardView==ElectricalBoardView.wiring && din!=null)
                ExpansionTile(title:const Text('Соединения и шины'),children:[PanelLinks(din)]),
              if (_boardView == ElectricalBoardView.wiring && panel==null) ...[
                Text('Клеммная ведомость • не сформирована',
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 10),
                const Card(
                  child: ListTile(
                    leading: Icon(Icons.lock_outline),
                    title: Text('Монтажные подключения заблокированы'),
                    subtitle: Text('Пока не выбрана конкретная модель '
                        'защиты, не проверены шины, топология L/N/PE '
                        'и схема изготовителя, нельзя выдавать '
                        'инструкции к клеммам автоматов или УЗО.'),
                  ),
                ),
                if (checks != null)
                  Text('Открытых замечаний: ${checks.issues.length}'),
              ],
              if (_boardView == ElectricalBoardView.checks) ...[
                Text('Инженерные проверки',
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                if(din!=null)
                  for(final note in panelNotes(din)) Card(child:ListTile(
                    leading:const Icon(Icons.info_outline),title:Text(note),onTap:()=>_editDin(catalog:-1))),
                if(panel!=null)
                  for(final warning in ElectricalGeneration.stale(widget.floor,panel.result))
                    Card(child:ListTile(leading:const Icon(Icons.warning_amber),title:Text(warning))),
                if(panel!=null)
                  for(final (i,_) in panel.lines.indexed)
                    if(panel.problems(i).isNotEmpty) Card(child:ListTile(
                      title:Text('C${i+1} · ${panel.title(i)}'),
                      subtitle:Text(panel.problems(i).join('\n')),
                      onTap:()=>_editDevice(panel,i),trailing:const Icon(Icons.tune))),
                if (din != null)
                  for (final entry in din.issues.entries)
                    Card(child: ListTile(leading: const Icon(Icons.view_week_outlined),
                      title: Text('C${entry.key+1} · ${din.title(entry.key)}'),
                      subtitle: Text(entry.value), onTap: _editDin)),
                if (checks == null)
                  const Card(
                    child: ListTile(
                      title: Text('Нет исходных данных для проверок'),
                      subtitle: Text('Заполни параметры ввода и '
                          'потребителей во вкладке «Нагрузки».'),
                    ),
                  )
                else
                  for (final issue in checks.issues)
                    Card(
                      child: ListTile(
                        leading: Icon(
                          issue.severity == ElectricalIssueSeverity.error
                              ? Icons.error_outline
                              : Icons.info_outline,
                          color: issue.severity == ElectricalIssueSeverity.error
                              ? Theme.of(context).colorScheme.error : null,
                        ),
                        title: Text(issue.message),
                        subtitle: Text(issue.code),
                      ),
                    ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text('Даже отсутствие найденных конфликтов '
                      'не означает, что проект согласован для монтажа.'),
                ),
              ],
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                onPressed: _showCableJournal,
                icon: const Icon(Icons.inventory_2_outlined),
                label: const Text('Кабельный журнал'),
              ),
              const SizedBox(height: 10),
              Text(panel==null?draft.protectionStatus:'Эскиз. Проверь выбранные аппараты, согласование защит и условия монтажа.',
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.error)),
            ],
          )),
        ),
      ],
    );
  }

  void _toggleLabMulti() {
    setState(() {
      _labMulti = !_labMulti;
      _labSelection.clear();
      if (_labMulti) {
        final selected = widget.floor.electricalPoints
            .where((p) => p.id == _selectedId).firstOrNull;
        if (selected != null && ElectricalBatchEdit.supports(selected)) {
          _labSelection.add(selected.id);
        }
      }
      _selectedId = null;
      _wireStartId = null;
      _addArcOpen = false;
      _mode = ElectricalMode.select;
    });
  }

  Future<void> _labBatchHeight() async {
    final ids = Set<String>.of(_labSelection);
    if (ids.isEmpty) return;
    final before = jsonEncode(widget.floor.toJson());
    final points = widget.floor.electricalPoints.where((p) => ids.contains(p.id)).toList();
    final initial = points.first.heightMm;
    final controller = TextEditingController(text: points.every((p) => p.heightMm == initial)
      ? _mm(initial) : '');
    FloorPlan? next;
    String? error;
    final route = DialogRoute<FloorPlan>(context: context,
      builder: (dialog) => StatefulBuilder(builder: (context,update) => AlertDialog(
        title: Text('Высота · ${ids.length} точек'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min,children:[
          const Text('Центры механизмов от чистого пола. Все изменения сохраняются вместе.'),
          TextField(key: const ValueKey('electrical-lab-batch-height-input'),
            controller: controller, autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText:'Высота',suffixText:'мм',errorText:error)),
        ])),
        actions: [
          TextButton(onPressed:()=>Navigator.pop(dialog),child:const Text('Отмена')),
          FilledButton(key:const ValueKey('electrical-lab-batch-apply'),
            onPressed:(){
              try {
                final height=double.tryParse(controller.text.replaceAll(',','.'));
                if (height==null) throw const FormatException('Введите высоту.');
                Navigator.pop(dialog,ElectricalBatchEdit.height(widget.floor,ids,height));
              } on FormatException catch(e) { update(()=>error=e.message); }
            },child:const Text('Применить')),
        ],
      )));
    try { next=await Navigator.of(context).push(route); await route.completed; }
    finally { controller.dispose(); }
    if (!mounted || next==null) return;
    if (before!=jsonEncode(widget.floor.toJson())) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('План изменился. Повтори действие.')));
      return;
    }
    if (before==jsonEncode(next.toJson())) return;
    _pushUndo();
    widget.floor.restoreFrom(next);
    await _saveMoved();
    if (mounted) setState(() {});
  }

  Future<void> _labBatchAlongWall(bool duplicate) async {
    final ids=Set<String>.of(_labSelection);
    if(ids.isEmpty || (!duplicate && ids.length<2)) return;
    final before=jsonEncode(widget.floor.toJson());
    final oldIds=widget.floor.electricalPoints.map((p)=>p.id).toSet();
    final controller=TextEditingController(text:duplicate?'500':'300');
    String? error;
    FloorPlan? next;
    final route=DialogRoute<FloorPlan>(context:context,
      builder:(dialog)=>StatefulBuilder(builder:(context,update)=>AlertDialog(
        title:Text(duplicate?'Копирование · ${ids.length}':'Равномерная расстановка'),
        content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
          Text(duplicate
            ? 'Смещение вдоль оси стены. Знак «−» — к началу, «+» — к концу. Связи, группы и нагрузки не копируются.'
            : 'На одной стороне стены. Первая точка остаётся на месте, остальные получают одинаковый шаг до центра. Высоты сохраняются.'),
          const SizedBox(height:8),
          TextField(key:const ValueKey('electrical-lab-along-input'),
            controller:controller,autofocus:true,
            keyboardType:TextInputType.numberWithOptions(decimal:true,signed:duplicate),
            decoration:InputDecoration(labelText:duplicate?'Смещение':'Шаг',suffixText:'мм',errorText:error)),
        ])),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(dialog),child:const Text('Отмена')),
          FilledButton(key:const ValueKey('electrical-lab-along-apply'),
            onPressed:(){
              try{
                final mm=double.tryParse(controller.text.replaceAll(',','.'));
                if(mm==null) throw const FormatException('Введите размер.');
                final prefix=_id('ep');
                final proposal=duplicate
                  ? ElectricalBatchEdit.duplicate(widget.floor,ids,mm,(i)=>'$prefix-$i')
                  : ElectricalBatchEdit.distribute(widget.floor,ids,mm);
                Navigator.pop(dialog,proposal);
              }on FormatException catch(e){update(()=>error=e.message);}
            },child:const Text('Применить')),
        ],
      )));
    try{next=await Navigator.of(context).push(route);await route.completed;}
    finally{controller.dispose();}
    if(!mounted||next==null)return;
    if(before!=jsonEncode(widget.floor.toJson())){
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('План изменился. Повтори действие.')));
      return;
    }
    if(before==jsonEncode(next.toJson()))return;
    _pushUndo();
    widget.floor.restoreFrom(next);
    if(duplicate){
      _labSelection.clear();
      _labSelection.addAll(widget.floor.electricalPoints.where((p)=>!oldIds.contains(p.id)).map((p)=>p.id));
    }
    await _saveMoved();
    if(mounted)setState((){});
  }

  Widget _labBatchBar() => Padding(
    padding: const EdgeInsets.all(8),
    child: ZamerGlassSurface(radius:16,padding:const EdgeInsets.symmetric(horizontal:8,vertical:2),
      child:Row(children:[
        Expanded(child:Text('Выбрано: ${_labSelection.length}',key:const ValueKey('electrical-lab-batch-count'))),
        TextButton.icon(key:const ValueKey('electrical-lab-batch-height'),
          onPressed:_labSelection.isEmpty?null:_labBatchHeight,
          icon:const Icon(Icons.height),label:const Text('Высота')),
        PopupMenuButton<String>(
          key:const ValueKey('electrical-lab-batch-more'),
          tooltip:'Групповые операции',
          onSelected:(v){
            if(v=='clear')setState(()=>_labSelection.clear());
            if(v=='spacing')_labBatchAlongWall(false);
            if(v=='copy')_labBatchAlongWall(true);
          },
          itemBuilder:(_)=>[
            PopupMenuItem(value:'spacing',enabled:_labSelection.length>=2,child:const Text('Равномерный шаг')),
            PopupMenuItem(value:'copy',enabled:_labSelection.isNotEmpty,child:const Text('Копировать со смещением')),
            const PopupMenuItem(value:'clear',child:Text('Очистить выбор')),
          ],
        ),
        IconButton(tooltip:'Завершить выбор',onPressed:_toggleLabMulti,icon:const Icon(Icons.close)),
      ])));

  Widget _labSelectedSummary(ElectricalPoint point,CableTrace? trace,ElectricalLineProposal? visit,int visitIndex) {
    final group = point.circuit.trim();
    final name = point.label.trim();
    final keys = ElectricalLightControlService.options(point);
    final linked = widget.floor.lightGroups.where((g) => g.usesPoint(point.id)).toList();
    final count = linked.expand((g) => g.lightIds).toSet().length;
    final quickType = point.type == ElectricalPointType.switchPoint &&
        point.modules.length == 1 && point.modules.single == ElectricalModuleType.switch1 &&
        keys.length == 1 && const {ElectricalLightControlKind.direct, ElectricalLightControlKind.twoWay,
          ElectricalLightControlKind.intermediate}.contains(keys.first.kind);
    final typeLabel = !quickType ? '' : switch (keys.first.kind) {
      ElectricalLightControlKind.twoWay => 'Проходной',
      ElectricalLightControlKind.intermediate => 'Перекрёстный',
      _ => 'Обычный',
    };
    final lamp = ElectricalLightControlService.isLight(point);
    final owner = lamp ? _ownerOf(point.id) : null;
    final load=widget.floor.electricalDesignDraft?.consumers[point.id];
    final watt=load?.installedWatts??(point.powerW>0?point.powerW:null);
    final hasLoad=lamp || point.type==ElectricalPointType.appliance || point.type==ElectricalPointType.socket ||
      point.modules.contains(ElectricalModuleType.socket220);
    return Padding(
      key: const ValueKey('electrical-lab-selection-summary'),
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
      child: ZamerGlassSurface(
        radius: 21,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if(visit!=null) _lineStepper(visit,visitIndex,point),
          Row(children: [
          ZamerElectricIcon(kind: electricIconKind(point.type),
              state: ZamerElectricIconState.fan, size: 34),
          const SizedBox(width: 8),
          Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(name.isEmpty ? (variants.ElectricalDeviceCatalog.title(point) ?? point.type.label) : name,
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: ZamerTypography.bodySmall.copyWith(fontWeight:FontWeight.w700)),
              Text(lamp ? (owner == null ? 'Без выключателя' : _controllerLabel(owner))
                  : keys.isEmpty ? (group.isEmpty ? 'Без группы' : group)
                  : _master(point.id)?'Мастер-выключатель': count == 0 ? 'Свет не подключён' : 'Светильников · $count',
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall),
            ],
          )),
          IconButton(
            key: const ValueKey('electrical-lab-selection-properties'),
            tooltip: 'Свойства электроточки',
            onPressed: () => _editPropertiesDirect(point),
            icon: const Icon(Icons.tune_rounded),
          ),
          IconButton(
            key: const ValueKey('electrical-lab-selection-more'),
            tooltip: 'Действия с электроточкой',
            onPressed: () => _showPointActions(point),
            icon: const Icon(Icons.more_horiz),
          ),
          ]),
          if(_measurePoint!=point.id && (hasLoad || point.isWallDevice || point.type==ElectricalPointType.junctionBox))
            SizedBox(height:39,child:ListView(scrollDirection:Axis.horizontal,children:[
              if(_master(point.id)||quickType&&linked.isEmpty&&keys.first.kind==ElectricalLightControlKind.direct)
                TextButton.icon(key:const ValueKey('master-setup'),onPressed:()=>_masterSetup(point),
                  icon:const Icon(Icons.power_settings_new,size:17),label:const Text('Мастер')),
              if(point.isWallDevice || point.type==ElectricalPointType.junctionBox)
                TextButton.icon(key:const ValueKey('point-height-quick'),icon:const Icon(Icons.height,size:16),
                  onPressed:()=>_quickPointHeight(point),label:Text('${_mm(point.heightMm)} мм')),
              if(hasLoad) TextButton.icon(key:const ValueKey('point-load-quick'),
                icon:const Icon(Icons.bolt_outlined,size:16),
                onPressed:()=>_editConsumerDraftDirect(point),
                label:Text(watt==null?'Мощность':'${load?.estimated==true?"≈ ":""}${electricalWatts(watt)}')),
              if(point.wallId!=null) TextButton.icon(key:const ValueKey('point-offset-quick'),
                icon:const Icon(Icons.straighten,size:16),onPressed:()=>_editMountingDirect(point),label:const Text('Привязка')),
            ])),
          if(trace!=null && trace.cables.isNotEmpty) _cableBar(trace,point),
          if (point.type==ElectricalPointType.junctionBox)
            Row(children:[Expanded(child:FilledButton.icon(
              key:const ValueKey('box-diagram'),onPressed:()=>_openJunction(point),
              icon:const Icon(Icons.account_tree_outlined),label:const FittedBox(child:Text('Схема соединений')))),
              IconButton(tooltip:'Фото коробки',onPressed:()=>_photos('b:${point.id}'),icon:const Icon(Icons.photo_camera_outlined))]),
          if (lamp) Row(children: [
            Expanded(child: FilledButton.icon(
              key: const ValueKey('lamp-select-switch'),
              onPressed: () => _startLampEdit(point),
              icon: const Icon(Icons.link, size: 18),
              label: Text(owner == null ? 'Выбрать выключатель' : 'Изменить связь'),
            )),
            if (owner != null) ...[
              const SizedBox(width: 4),
              TextButton.icon(key: const ValueKey('lamp-test'),
                onPressed: () => _startLightPreview(point),
                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                label: const Text('Проверить')),
            ],
          ]),
          if (quickType && linked.isNotEmpty)
            Align(alignment:Alignment.centerLeft,child:TextButton(key: const ValueKey('light-switch-type'),
              onPressed: () => _switchType(point), child: Text('Тип · $typeLabel ▾'))),
          if(_master(point.id)) FilledButton.icon(key:const ValueKey('master-test'),onPressed:()=>_startLightPreview(point),
            icon:const Icon(Icons.play_arrow_rounded),label:const Text('Проверить мастер'))
          else if (keys.isNotEmpty) Row(children: [
            if (quickType && linked.isEmpty)
              TextButton(key: const ValueKey('light-switch-type'), onPressed: () => _switchType(point),
                child: Text('$typeLabel ▾', style: const TextStyle(fontSize: 12))),
            if (quickType && linked.isEmpty && keys.first.kind == ElectricalLightControlKind.intermediate)
              const Expanded(child: Text('Начни с проходного', style: TextStyle(fontSize: 12)))
            else
            Expanded(child: FilledButton.icon(
              key: const ValueKey('light-connect-selected'),
              onPressed: () => _connectSwitch(point),
              icon: const Icon(Icons.link, size: 18),
              label: Text(linked.isEmpty ? 'Подключить свет' : 'Изменить связь',
                  maxLines: 1, overflow: TextOverflow.ellipsis),
            )),
            if (linked.isNotEmpty) ...[
              const SizedBox(width: 4),
              TextButton.icon(key: const ValueKey('light-test-selected'),
                onPressed: () => _startLightPreview(point),
                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                label: const Text('Проверить')),
            ],
          ]),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.floor.electricalPoints
        .where((p) => p.id == _selectedId).firstOrNull;
    final focusedLamp = _editingLamp ?? (widget.labCompactUi && !_labMulti &&
        selected != null && ElectricalLightControlService.isLight(selected) ? selected : null);
    final lampLink = focusedLamp == null ? null :
        (_editingLamp != null ? _lampTarget : _ownerOf(focusedLamp.id));
    final review = _lightPreview ? ElectricalLightReview.inspect(widget.floor) : null;
    final previewGroups = review?.groups ?? const <ElectricalLightGroup>[];
    final previewLevels = review == null ? const <String, double>{}
        : ElectricalLightControlService.levelsForPreview(widget.floor, previewGroups,
            _activeLightGroups, _previewDimmerLevels);
    final testingDraft = _lightDraft != null && _lightPick == _LightPick.test;
    final focus = _lightDraft ?? _lampTarget ?? previewGroups.where(_previewMatches).firstOrNull;
    final sequence = focus != null && focus.relayId == null && focus.additionalControllers.isNotEmpty
        ? focus.controllers : const <ElectricalLightControlRef>[];
    final litIds = testingDraft && _keys != null ? _keys!.glowing :
        testingDraft && _draftLit ? Set<String>.of(_lightTargets) : previewLevels.keys.toSet();
    final previewControllers = testingDraft
        ? _lightDraft!.controllers.map((c) => c.pointId).toSet()
        : previewGroups.expand((g) => g.controllers).map((r) => r.pointId).toSet();
    final cableTotals = <String, double>{};
    for (final r in widget.floor.electricalRuns) {
      cableTotals[r.cable] = (cableTotals[r.cable] ?? 0) + _runLength(r);
    }
    final planFloor = _signal?.preview ?? _bend?.preview ?? _generation?.preview ?? _routes?.preview ?? (_boxes == null ? widget.floor :
        (FloorPlan.fromJson(widget.floor.toJson())..electricalPoints.addAll(_boxes!)));
    final trace=widget.labCompactUi && selected!=null && _show3dRoutes && !_inline && !_inLightMode &&
        !_labMulti && _workspaceView==ElectricalWorkspaceView.pointsRoutes ?
        CableTrace(planFloor,selected.id,signalOnly:_layer,filter:_routeCircuitFilterId):null;
    final visitLines=_visitedLine!=null && selected!=null && !_inline && !_labMulti && !_inLightMode &&
        _workspaceView==ElectricalWorkspaceView.pointsRoutes ? PanelPlan(widget.floor).lines : const <ElectricalLineProposal>[];
    final visitIndex=visitLines.indexWhere((l)=>l.id==_visitedLine && l.pointIds.contains(_selectedId));
    final visit=visitIndex<0?null:visitLines[visitIndex];
    final measured=_job?.current?.cable??_bend?.cableId ?? (selected!=null && _measurePoint==selected.id ? trace?.current(_measureCable)?.id : null);
    final cut=_rack?.cut??const <String>{};
    final powered=_rack?.live??const <String>{};
    final partners = _pairNext == null ? <String>{} : {
      for (final p in widget.floor.electricalPoints) if (PlanTools.canPair(widget.floor,p)) p.id,
    };
    return PopScope(
      canPop: !_inline && (!widget.labCompactUi || (_workspaceView == ElectricalWorkspaceView.pointsRoutes && !_inLightMode)),
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _inline) { _cancelInline(); return; }
        if(!didPop&&_lightPreview){_closeLightPreview();return;}
        if (!didPop && (_lightDraft != null || _editingLamp != null)) {
          _cancelLightEdit();
          return;
        }
        if (!didPop && widget.labCompactUi && _workspaceView != ElectricalWorkspaceView.pointsRoutes) _backToLabPlan();
      },
      child: Material(
      color: ZamerColors.background,
      child: Column(
      children: [
        if (!_inline) _workspaceTabs() else Row(
          key: ValueKey(_routes != null ? 'auto-route-map' : 'plan-inline'),
          children:[
            BackButton(onPressed:_cancelInline),
            Expanded(child:Text(_rack!=null?'Тест щита':_job!=null?'Монтаж и смета':_signalMode?'Слаботочка':_bend!=null?'Правка трассы':_generation!=null?'Сформировать электрику':_boxes != null ? 'Коробки на потолке' :
              _pairNext != null ? 'Второй выключатель' :
              _routes!.saved ? 'Кабели на плане' : 'Автотрассы',
              maxLines:1,overflow:TextOverflow.ellipsis,style:Theme.of(context).textTheme.titleMedium)),
            IconButton(tooltip:'Вписать план',onPressed:()=>setState(()=>_camera=null),
              icon:const Icon(Icons.fit_screen_outlined)),
          ]),
        Expanded(child:PageArrival(key:ValueKey((_workspaceView,_inline)),reverse:_workspaceView==ElectricalWorkspaceView.pointsRoutes,
          child:Column(children:[
        if (_workspaceView != ElectricalWorkspaceView.pointsRoutes)
          Expanded(child: widget.labCompactUi ? _labAuxWorkspace() :
              _workspaceView == ElectricalWorkspaceView.loads ? _loadWorkspace() : _boardWorkspace()),
        if (_workspaceView == ElectricalWorkspaceView.pointsRoutes &&
            !widget.embedded && !_inLightMode && !_inline)
          Row(
            children: [
              IconButton(
                tooltip: 'Назад', onPressed: _undo.isEmpty ? null : _undoAction,
                icon: const Icon(Icons.undo_rounded)),
              IconButton(
                tooltip: 'Вперёд', onPressed: _redo.isEmpty ? null : _redoAction,
                icon: const Icon(Icons.redo_rounded)),
              if (!widget.labCompactUi) const Spacer()
              else Expanded(child: Align(alignment: Alignment.centerRight,
                child: TextButton.icon(key: const ValueKey('electrical-light-preview'),
                  style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4)),
                  icon: const Icon(Icons.play_circle_outline, size: 18),
                  label: const FittedBox(child: Text('Тест света', maxLines: 1)),
                  onPressed: () => _startLightPreview()))),
               if (widget.labCompactUi) IconButton(
                 key: const ValueKey('electrical-lab-multi'),
                 tooltip: 'Мультивыбор',
                 color: _labMulti ? ZamerColors.accent : null,
                 onPressed: _toggleLabMulti, icon: const Icon(Icons.select_all)),
               if (widget.labCompactUi) IconButton(
                 key: const ValueKey('electrical-lab-fit-plan'),
                 tooltip: 'Вписать план',
                 onPressed: () => setState(() => _camera = null),
                 icon: const Icon(Icons.fit_screen_outlined)),
               IconButton(
                 tooltip: 'Высоты по умолчанию',
                onPressed: _heightDefaults, icon: const Icon(Icons.height)),
            ],
          ),
        if (_workspaceView == ElectricalWorkspaceView.pointsRoutes && !_labMulti && !_inLightMode && !_inline)
          _routeControls(),
        if(widget.labCompactUi && !_inline && !_inLightMode && !_labMulti && _mode==ElectricalMode.select &&
            _workspaceView==ElectricalWorkspaceView.pointsRoutes && selected==null)
          SizedBox(height:40,child:Row(children:[
            for(final item in <(String,String,IconData,VoidCallback)>[
              ('auto-project','Автопроект',Icons.auto_awesome,()=>_generate(automatic:true)),
              ('job-install','Монтаж',Icons.construction,()=>_openJob(0)),
              ('job-estimate','Смета',Icons.receipt_long,()=>_openJob(1)),
            ])Expanded(child:MotionPress(child:TextButton(key:ValueKey(item.$1),onPressed:item.$4,child:FittedBox(child:Row(children:[
              Icon(item.$3,size:16),const SizedBox(width:5),Text(item.$2)]))))),
            MotionPress(child:IconButton(key:const ValueKey('site-album'),tooltip:'Фото прокладки',onPressed:()=>_photos(),icon:const Icon(Icons.photo_camera_outlined,size:19))),
          ])),
        if (widget.labCompactUi && !_inline && !_inLightMode && !_labMulti &&
            _workspaceView == ElectricalWorkspaceView.pointsRoutes && !_addArcOpen &&
            _mode == ElectricalMode.add && _type == ElectricalPointType.junctionBox)
          Row(mainAxisAlignment:MainAxisAlignment.spaceEvenly,children:[
            for (final top in [false,true])
              ChoiceChip(key:ValueKey(top ? 'box-ceiling':'box-wall'),selected:_ceilingBox==top,
                showCheckmark:false,label:Text(top?'Потолок':'Стена'),
                onSelected:(_)=>setState(()=>_ceilingBox=top)),
            TextButton(onPressed:_boxStart,child:const Text('Авто')),
          ]),
        if (widget.labCompactUi && _workspaceView == ElectricalWorkspaceView.pointsRoutes && _mode == ElectricalMode.wire)
          Padding(padding:const EdgeInsets.symmetric(horizontal:12), child:Row(children:[
            Expanded(child:DropdownButton<String>(key:const ValueKey('wire-catalog'),isExpanded:true,
              value:_wireSpec ?? 'Авто',style:Theme.of(context).textTheme.bodySmall,
              items:[for (final value in const ['Авто',...PlanCables.all])
                DropdownMenuItem(value:value,child:Text(value=='Авто'?'Кабель по типу точки':value,
                  maxLines:1,overflow:TextOverflow.ellipsis))],
              onChanged:(v)=>setState(()=>_wireSpec=v=='Авто'?null:v))),
            TextButton(key:const ValueKey('plan-boxes'),onPressed:_boxStart,child:const Text('Автокоробки')),
          ])),
        if(widget.labCompactUi && _workspaceView==ElectricalWorkspaceView.pointsRoutes && _mode==ElectricalMode.wire)
          Padding(padding:const EdgeInsets.symmetric(horizontal:10),child:Row(children:[
            Expanded(child:FilledButton(key:const ValueKey('plan-generate'),onPressed:_generate,
              child:const FittedBox(child:Text('Сформировать электрику')))),
            TextButton(key:const ValueKey('plan-signal'),onPressed:()=>_openInline(()=>_signalMode=true),
              child:const Text('Слаботочка')),
          ])),
        if (_workspaceView == ElectricalWorkspaceView.pointsRoutes && _mode == ElectricalMode.wire)
          Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: Row(children: [
              Expanded(child: Text(_wireStartId == null
                ? 'Черновая линия: выбери первую точку'
                : 'Выбери следующую точку · черновик',
                style: ZamerTypography.bodySmall)),
              if (widget.labCompactUi)
                TextButton(key: const ValueKey('plan-auto-routes'),
                  onPressed: _autoRoutes, child: const Text('Автотрассы')),
              TextButton(onPressed: () => setState(() {
                _wireStartId = null; _mode = ElectricalMode.select;
              }), child: const Text('Готово')),
            ])),
        if (_workspaceView == ElectricalWorkspaceView.pointsRoutes)
        Expanded(
          child: LayoutBuilder(
            builder: (context, c) {
              final size = Size(c.maxWidth, c.maxHeight);
              _viewportSize = size;
              final t = _tx(size);
              return ClipRect(child: Stack(key: _planCanvasKey, children: [
              if (widget.labCompactUi && !widget.embedded)
                Positioned.fill(child: IgnorePointer(child: CustomPaint(
                  key: const ValueKey('electrical-lab-cad-background'),
                  painter: CadPlanPainter(
                    floor: widget.floor, mmToPx: t.scale, origin: t.origin,
                    showGrid: true, showDimensions: false,
                    visibleCategories: <PlanDisplayLayer>{
                      PlanDisplayLayer.floorFinishes,
                      PlanDisplayLayer.walls,
                      PlanDisplayLayer.openings,
                      PlanDisplayLayer.structures,
                      if (_showLabFurniture) ...[
                        PlanDisplayLayer.furniture, PlanDisplayLayer.sanitary,
                      ],
                    },
                  ),
                ))),
              if(_rack!=null)for(final p in planFloor.electricalPoints)
                if(ElectricalLightControlService.isLight(p))_lampHalo(p,t,powered.contains(p.id)?1:0),
              if(widget.labCompactUi && !widget.embedded && (_lightPreview || testingDraft))
                for(final point in planFloor.electricalPoints)
                  if(ElectricalLightControlService.isLight(point) && _inLightPlan(point))
                    _lampHalo(point,t,litIds.contains(point.id)?previewLevels[point.id]??1.0:0.0),
              Listener(
                onPointerDown: _touchDown,
                onPointerMove: _touchMove,
                onPointerUp: _touchEnd,
                onPointerCancel: (event) {
                  if (widget.labCompactUi) _cancelLabGesture();
                  _touchEnd(event);
                },
                child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) => _tap(d, size),
                dragStartBehavior: widget.labCompactUi
                    ? DragStartBehavior.down : DragStartBehavior.start,
                 onPanStart: widget.labCompactUi ? (d) => _labPanStart(d, size)
                    : _mode == ElectricalMode.select ? (d) => _dragStart(d, size)
                    : _mode == ElectricalMode.add ? _placePanStart : null,
                 onPanUpdate: widget.labCompactUi ? (d) => _labPanUpdate(d, size)
                    : _mode == ElectricalMode.select ? (d) => _dragUpdate(d, size)
                    : _mode == ElectricalMode.add ? _placePanUpdate : null,
                 onPanEnd: widget.labCompactUi ? _labPanEnd
                    : _mode == ElectricalMode.select ? _dragEnd
                    : _mode == ElectricalMode.add ? (_) => _placePanEnd(size)
                    : null,
                 onPanCancel: widget.labCompactUi ? _cancelLabGesture : null,
                child: CustomPaint(
                  painter: widget.embedded ? CadPlanPainter(
                    floor: widget.floor,
                    mmToPx: t.scale,
                    origin: t.origin,
                    showDimensions: false,
                    showGrid: true,
                    visibleCategories: PlanDisplayLayer.values.toSet()
                      ..remove(PlanDisplayLayer.electrical),
                  ) : ElectricalPlanPainter(
                    darkMode: true,
                    overlayOnly: widget.labCompactUi,
                    avoidLabelCollisions: widget.labCompactUi,
                    controllerBadges: {
                      ...?_job?.boxes,
                      for(final id in widget.floor.electricalDesignDraft?.masters.keys??const <String>[])id:'М',
                      if (_pairNext != null) _pairNext!.id:'1',
                      for (final id in partners) id:'+',
                      for (var i = 0; i < sequence.length; i++) sequence[i].pointId: '${i + 1}',
                    },
                    checkedControllers: testingDraft ? Set.of(_testedPoints) : const <String>{},
                    lightRooms: _lightPick == _LightPick.rooms ? _lightRooms : null,
                    batchSelectedIds: testingDraft ? const <String>{} : _editingLamp != null
                        ? {_editingLamp!.id, ...?_lampTarget?.controllers.map((c) => c.pointId)}
                        : _job?.current!=null?_job!.current!.points
                        : _generation!=null ? _generation!.highlights
                        : _boxes != null ? _boxes!.map((p)=>p.id).toSet()
                        : _lightDraft == null ? visit?.pointIds.toSet()??Set<String>.of(_labSelection)
                        : {..._lightTargets, ..._lightDraft!.controllers.map((r) => r.pointId)},
                    draftChannels: _keys?.channels ?? const <String, int>{},
                    logicalLightGroup: _lightDraft?.withLights(_lightTargets),
                    previewFocus: [
                      if (testingDraft && _keys != null)
                        for (final i in _keys!.lit)
                          if (i != _keys!.index) _keys!.groups[i].withLights(_keys!.slots[i]),
                      ...previewGroups.where(_previewMatches),
                      if (focusedLamp != null && lampLink != null)
                        lampLink.withLights([focusedLamp.id]),
                    ],
                    lightModePointIds: _inLightMode
                        ? widget.floor.electricalPoints.where(_inLightPlan).map((p) => p.id).toSet() : null,
                    busyLightIds: _lightDraft == null ? const <String>{} : _busyLights,
                    previewUnlinkedIds: review == null ? const <String>{} : {
                      for (final p in review.lamps) p.id,
                      for (final o in review.freeKeys) o.pointId,
                    },
                    previewLightIds: litIds,
                    previewLightLevels: previewLevels,
                    previewControllerIds: previewControllers,
                    previewActiveControllerIds: testingDraft && litIds.isNotEmpty ? previewControllers :
                        previewGroups.where((g) => _activeLightGroups.contains(g.id))
                            .expand((g) => g.controllers).map((r) => r.pointId).toSet(),
                    lightPreview: _lightPreview || testingDraft,
                    separateGlow:widget.labCompactUi && !widget.embedded,
                    faceMarkers: widget.labCompactUi,
                    cornerDimensions: widget.labCompactUi,
                    detailedMountingDimensions: widget.labCompactUi,
                    floor: planFloor, reveal:_reveal, cableTags:_job!=null, focusCableId:_job?.current?.cable?? _routes?.cableId,
                    signalOnly:_layer,
                    litCircuits:_rack?.circuits??trace?.circuits??const <String>{},
                    measureCableId:measured,
                    scale: t.scale,
                    origin: t.origin,
                    selectedPointId: _selectedId,
                    wireStartPointId: _wireStartId,
                    showLegacyLines: _job==null && _rack==null && _layer!=true && !_inLightMode && (_showLegacyLines || _mode == ElectricalMode.wire),
                    show3dRoutes: !_inLightMode && (_rack!=null || _job!=null || _signalMode || _show3dRoutes || _routes!=null || _generation!=null || _bend!=null),
                    showCrossings: _layer==null && !_inLightMode && _showCrossings,
                    circuitFilterId: _generation?.focus?.circuit ?? _routeCircuitFilterId,
                    visiblePointTypes: _visiblePointTypes,
                    showPointLabels: measured==null && !_inLightMode && !_inline && _showPointLabels,
                    highlightNamedGroup: _highlightNamedGroup,
                    iconAssets: _iconAssets,
                    showMountingDimensions: _showMountingDimensions && !_inLightMode && !_inline,
                    reservedRect: _inLightMode || _inline ? null : _fanRect(size),
                  ),
                  foregroundPainter: widget.embedded
                      ? ElectricalPlanPainter(
                          floor: planFloor, reveal:_reveal, cableTags:_job!=null, focusCableId:_job?.current?.cable??_routes?.cableId,
                          signalOnly:_layer,
                          litCircuits:_rack?.circuits??trace?.circuits??const <String>{},
                          measureCableId:measured,
                          scale: t.scale,
                          origin: t.origin,
                          selectedPointId: _selectedId,
                          wireStartPointId: _wireStartId,
                          darkMode: true,
                          overlayOnly: true,
                          showLegacyLines: _job==null && _rack==null && _layer!=true && (_showLegacyLines || _mode == ElectricalMode.wire),
                          show3dRoutes: _rack!=null || _job!=null || _signalMode || _show3dRoutes || _routes!=null || _generation!=null || _bend!=null,
                    showCrossings: _layer==null && _showCrossings,
                          circuitFilterId: _generation?.focus?.circuit ?? _routeCircuitFilterId,
                    visiblePointTypes: _visiblePointTypes,
                    showPointLabels: _showPointLabels,
                    highlightNamedGroup: _highlightNamedGroup,
                    iconAssets: _iconAssets,
                    showMountingDimensions: _showMountingDimensions,
                    reservedRect: _fanRect(size),
                        ) : null,
                  child: const SizedBox.expand(),
                ),
                ),
              ),
              if (_placingAt != null && _mode == ElectricalMode.add)
                Positioned(
                  left: (_placementPreview(_placingAt!, size).dx - 15)
                      .clamp(0.0, math.max(0.0, size.width - 30)),
                  top: (_placementPreview(_placingAt!, size).dy - 15)
                      .clamp(0.0, math.max(0.0, size.height - 30)),
                  child: IgnorePointer(
                    child: Container(
                      width: 30, height: 30,
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primary
                            .withValues(alpha: .3),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Theme.of(context).colorScheme.primary,
                          width: 2,
                        ),
                      ),
                    ),
                  ),
                ),
              if(_rack!=null)for(final p in planFloor.electricalPoints)
                if(cut.contains(p.id)||powered.contains(p.id))
                  Positioned(key:ValueKey('supply-${p.id}'),
                    left:t.origin.dx+p.xMm*t.scale+ElectricalRoomGeometry.markerOffset(planFloor,p,t.scale).dx-18,
                    top:t.origin.dy+p.yMm*t.scale+ElectricalRoomGeometry.markerOffset(planFloor,p,t.scale).dy-18,
                    child:IgnorePointer(child:AnimatedContainer(duration:MediaQuery.disableAnimationsOf(context)?Duration.zero:const Duration(milliseconds:225),
                      width:36,height:36,decoration:BoxDecoration(shape:BoxShape.circle,
                        color:cut.contains(p.id)?Colors.black54:Colors.transparent,
                        border:Border.all(width:2.5,color:cut.contains(p.id)?Colors.redAccent:Colors.greenAccent)),
                      child:cut.contains(p.id)?const Icon(Icons.power_off,size:20,color:Colors.white):null))),
              if(widget.labCompactUi && !_inline && !_inLightMode && !_labMulti && _show3dRoutes && !(_visitedLine!=null && _visitedFrom==ElectricalWorkspaceView.board) &&
                widget.floor.electricalNetwork?.circuits.any((c)=>c.kind==ElectricalCircuitKind.lowVoltage)==true)
                Positioned(left:8,top:8,child:Material(color:const Color(0xed2f2924),borderRadius:BorderRadius.circular(20),
                  child:TextButton.icon(key:const ValueKey('signal-layer'),icon:const Icon(Icons.layers_outlined,size:16),
                    onPressed:()=>setState((){
                      _signalOnly=_signalOnly==null?true:_signalOnly==true?false:null;
                      _routeCircuitFilterId=_measurePoint=_measureCable=null;
                    }),label:Text(_signalOnly==null?'Все трассы':_signalOnly==true?'Слаботочка':'Силовые')))),
              if(_bend!=null) Positioned.fill(child:BendHandles(_bend!,t.origin,t.scale)),
              if(widget.labCompactUi && !_labMulti && !_inLightMode && !_inline && _mode!=ElectricalMode.wire &&
                  (widget.floor.electricalRuns.isNotEmpty || widget.floor.electricalNetwork?.routes3d.isNotEmpty==true))
                Positioned(right:8,top:8,child:Material(color:const Color(0xed2f2924),shape:const CircleBorder(),child:_routeEye())),
              if (!_labMulti && !_inLightMode && !_inline) Positioned(
                right: 12,
                bottom: 12,
                child: Transform.scale(
                  scale: widget.labCompactUi ? 1 : .82,
                  alignment: Alignment.bottomRight,
                  child: _quickFan(),
                ),
              ),
            ]));
            },
          ),
        ),
        if(_rack!=null)RackTray(_rack!,refresh:()=>setState((){}),save:_saveRack),
        if(_job!=null)JobTray(_job!,refresh:()=>setState((){}),save:_saveJob,elevation:()async{
          if(_job!.dirty){await _saveJob();if(!mounted||_job!=null)return;}
          else{await _cancelInline();if(!mounted||_job!=null)return;}
          await _showWallElevation();
        }),
        if(_generation!=null) GenerationBar(data:_generation!,refresh:()=>setState((){}),save:_applyGeneration),
        if(_bend!=null) BendBar(_bend!,change:(fn){if(!_busyPlan)setState(fn);},busy:_busyPlan,
          save:(){
            final edit=_bend!;
            if(_busyPlan||!edit.changed||edit.dragging)return;
            _commitPlan(edit.preview,selected:edit.pointId,showRoutes:true);
          }),
        if (_routes != null)
          InlineRoutes(session:_routes!,changed:()=>setState((){}),cancel:_cancelInline,
            save:()=>_commitPlan(_routes!.preview)),
        if(_signalMode) Padding(padding:const EdgeInsets.all(14),child:SoftEntry(key:ValueKey(_signal?.hubId),
          child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Text(_signal==null?'Отметь на плане место узла связи или выбери свободную коробку.':
              'Интернет · ${_signal!.data}   /   ТВ · ${_signal!.television}   ·   Нажми для переноса узла'),
            const Text('Бирюзовый — U/UTP, сиреневый — RG-6. Эскиз по потолку, расстояния до силовых линий не проверены.',style:ZamerTypography.caption),
            if(_signal!=null)FilledButton(key:const ValueKey('signal-save'),
              onPressed:()=>_commitPlan(_signal!.preview,showRoutes:true),child:const Text('Сохранить трассы')),
          ]))),
        if (_boxes != null)
          Padding(padding:const EdgeInsets.all(12),child:Row(children:[
            const Expanded(child:Text('Нажми на лишнюю коробку, чтобы убрать её.')),
            FilledButton(key:const ValueKey('apply-boxes'),onPressed:_boxes!.isEmpty ? null :
              ()=>_commitPlan(planFloor),child:Text('Добавить · ${_boxes!.length}')),
          ])),
        if (_pairNext != null)
          Padding(padding:const EdgeInsets.all(14),child:Text(partners.isEmpty ?
            'Нет свободной клавиши. Вернись и добавь ещё один одноклавишный выключатель.' :
            'Нажми выключатель со знаком +. Оба станут проходными и сохранят управление светом.')),
        if (review != null) SoftEntry(child:_lightPreviewBar(review,litIds.length)),
        if (_editingLamp != null) _lampEditBar(_editingLamp!),
        if(_lightDraft!=null) _lightEditBar(),
        if (_workspaceView == ElectricalWorkspaceView.pointsRoutes && _labMulti)
          _labBatchBar(),
        if (_workspaceView == ElectricalWorkspaceView.pointsRoutes && !_labMulti && !_inLightMode && !_inline &&
            selected != null)
          if (widget.labCompactUi)
             AnimatedSize(duration:const Duration(milliseconds:190),curve:Curves.easeOutCubic,
               alignment:Alignment.bottomCenter,child:SoftEntry(key:ValueKey('point-entry-${selected.id}'),
                 child:_labSelectedSummary(selected,trace,visit,visitIndex)))
           else
           ElectricalCompactInspector(
             floor: widget.floor,
            point: selected,
            onDatum: () => _editMountingDirect(selected),
            onHeight: () => _quickPointHeight(selected),
            onLoad: () => _editConsumerDraftDirect(selected),
          ),
        if (_workspaceView == ElectricalWorkspaceView.pointsRoutes &&
            !widget.embedded && !widget.labCompactUi && widget.floor.electricalPoints.isNotEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Ведомость электрики',
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Точек: ${widget.floor.electricalPoints.length} • линий: ${widget.floor.electricalRuns.length}',
                    ),
                    ...cableTotals.entries.map(
                      (e) => Text('${e.key}: ${e.value.toStringAsFixed(1)} м'),
                    ),
                    if (_wireStartId != null)
                      const Padding(
                        padding: EdgeInsets.only(top: 5),
                        child: Text(
                          'Выбери следующую точку для продолжения линии.',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          ]))),
      ],
      ),
    ));
  }
}

class _WallHit {
  const _WallHit({
    required this.wall,
    required this.point,
    required this.offsetMm,
    required this.distanceMm,
  });
  final PlanWall wall;
  final math.Point<double> point;
  final double offsetMm;
  final double distanceMm;
}

class _Tx {
  const _Tx({required this.scale, required this.origin});
  final double scale;
  final Offset origin;
}

Path _electricalSector(Offset center, double inner, double outer, int slot) {
  final angle = math.pi + slot * math.pi / 4;
  final point = center + Offset(math.cos(angle), math.sin(angle)) * ((inner + outer) / 2);
  return Path()..addOval(Rect.fromCircle(center: point, radius: outer > 150 ? 34 : 27));
}

class _ElectricalFanSectorClipper extends CustomClipper<Path> {
  const _ElectricalFanSectorClipper(this.center, this.inner, this.outer, this.slot);
  final Offset center;
  final double inner, outer;
  final int slot;
  @override
  Path getClip(Size size) => _electricalSector(center, inner, outer, slot);
  @override
  bool shouldReclip(covariant _ElectricalFanSectorClipper old) =>
    center != old.center || inner != old.inner || outer != old.outer || slot != old.slot;
}

class _ElectricalFanSectorPainter extends CustomPainter {
  const _ElectricalFanSectorPainter(this.center, this.inner, this.outer, this.slot, this.active);
  final Offset center;
  final double inner, outer;
  final int slot;
  final bool active;
  @override
  void paint(Canvas canvas, Size size) {
    final path = _electricalSector(center, inner, outer, slot);
    canvas.drawPath(path, Paint()..shader = ZamerGlassSurface.surface.createShader(path.getBounds()));
    canvas.drawPath(path, Paint()..color = active ? ZamerGlassSurface.peach : ZamerColors.outlineLight
      ..strokeWidth = active ? 2 : 1.3..style = PaintingStyle.stroke);
  }
  @override
  bool shouldRepaint(covariant _ElectricalFanSectorPainter old) =>
    center != old.center || inner != old.inner || outer != old.outer || slot != old.slot || active != old.active;
}

class _LabFanArcPainter extends CustomPainter {
  const _LabFanArcPainter(this.center,this.reveal);
  final Offset center;
  final double reveal;
  @override
  void paint(Canvas canvas,Size size){
    void band(double r,double alpha){
      final rect=Rect.fromCircle(center:center,radius:r);
      final path=Path()..addArc(rect,math.pi-.04,math.pi/2+.08);
      canvas.drawPath(path,Paint()..color=const Color(0x99403D39).withValues(alpha:.6*alpha)
        ..style=PaintingStyle.stroke..strokeWidth=53..strokeCap=StrokeCap.round);
      canvas.drawPath(path,Paint()..color=const Color(0xE62B2D31).withValues(alpha:.9*alpha)
        ..style=PaintingStyle.stroke..strokeWidth=50..strokeCap=StrokeCap.round);
    }
    if(reveal>.001)band(108+40*reveal,reveal);
    band(73,1);
  }
  @override
  bool shouldRepaint(covariant _LabFanArcPainter old)=>old.center!=center||old.reveal!=reveal;
}
