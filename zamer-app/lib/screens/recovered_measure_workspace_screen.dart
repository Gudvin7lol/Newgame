import 'dart:async';
import '../widgets/workspace_back.dart';
import '../design_system/zamer_press_effect.dart';
import '../renderer3d/zamer_gpu_viewport.dart';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoPageRoute;

import '../application/workspace_action_registry.dart';
import '../application/workspace_session.dart';
import '../design_system/zamer_tokens.dart';
import '../models/models.dart';
import '../services/equipment_placement_service.dart';
import '../services/object_catalog.dart';
import '../services/plan_viewport_link.dart';
import '../widgets/recovered_workspace_navigation.dart';
import '../widgets/workspace_master_header.dart';
import 'electrical_screen.dart';
import 'engineering_screen.dart';
import 'master_equipment_screen.dart';
import 'materials_screen.dart';
import 'measure_floor_plan_layer_screen.dart';
import 'plan_editor_production_screen.dart';
import 'planning_objects_screen.dart';
import 'works_screen.dart';
import 'measure_plan_tool.dart';
import '../widgets/zamer_ui_kit_v2.dart';
import '../widgets/zamer_fan_profiles_v2.dart';

/// A per-floor bookmark owned by the project route. Switching views can
/// release the canvases without losing the user's place. Never resume an edit
/// gesture, selection or placement tool on a newly mounted canvas.
class MeasureBookmark {
  MeasureBookmark({this.onViewport,this.domain = WorkspaceDomain.plan, this.onDomain,
    this.electricalView = ElectricalWorkspaceView.pointsRoutes});
  ElectricalWorkspaceView electricalView;
  WorkspaceDomain domain;
  final ValueChanged<WorkspaceDomain>? onDomain;
  final ValueChanged<PlanViewportSnapshot>? onViewport;
  PlanViewportSnapshot? viewport;
  bool livePlan = false;
}

/// Unified Measure preserved from the functional 1.5.7 line, with the
/// recovered four-destination project navigation.
class RecoveredMeasureWorkspaceScreen extends StatefulWidget {
  const RecoveredMeasureWorkspaceScreen({
    super.key,
    required this.project,
    required this.floor,
    required this.onChanged,
    required this.onUndo,
    required this.onRedo,
    required this.canUndo,
    required this.canRedo,
    required this.onMore,
    required this.onOpen3D,
    required this.onOpenReview,
    required this.onOpenGeometry,
    required this.onOpenFloors,
    required this.onHome,
    required this.onProfile,
    required this.onPrimaryMode,
    this.bookmark,
  });

  final MeasureProject project;
  final FloorPlan floor;
  final Future<void> Function() onChanged;
  final VoidCallback? onUndo;
  final VoidCallback? onRedo;
  final bool canUndo;
  final bool canRedo;
  final VoidCallback onMore;
  final VoidCallback onOpen3D;
  final VoidCallback onOpenReview;
  final VoidCallback onOpenGeometry;
  final VoidCallback onOpenFloors;
  final VoidCallback onHome;
  final VoidCallback onProfile;
  final ValueChanged<int> onPrimaryMode;
  final MeasureBookmark? bookmark;

  @override
  State<RecoveredMeasureWorkspaceScreen> createState() =>
      _RecoveredMeasureWorkspaceScreenState();
}

class _RecoveredMeasureWorkspaceScreenState
    extends State<RecoveredMeasureWorkspaceScreen> {
  final WorkspaceSession _session = WorkspaceSession();
  final _propertyRequests = ValueNotifier<int>(0);
  final ValueNotifier<String?> _objectFanCommands = ValueNotifier(null);
  final ValueNotifier<String?> _floorFanCommands = ValueNotifier(null);
  late final ValueNotifier<PlanViewportSnapshot?> _sharedViewport;
  late bool _livePlan;
  bool _leftFan = false;
  bool _focusPlan=false;
  final _fingers=<int>{};
  bool _pinching=false;
  void _finger(int id,bool down){
    if(down){_fingers.add(id);}else{_fingers.remove(id);}
    if(_pinching!=(_fingers.length>1))setState(()=>_pinching=_fingers.length>1);
  }
  Widget _chrome(Widget child)=>IgnorePointer(ignoring:_pinching,child:AnimatedOpacity(
    duration:Duration(milliseconds:MediaQuery.disableAnimationsOf(context)?0:150),
    opacity:_pinching?0:1,child:child));
  String? _pendingDelete;
  DateTime? _deleteUntil;
  bool get _confirmDelete=>_selectionKind=='object'&&_pendingDelete!=null&&
      _pendingDelete==_session.selection?.id&&(_deleteUntil?.isAfter(DateTime.now())??false);

  void _changePlanMode(bool value) {
    if(_livePlan==value)return;
    _switchSerial++;
    _blending=_livePlan && _sharedViewport.value!=null;
    setState(() => _livePlan = value);
    widget.bookmark?.livePlan = value;
  }

  @override
  void initState() {
    super.initState();
    _livePlan = widget.bookmark?.livePlan ?? false;
    _session.selectDomain(widget.bookmark?.domain ?? WorkspaceDomain.plan);
    _sharedViewport = ValueNotifier<PlanViewportSnapshot?>(
      widget.bookmark?.viewport,
    )..addListener(_rememberViewport);
  }

  @override
  void didUpdateWidget(covariant RecoveredMeasureWorkspaceScreen oldWidget){
    super.didUpdateWidget(oldWidget);
    if(widget.floor.id!=oldWidget.floor.id || widget.project.id!=oldWidget.project.id){
      _previousLayers.clear();
      _blending=false;
      _selectionKind=null;
      _planTool=MeasurePlanTool.select;
      _livePlan=widget.bookmark?.livePlan??false;
      _sharedViewport.value=identical(widget.bookmark,oldWidget.bookmark)?null:widget.bookmark?.viewport;
    }
  }

  Timer? _viewTimer;
  void _rememberViewport() {
    final view=_sharedViewport.value;
    final book=widget.bookmark;
    book?.viewport=view;
    _viewTimer?.cancel();
    if(view!=null&&book?.onViewport!=null){
      _viewTimer=Timer(const Duration(milliseconds:280),()=>book?.onViewport?.call(view));
    }
  }

  int _objectCommandSerial = 0;
  int _floorCommandSerial = 0;
  MeasurePlanTool _planTool = MeasurePlanTool.select;
  OpeningType? _preferredOpeningType;
  ElectricalMode _electricalMode = ElectricalMode.select;
  ElectricalPointType _electricalType = ElectricalPointType.socket;

  // Compatibility accessors let the current production canvases migrate to
  // the shared workspace state without changing their public APIs yet.
  int get _layer => _session.domain.index;
  set _layer(int value) {
    final domain = WorkspaceDomain.values[value];
    _session.selectDomain(domain);
    widget.bookmark?.domain = domain;
    widget.bookmark?.onDomain?.call(domain);
  }

  int get _categoryIndex => _session.taskIndex;
  set _categoryIndex(int value) => _session.selectTask(
    value,
    activated: _session.taskActivated,
  );
  bool get _taskActivated => _session.taskActivated;
  set _taskActivated(bool value) => _session.selectTask(
    _session.taskIndex,
    activated: value,
  );
  String? get _selectionKind => _session.selection?.kind;
  set _selectionKind(String? value) => _session.setSelection(value);
  String get _activeFanCommand => _session.quickAction;
  set _activeFanCommand(String value) => _session.setQuickAction(value);

  @override
  void dispose() {
    _propertyRequests.dispose();
    _objectFanCommands.dispose();
    _floorFanCommands.dispose();
    _viewTimer?.cancel();
    final last=_sharedViewport.value;
    if(last!=null)widget.bookmark?.onViewport?.call(last);
    _sharedViewport.dispose();
    _session.dispose();
    super.dispose();
  }

  Future<void> _commitChanged() async {
    _session.markDirty(true);
    try {
      await widget.onChanged();
    } finally {
      if (mounted) _session.markDirty(false);
    }
  }

  static const _layers = <(String, IconData)>[
    ('План', Icons.architecture_outlined),
    ('Пол', Icons.grid_4x4_outlined),
    ('Объекты', Icons.chair_alt_outlined),
    ('Электрика', Icons.electrical_services_outlined),
    ('Инженерия', Icons.plumbing_outlined),
    ('Материалы', Icons.inventory_2_outlined),
    ('Работы', Icons.handyman_outlined),
  ];

  int _switchSerial = 0;
  bool _blending = false;

  final _previousLayers=<int>[];
  void _backLayer(){
    _selectLayer(_previousLayers.isEmpty?0:_previousLayers.removeLast(),returning:true);
  }

  void _selectLayer(int value,{bool returning=false}) {
    // Re-selecting the active domain must preserve the current task and
    // any partially drawn geometry, as required by UI Kit 1.2.
    if (value == _layer) return;
    if(!returning){
      if(value==0){_previousLayers.clear();}
      else{
        _previousLayers.remove(value);
        _previousLayers.remove(_layer);
        _previousLayers.add(_layer);
      }
    }
    FocusManager.instance.primaryFocus?.unfocus();
    _switchSerial++;
    _blending = _layer <= 4 && value <= 4 && _livePlan && _sharedViewport.value != null;
    setState(() {
      _session.setView(WorkspaceView.twoD);
      _focusPlan=false;_pendingDelete=null;
      _layer = value.clamp(0, _layers.length - 1).toInt();
      _categoryIndex = 0;
      _taskActivated = false;
      _selectionKind = null;
      _activeFanCommand = 'select';
      // Entry into a section always starts in selection, not construction.
      _planTool = MeasurePlanTool.select;
      _electricalMode = ElectricalMode.select;
      _electricalType = ElectricalPointType.socket;
    });
  }

  String get _fanContext {
    if (_layer == 0) {
      if (_selectionKind == 'wall') return 'plan.wall.selected';
      if (_selectionKind == 'node') return 'plan.nodes.edit';
      if (_selectionKind == 'door') return 'plan.door.selected';
      if (_selectionKind == 'window') return 'plan.window.selected';
      if (_selectionKind == 'room') return 'plan.room.selected';
      if (!_taskActivated) return 'plan.idle';
      return switch (_categoryIndex) {
        0 || 1 => 'plan.wall.create',
        2 => 'plan.opening.create',
        3 => 'plan.demolition.create',
        _ => 'plan.dimension.create',
      };
    }
    if (_layer == 1) return switch (_categoryIndex) {
      1 => 'floor.underlay.create',
      2 => 'floor.plinth.create',
      _ => 'floor.idle',
    };
    if (_layer == 2) return _selectionKind == 'object'
        ? 'objects.object.selected' : 'objects.idle';
    return switch (_categoryIndex) {
      0 || 1 => 'electrical.point.create',
      2 => 'electrical.light.create',
      3 => 'electrical.line.create',
      5 => 'electrical.group.create',
      _ => 'electrical.idle',
    };
  }

  Set<String> get _availableFanActions {
    return WorkspaceActionRegistry.actions(
      WorkspaceDomain.values[_layer],
      WorkspaceActionLocation.fan,
    );
  }

  void _selectTask(int value) {
    final options = ZamerKitNavigation.categories(_layer);
    if (value < 0 || value >= options.length) return;
    if (_layer == WorkspaceDomain.objects.index) {
      // A catalog is a repeatable action, including after dismissing it.
      _openCatalogSheet();
      return;
    }
    if (_layer == WorkspaceDomain.floor.index) {
      final action = const ['cover', 'underlay', 'plinth'][value];
      _floorFanCommands.value = '${++_floorCommandSerial}:$action';
      return;
    }
    
    setState(() {
      _categoryIndex = value;
      _taskActivated = true;
      _selectionKind = null;
      _activeFanCommand = _layer==0 ? const ['wall','partition','opening','demolition','measure'][value] : 'select';
      _planTool = _layer == 0 ? switch (value) {
        0 => MeasurePlanTool.exterior,
        1 => MeasurePlanTool.partition,
        2 => MeasurePlanTool.openings,
        3 => MeasurePlanTool.demolition,
        _ => MeasurePlanTool.dimensions,
      } : MeasurePlanTool.select;
      _preferredOpeningType = null;
      if (_layer == 3) {
        _electricalMode = value == 3
            ? ElectricalMode.wire : ElectricalMode.add;
        _electricalType = switch (value) {
          1 => ElectricalPointType.switchPoint,
          2 => ElectricalPointType.ceilingLight,
          4 => ElectricalPointType.panel,
          _ => ElectricalPointType.socket,
        };
      }
    });
  }

  void _fanCommand(String id) {
    if (id == 'properties') {
      if (_layer == 0) _propertyRequests.value=_propertyRequests.value.abs()+1;
      if (_layer == 2) _objectFanCommands.value = '${++_objectCommandSerial}:edit';
      return;
    }
    if(id!='delete'&&_pendingDelete!=null)setState(()=>_pendingDelete=null);
    if (id=='projection') { _changePlanMode(!_livePlan);return; }
    if(_layer==0&&id=='survey'){
      _propertyRequests.value=-(_propertyRequests.value.abs()+1);
      return;
    }
    if (_layer==2 && const {'fit','issues','cw','ccw','pin','group','nudge'}.contains(id)){
      _objectFanCommands.value='${++_objectCommandSerial}:$id';return;
    }
    if(_layer==0 && id=='partition'){_selectTask(1);return;}
    if(_layer==0 && id=='dimensions'){_selectTask(4);return;}
    if(_layer==1 && const {'shift','exact','fit','link','balance','strip'}.contains(id)){
      _floorFanCommands.value='${++_floorCommandSerial}:$id';return;
    }
    if (_layer==0 && const {'wall','opening','demolition'}.contains(id)){
      _selectTask(id=='wall'?0:id=='opening'?2:3);
      return;
    }
    if (_layer==1 && const {'cover','underlay','plinth'}.contains(id)){
      _selectTask(id=='cover'?0:id=='underlay'?1:2);
      return;
    }
    if (_layer==2 && id=='catalog'){_openCatalogSheet();return;}
    if (_layer==2 && id=='delete' && _selectionKind=='object'){
      if(!_confirmDelete){
        final deadline=DateTime.now().add(const Duration(seconds:3));
        setState((){_pendingDelete=_session.selection?.id;_deleteUntil=deadline;});
        Future<void>.delayed(const Duration(seconds:3),(){
          if(mounted&&_deleteUntil==deadline)setState(()=>_pendingDelete=null);
        });
        return;
      }
      setState(()=>_pendingDelete=null);
      _objectFanCommands.value='${++_objectCommandSerial}:delete';
      return;
    }
    if (!_availableFanActions.contains(id)) return;
    if (_layer == 0) {
      final planTool = switch (id) {
        'select' || 'move' => MeasurePlanTool.select,
        'wall' => MeasurePlanTool.exterior,
        'straight' => _categoryIndex == 1
            ? MeasurePlanTool.partition : MeasurePlanTool.exterior,
        'arc' => MeasurePlanTool.arc,
        'opening' || 'door' || 'window' => MeasurePlanTool.openings,
        'nodes' || 'moveNode' => MeasurePlanTool.nodes,
        'segment' || 'whole' => MeasurePlanTool.demolition,
        'measure' || 'linearDimension' || 'chainDimension' =>
          MeasurePlanTool.dimensions,
        _ => MeasurePlanTool.select,
      };
      setState(() {
        _planTool = planTool;
        _activeFanCommand = id;
        _preferredOpeningType = id == 'door' ? OpeningType.door
          : id == 'window' ? OpeningType.window : null;
        if (id == 'wall' || id == 'opening') {
          _taskActivated = true;
          _categoryIndex = id == 'wall' ? 0 : 2;
        }
        if (id == 'door' || id == 'window') _categoryIndex = 2;
        if (id == 'select') { _selectionKind = null; _taskActivated=false; }
      });
      return;
    }
    if (_layer == 2) {
      if (id == 'add') {
        _openCatalogSheet();
        return;
      }
      if (_selectionKind == 'object' ||
          id == 'select' || id == 'move') {
        _objectFanCommands.value = '${++_objectCommandSerial}:$id';
        setState(() => _activeFanCommand = id);
      }
      return;
    }
    if (_layer == 1) {
      if (id == 'select' || id == 'direction' || id == 'start') {
        _floorFanCommands.value = '${++_floorCommandSerial}:$id';
      }
      return;
    }
    if (_layer == 3) {
      setState(() {
        _activeFanCommand = id;
        _electricalMode = switch (id) {
          'line' || 'route' => ElectricalMode.wire,
          'point' || 'singlePoint' || 'light' => ElectricalMode.add,
          _ => ElectricalMode.select,
        };
        if (id == 'light') _electricalType = ElectricalPointType.ceilingLight;
      });
      return;
    }
    if (id == 'select') {
      setState(() => _activeFanCommand = id);
    }
  }

  Widget _kitDomains() => Container(
    color: ZamerKitColors.bg,
    padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
    child: Row(
      children: [
        for (final i in const [0, 1, 2, 3, 4, 6]) ...[
          if (i != 0) const SizedBox(width: 5),
          Expanded(child: KeyedSubtree(
            key: ValueKey('kit-v2-domain-$i'),
            child: ZamerKitSegment(
              label: i == 4 ? 'Инжен.' : _layers[i].$1,
              icon: _layers[i].$2,
              fitLabel: true,
              stacked: true,
              selected: _layer == i,
              onTap: () => _selectLayer(i),
            ),
          )),
        ],
      ],
    ),
  );

  Future<void> _openCatalogSheet() async {
    // A second tap can arrive before the first save completes.
    var adding = false;
    void add(BuildContext sheetContext,ObjectCatalogItem item,Offset? point){
            if (adding || ModalRoute.of(sheetContext)?.isCurrent != true) return;
            adding = true;
            () async {
              final object = EquipmentPlacementService.addCatalogItem(
                floor: widget.floor,
                item: item,
              );
              if(point!=null){object..xMm=point.dx..yMm=point.dy;}
              try {
                await _commitChanged();
                if (!mounted) return;
                setState(() {
                  _layer = 2;
                });
                // Select the inserted identity, not whichever object was
                // previously selected inside the retained canvas.
                _objectFanCommands.value = '${++_objectCommandSerial}:pick:${object.id}';
                if (sheetContext.mounted && ModalRoute.of(sheetContext)?.isCurrent==true) Navigator.pop(sheetContext);
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(
                      duration: const Duration(milliseconds: 1200),
                      content: Text(
                        '${item.name} добавлен',
                      ),
                    ),
                  );
              } catch (error) {
                adding = false;
                EquipmentPlacementService.removeObject(
                  floor: widget.floor,
                  object: object,
                );
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Не удалось добавить объект: $error')),
                  );
                }
              }
            }();

    }
    await Navigator.of(context).push<void>(CupertinoPageRoute<void>(
      builder:(sheetContext)=>MasterEquipmentScreen(
        projectTitle:widget.project.name,singleFurnitureView: false,floor:widget.floor,
        onDrop:(item,point)=>add(sheetContext,item,point),
        onAdd:(item)=>add(sheetContext,item,null),
      ),
    ));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final fan = ZamerFanProfilesV2.canonicalForDomain(
      _layer,
      enabledActions: _availableFanActions,
    );
    final pages = <Widget>[
      PlanEditorProductionScreen(
        projectFloors: widget.project.floors,
        projectWorkBoard: widget.project.workBoard,
        floor: widget.floor,
        onChanged: _commitChanged,
        onOpenObjects: () => _selectLayer(2),
        planTool: _planTool,
        nativeKitV2: true,
        sharedViewport: _sharedViewport,
        livePlan: _livePlan,
        onLivePlanChanged: _changePlanMode,
        viewportActive: _layer == 0,
        preferredOpeningType: _preferredOpeningType,
        propertyRequests: _propertyRequests,
        onEditObject: (id) => _objectFanCommands.value = '${++_objectCommandSerial}:edit:$id',
        onSelectionChanged: (kind) {
          if (mounted && _layer == 0 && kind != _selectionKind) {
            setState(() => _selectionKind = kind);
          }
        },
        onOpenReview: widget.onOpenReview,
        onOpenPlanGeometry: widget.onOpenGeometry,
        onOpen3D: widget.onOpen3D,
        onOpenFloors: widget.onOpenFloors,
        onOpenSettings: widget.onMore,
        onOpenMaterials: () => _selectLayer(5),
        onUndo: widget.onUndo,
        onRedo: widget.onRedo,
        canUndo: widget.canUndo,
        canRedo: widget.canRedo,
      ),
      MeasureFloorPlanLayerScreen(
        project: widget.project,
        floor: widget.floor,
        onChanged: _commitChanged,
        sharedViewport: _sharedViewport,
        livePlan: _livePlan,
        onLivePlanChanged: _changePlanMode,
        viewportActive: _layer == 1,
        fanCommand: _floorFanCommands,
        onToolChanged:(tool){
          if(mounted && _layer==1)setState(()=>_activeFanCommand=tool);
        },
        onStartModeChanged: (active) {
          if (!mounted || _layer != 1) return;
          setState(() => _activeFanCommand = active ? 'start' : 'select');
        },
      ),
      PlanningObjectsScreen(
        floor: widget.floor,
        onChanged: _commitChanged,
        embedded: true,
        sharedViewport: _sharedViewport,
        livePlan: _livePlan,
        onLivePlanChanged: _changePlanMode,
        viewportActive: _layer == 2,
        fanCommand: _objectFanCommands,
        onSelectedObjectChanged: (object) {
          if (!mounted || _layer != 2) return;
          final kind = object == null ? null : 'object';
          if (kind != _selectionKind || (object != null &&
              _session.selection?.id != object.id)) {
            setState(() {
              _pendingDelete=null;
              _session.setSelection(kind, id: object?.id);
              _activeFanCommand = 'select';
            });
          }
        },
      ),
      ElectricalScreen(
        labCompactUi: true,
        embedded: true,
        floor: widget.floor,
        onChanged: _commitChanged,
        sharedViewport: _sharedViewport,
        viewportActive: _layer == 3,
        livePlan:_livePlan,
        requestedMode: _electricalMode,
        requestedType: _electricalType,
        initialWorkspaceView: widget.bookmark?.electricalView ?? ElectricalWorkspaceView.pointsRoutes,
        onWorkspaceViewChanged: (view) { widget.bookmark?.electricalView = view; },
      ),
      EngineeringScreen(floor: widget.floor, onChanged: _commitChanged,
        sharedViewport:_sharedViewport,active:_layer==4,livePlan:_livePlan),
      MaterialsScreen(
        floor: widget.floor,
        project: widget.project,
        onChanged: _commitChanged,
      ),
      WorksScreen(
        key: const ValueKey('works-embedded'),active:_layer==6,
        project: widget.project,
        floorId: widget.floor.id,
        embedded: true,
        onChanged: _commitChanged,
      ),
    ];

    final editing=_layer==0&&(_taskActivated||_planTool!=MeasurePlanTool.select)||
      _layer==1&&_activeFanCommand!='select';
    return BackStep(BackLevel.layer,action:_layer==0?null:_backLayer,
      child:BackStep(BackLevel.fullscreen,action:_focusPlan?()=>setState(()=>_focusPlan=false):null,
      child:BackStep(BackLevel.tool,action:editing?(){
        if(_layer==1){
          _floorFanCommands.value='${++_floorCommandSerial}:select';
          return;
        }
        setState((){
        _planTool=MeasurePlanTool.select;
        _taskActivated=false;
        _selectionKind=null;
        _activeFanCommand='select';
      });}:null,
      child:BackStep(BackLevel.panel,action:_confirmDelete?()=>setState(()=>_pendingDelete=null):null,
      child:Scaffold(
      backgroundColor: ZamerColors.background,
      appBar: _focusPlan?null:ZWorkspaceHeader(
        projectName: widget.project.name,
        floorName: widget.floor.name,
        modeLabel: _layer == 6 ? 'РАБОТЫ' : 'ЗАМЕР',
        onCheck: widget.onOpenReview,
        onUndo: widget.onUndo,
        onRedo: widget.onRedo,
        canUndo: widget.canUndo,
        canRedo: widget.canRedo,
        onMore: widget.onMore,
      ),
      body: Column(
        children: [
          if(_focusPlan)SizedBox(height:MediaQuery.paddingOf(context).top),
          if(!_focusPlan)_chrome(_kitDomains()),
          Expanded(key: const ValueKey('measure-viewport'), child: LayoutBuilder(builder:(context, space) => Stack(children:[
          Positioned.fill(child: PlanDrawingArea(
            height: space.maxHeight, child: Column(children:[
          if (_layer == 5)
            Container(
              height: 56,
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              color: ZamerKitColors.bg,
              child: Text(_layers[_layer].$1,
                style: const TextStyle(color: ZamerKitColors.muted,
                  fontWeight: FontWeight.w600)),
            ),
          // The electrical editor owns its three workspaces and its fan.
          // Do NOT place the generic task strip and a second fan over it.
          // Keep the real CAD/objects drawing unchanged.
          // Keep the actual production canvases. Nothing in the UI Kit
          // redraws or flattens the user's persisted 2D floor plan.
          Expanded(child: Stack(
            children: [
              Positioned.fill(
                child: Listener(onPointerDown:(e)=>_finger(e.pointer,true),onPointerUp:(e)=>_finger(e.pointer,false),
                  onPointerCancel:(e)=>_finger(e.pointer,false),
                  child:WorkspaceMotion(index: _layer, child: IndexedStack(key:ValueKey(widget.floor.id),index: _layer, children: pages))),
              ),
              Positioned(left:8,top:space.maxWidth>=350&&(_planTool==MeasurePlanTool.select||_planTool==MeasurePlanTool.overview)?8:58,child:!const [0,2].contains(_layer)||_pinching?const SizedBox.shrink():Material(
                color:_livePlan?const Color(0xe628231f):const Color(0xfffffbf4),borderRadius:BorderRadius.circular(13),
                child:IconButton(color:_livePlan?null:const Color(0xff39332f),tooltip:_focusPlan?'Вернуть панели':'План во весь экран',icon:Icon(_focusPlan?Icons.fullscreen_exit:Icons.fullscreen),
                  onPressed:()=>setState(()=>_focusPlan=!_focusPlan)))),
              if (_layer < 3)
                Positioned(
                  // Keep the dial thumb-reachable without obscuring the drawing.
                  left: _leftFan ? 12 : null, right: _leftFan ? null : 12, bottom: 12,
                  child: Offstage(offstage:_focusPlan,child:_chrome(ConstrainedBox(constraints:BoxConstraints(maxHeight:(space.maxHeight - 16).clamp(0.0,208.0).toDouble()),child: ZamerKitFan(
                    onHandChanged:(left)=>setState(()=>_leftFan=left),
                    key: const ValueKey('zamer-native-v2-fan'),
                    contextId: '${_fanContext}:${_categoryIndex}',
                    selectedCommand: _activeFanCommand,
                    first: switch (_layer) {
                      0 => const ZamerKitCommand('wall','Стена',Icons.straighten),
                      2 => const ZamerKitCommand('catalog','Добавить',Icons.add),
                      _ => fan.first,
                    },
                    second: switch (_layer) {
                      0 => const ZamerKitCommand('opening','Проём',Icons.door_front_door_outlined),
                      2 => ZamerKitCommand('delete',_confirmDelete?'Точно?':'Удалить',Icons.delete_outline,
                        enabled: _selectionKind == 'object'),
                      _ => fan.second,
                    },
                    outer: [
                      if ((_layer == 0 && const {'door','window','wall','object','room','node'}.contains(_selectionKind)) ||
                          (_layer == 2 && _selectionKind == 'object'))
                        const ZamerKitCommand('properties','Свойства',Icons.tune_rounded),
                      if(_layer==0&&_selectionKind=='room')
                        const ZamerKitCommand('survey','Обмер',Icons.straighten),
                      ...fan.outer,
                      if (_layer == 0) ...[
                        fan.first, fan.second,
                        const ZamerKitCommand('partition','Перегор.',Icons.view_column_outlined),
                        const ZamerKitCommand('demolition','Демонтаж',Icons.handyman_outlined),
                      ],
                      if(_layer==1)...const [
                        ZamerKitCommand('cover','Покрытие',Icons.grid_on),
                        ZamerKitCommand('shift','Сдвиг',Icons.open_with),
                        ZamerKitCommand('exact','Свойства',Icons.tune),
                        ZamerKitCommand('underlay','Подложка',Icons.layers_outlined),
                        ZamerKitCommand('plinth','Плинтус',Icons.border_bottom),
                      ],
                      if (_layer == 2 && _selectionKind == 'object') ...[
                        fan.first, fan.second,
                        const ZamerKitCommand('ccw','−15°',Icons.rotate_left),
                        const ZamerKitCommand('cw','+15°',Icons.rotate_right),
                        const ZamerKitCommand('group','Группа',Icons.group_work_outlined),
                        const ZamerKitCommand('nudge','Сдвиг',Icons.open_with),
                        const ZamerKitCommand('pin','Фикс.',Icons.lock_outline),
                      ],
                      if(_layer==2)...[
                        const ZamerKitCommand('issues','Коллизии',Icons.rule_rounded),
                        const ZamerKitCommand('fit','Вписать',Icons.center_focus_strong),
                        ZamerKitCommand('projection',_livePlan?'CAD':'Сверху',Icons.view_in_ar_outlined),
                      ],
                    ],
                    nextArc:[

                      if(_layer==1)...[
                        const ZamerKitCommand('fit','Вписать',Icons.center_focus_strong),
                        ZamerKitCommand('projection',_livePlan?'CAD':'Сверху',Icons.view_in_ar_outlined),
                        const ZamerKitCommand('link','Связать',Icons.link_rounded),
                        const ZamerKitCommand('balance','По центру',Icons.align_horizontal_center),
                        const ZamerKitCommand('strip','Снять',Icons.layers_clear_outlined),
                      ],
                    ],
                    onCommand: _fanCommand,
                  )))),
                ),
            ],
          )),
          ]))),
          if (_blending && space.maxHeight>0)
            Positioned(top:0,left:0,right:0,bottom:0,child:IgnorePointer(
              child:TweenAnimationBuilder<double>(
                key:ValueKey(_switchSerial),tween:Tween(begin:1.0,end:0.0),
                duration:Duration(milliseconds:MediaQuery.disableAnimationsOf(context)?0:(_livePlan?260:320)),curve:Curves.easeInOutCubic,
                builder:(_,v,child)=>Opacity(opacity:v,child:child),
                onEnd:(){if(mounted)setState(()=>_blending=false);},
                child:ZamerGpuViewportState.transitionFrame(widget.floor,_sharedViewport.value),
              ))),
          ]))),
          if(!_focusPlan)_chrome(ZRecoveredWorkspacePrimaryNav(
            selectedIndex: 0,
            onSelected: widget.onPrimaryMode,
            onHome: widget.onHome,
            onProfile: widget.onProfile,
          )),
        ],
      ),
    )))));
  }
}
