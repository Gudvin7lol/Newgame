import '../renderer3d/zamer_gpu_viewport.dart';
import 'package:flutter/material.dart';

import '../application/workspace_action_registry.dart';
import '../application/workspace_session.dart';
import '../design_system/zamer_measure_chrome.dart';
import '../design_system/zamer_tokens.dart';
import '../models/models.dart';
import '../services/equipment_placement_service.dart';
import '../services/plan_viewport_link.dart';
import '../widgets/recovered_workspace_navigation.dart';
import '../widgets/workspace_master_header.dart';
import '../widgets/workspace_navigation.dart';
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
  MeasureBookmark({this.domain = WorkspaceDomain.plan, this.onDomain,
    this.electricalView = ElectricalWorkspaceView.pointsRoutes});
  ElectricalWorkspaceView electricalView;
  WorkspaceDomain domain;
  final ValueChanged<WorkspaceDomain>? onDomain;
  PlanViewportSnapshot? viewport;
  bool livePlan = true;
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
    required this.onOpenPhoto,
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
  final VoidCallback onOpenPhoto;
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
  final ValueNotifier<String?> _objectFanCommands = ValueNotifier(null);
  final ValueNotifier<String?> _floorFanCommands = ValueNotifier(null);
  late final ValueNotifier<PlanViewportSnapshot?> _sharedViewport;
  late bool _livePlan;
  bool _leftFan = false;
  bool _focusPlan=false;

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
    _livePlan = widget.bookmark?.livePlan ?? true;
    _session.selectDomain(widget.bookmark?.domain ?? WorkspaceDomain.plan);
    _sharedViewport = ValueNotifier<PlanViewportSnapshot?>(
      widget.bookmark?.viewport,
    )..addListener(_rememberViewport);
  }

  @override
  void didUpdateWidget(covariant RecoveredMeasureWorkspaceScreen oldWidget){
    super.didUpdateWidget(oldWidget);
    if(widget.floor.id!=oldWidget.floor.id || widget.project.id!=oldWidget.project.id){
      _blending=false;
      _selectionKind=null;
      _planTool=MeasurePlanTool.select;
      _livePlan=widget.bookmark?.livePlan??true;
      _sharedViewport.value=identical(widget.bookmark,oldWidget.bookmark)?null:widget.bookmark?.viewport;
    }
  }

  void _rememberViewport() {
    widget.bookmark?.viewport = _sharedViewport.value;
  }

  int _objectCommandSerial = 0;
  int _floorCommandSerial = 0;
  MeasurePlanTool _planTool = MeasurePlanTool.select;
  OpeningType? _preferredOpeningType;
  ElectricalMode _electricalMode = ElectricalMode.select;
  ElectricalPointType _electricalType = ElectricalPointType.socket;
  ZMeasureViewMode _view = ZMeasureViewMode.twoD;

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
    _objectFanCommands.dispose();
    _floorFanCommands.dispose();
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

  void _selectView(ZMeasureViewMode value) {
    if (value == ZMeasureViewMode.twoD) {
      if (_view != value) {
        _session.setView(WorkspaceView.twoD);
        setState(() => _view = value);
      }
      return;
    }
    if (value == ZMeasureViewMode.threeD) {
      _session.setView(WorkspaceView.threeD);
      widget.onOpen3D();
      return;
    }
    if (value == ZMeasureViewMode.photo) {
      _session.setView(WorkspaceView.photo);
      widget.onOpenPhoto();
    }
  }

  int _switchSerial = 0;
  bool _blending = false;

  void _selectLayer(int value) {
    // Re-selecting the active domain must preserve the current task and
    // any partially drawn geometry, as required by UI Kit 1.2.
    if (value == _layer) return;
    _switchSerial++;
    _blending = _layer <= 4 && value <= 4 && _livePlan && _sharedViewport.value != null;
    setState(() {
      _view = ZMeasureViewMode.twoD;
      _session.setView(WorkspaceView.twoD);
      _focusPlan=false;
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
    if (_taskActivated && value == _categoryIndex) return;
    setState(() {
      _categoryIndex = value;
      _taskActivated = true;
      _selectionKind = null;
      _activeFanCommand = 'select';
      // A tool strip button is an actual action, not a second menu that
      // requires another tap in the radial dial to begin construction.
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
    if(_layer==0 && id=='partition'){_selectTask(1);return;}
    if(_layer==0 && id=='dimensions'){_selectTask(4);return;}
    if(_layer==1 && const {'shift','exact'}.contains(id)){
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
        if (id == 'select') _selectionKind = null;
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

  Widget _kitTasks() {
    if(_focusPlan)return const SizedBox.shrink();
    final current = _layer < 4 ? _layer : 0;
    final categories = ZamerKitNavigation.categories(current);
    final visibleIndices = _visibleTaskIndices(current);
    return Container(
      height: 46,
      decoration: const BoxDecoration(
        color: ZamerKitColors.bg,
        border: Border(bottom: BorderSide(color: ZamerKitColors.line)),
      ),
      child: Row(
        children: [
          if (current == WorkspaceDomain.floor.index)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 3, 0, 4),
                child: Row(
                  key: const ValueKey('kit-v2-tasks'),
                  children: [
                    for (final index in visibleIndices) ...[
                      if (index > 0) const SizedBox(width: 4),
                      Expanded(
                        child: ZamerKitSegment(
                          key: ValueKey('kit-v2-task-$index'),
                          label: categories[index],
                          fitLabel: true,
                          icon: const [
                            Icons.grid_on_outlined,
                            Icons.layers_outlined,
                            Icons.format_color_fill_outlined,
                          ][index],
                          selected: index == 0,
                          onTap: () => _selectTask(index),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            )
          else
          Expanded(
            child: ListView.separated(
              key: const ValueKey('kit-v2-tasks'),
              padding: const EdgeInsets.fromLTRB(8, 3, 8, 4),
              scrollDirection: Axis.horizontal,
              itemCount: visibleIndices.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (_, index) {
                final sourceIndex = visibleIndices[index];
                final selected = _categoryIndex == sourceIndex &&
                    _taskActivated;
                final icon = switch (current) {
                  0 => [Icons.border_outer_rounded, Icons.view_week_outlined,
                    Icons.door_front_door_outlined, Icons.auto_delete_outlined,
                    Icons.straighten_outlined][sourceIndex],
                  2 => Icons.chair_alt_outlined,
                  _ => [Icons.power_outlined, Icons.toggle_on_outlined,
                    Icons.lightbulb_outline, Icons.polyline_outlined,
                    Icons.electrical_services_outlined, Icons.hub_outlined]
                    [sourceIndex],
                };
                return KeyedSubtree(
                  key: ValueKey('kit-v2-task-$sourceIndex'),
                  // Horizontal ListView gives children unbounded width.
                  // An explicit chip width keeps the Segment's LayoutBuilder
                  // and Flexible label valid on small Android screens.
                  child: SizedBox(
                    width: categories[sourceIndex].length > 10
                        ? 112 : categories[sourceIndex].length > 7
                            ? 96 : 82,
                    child: ZamerKitSegment(
                      label: categories[sourceIndex],
                      icon: icon,
                      selected: selected,
                      onTap: () => _selectTask(sourceIndex),
                    ),
                  ),
                );
              },
            ),
          ),
          IconButton(
            key: const ValueKey('kit-v2-task-overflow'),
            onPressed: _showMoreTools,
            icon: const Icon(Icons.more_vert_rounded,
              color: ZamerKitColors.peach),
            tooltip: 'Все инструменты и разделы',
          ),
        ],
      ),
    );
  }

  List<int> _visibleTaskIndices(int domain) => switch (domain) {
    // Dimensions stay available in the overflow sheet so the main ribbon
    // remains focused on the four frequent construction tools.
    0 => const [0, 1, 2, 3],
    // Lines and groups are contextual electrical operations.
    3 => const [0, 1, 2, 4],
    _ => List<int>.generate(
      ZamerKitNavigation.categories(domain).length,
      (index) => index,
    ),
  };

  List<int> _overflowTaskIndices(int domain) => switch (domain) {
    0 => const [4],
    3 => const [3, 5],
    _ => const <int>[],
  };

  void _showMoreTools() {
    final overflowTasks = _overflowTaskIndices(_layer);
    final overflowLabels = ZamerKitNavigation.categories(_layer);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: ZamerKitColors.panel,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Инструменты замера',
                style: TextStyle(fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: ZamerKitColors.text)),
              const SizedBox(height: 12),
              // Retain engineering and materials features without crowding
              // the four approved top-level tabs.
              // Main workspace modes are already visible in the top bar.
              // The overflow lists ONLY additional modules, not duplicates.
              ZWorkspaceSubnav(
                items: [_layers[4], _layers[5]],
                selectedIndex: _layer == 4 ? 0 : _layer == 5 ? 1 : -1,
                onSelected: (value) {
                  Navigator.pop(ctx);
                  _selectLayer(value == 0 ? 4 : 5);
                },
              ),
              if (overflowTasks.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Дополнительные инструменты',
                    style: TextStyle(
                      color: ZamerKitColors.muted,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                for (final taskIndex in overflowTasks)
                  ListTile(
                    dense: true,
                    leading: const Icon(
                      Icons.tune_rounded,
                      color: ZamerKitColors.peach,
                    ),
                    title: Text(overflowLabels[taskIndex]),
                    onTap: () {
                      Navigator.pop(ctx);
                      _selectTask(taskIndex);
                    },
                  ),
              ],
              const SizedBox(height: 12),
              ZMeasureViewTabs(
                value: _view,
                enabledModes: const [
                  ZMeasureViewMode.twoD,
                  ZMeasureViewMode.threeD,
                  ZMeasureViewMode.photo,
                ],
                onChanged: (mode) {
                  Navigator.pop(ctx);
                  _selectView(mode);
                },
              ),
              const SizedBox(height: 8),
              ListTile(
                leading: const Icon(Icons.inventory_2_outlined),
                title: const Text('Единый каталог мебели'),
                onTap: () { Navigator.pop(ctx); _openCatalogSheet(); },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openCatalogSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: ZamerColors.background,
      barrierColor: Colors.black.withValues(alpha: .72),
      builder: (sheetContext) => FractionallySizedBox(
        heightFactor: .88,
        child: MasterEquipmentScreen(
          projectTitle: widget.project.name,
          embedded: true,
          singleFurnitureView: false,
          onAdd: (item) {
            () async {
              final object = EquipmentPlacementService.addCatalogItem(
                floor: widget.floor,
                item: item,
              );
              try {
                await _commitChanged();
                if (!mounted) return;
                setState(() {
                  _view = ZMeasureViewMode.twoD;
                  _layer = 2;
                });
                if (sheetContext.mounted) Navigator.pop(sheetContext);
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(
                      duration: const Duration(milliseconds: 1200),
                      content: Text(
                        '${item.name} добавлен. Перемещай и вращай его прямо на плане.',
                      ),
                    ),
                  );
              } catch (error) {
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
          },
        ),
      ),
    );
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
        onSelectionChanged: (kind) {
          if (mounted && kind != _selectionKind) {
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
          if (!mounted) return;
          final kind = object == null ? null : 'object';
          if (kind != _selectionKind) {
            setState(() {
              _selectionKind = kind;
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
        key: const ValueKey('works-embedded'),
        project: widget.project,
        floorId: widget.floor.id,
        embedded: true,
        onChanged: _commitChanged,
      ),
    ];

    return Scaffold(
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
          if(!_focusPlan)_kitDomains(),
          Expanded(child: LayoutBuilder(builder:(context, space) => Stack(children:[
          Positioned.fill(child: PlanDrawingArea(
            height: space.maxHeight-46, child: Column(children:[
          if (_layer < 3)
            _kitTasks()
          // The electrical editor already provides its own mode switcher.
          else if (_layer == 5)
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
                child: IndexedStack(key:ValueKey(widget.floor.id),index: _layer, children: pages),
              ),
              Positioned(left:8,top:space.maxWidth>=350&&(_planTool==MeasurePlanTool.select||_planTool==MeasurePlanTool.overview)?8:58,child:_layer!=0?const SizedBox.shrink():Material(
                color:const Color(0xe628231f),borderRadius:BorderRadius.circular(13),
                child:IconButton(tooltip:_focusPlan?'Вернуть панели':'План во весь экран',icon:Icon(_focusPlan?Icons.fullscreen_exit:Icons.fullscreen),
                  onPressed:()=>setState(()=>_focusPlan=!_focusPlan)))),
              if (_layer < 3)
                Positioned(
                  // Keep the dial thumb-reachable without obscuring the drawing.
                  left: _leftFan ? 12 : null, right: _leftFan ? null : 12, bottom: 12 + (_layer == 0 && _selectionKind == 'room' ? 68 : 0),
                  child: ZamerKitFan(
                    onHandChanged:(left)=>setState(()=>_leftFan=left),
                    key: const ValueKey('zamer-native-v2-fan'),
                    contextId: '${_fanContext}:${_categoryIndex}',
                    selectedCommand: _activeFanCommand,
                    first: fan.first,
                    second: _layer==2 && _selectionKind=='object'?const ZamerKitCommand('delete','Удалить',Icons.delete_outline):fan.second,
                    outer: [
                      ...fan.outer,
                      if(_layer==0)...const [
                        ZamerKitCommand('wall','Стена',Icons.straighten),
                        ZamerKitCommand('partition','Перегор.',Icons.view_column_outlined),
                        ZamerKitCommand('opening','Проём',Icons.door_front_door_outlined),
                        ZamerKitCommand('demolition','Демонтаж',Icons.handyman_outlined),
                      ],
                      if(_layer==1)...const [
                        ZamerKitCommand('cover','Покрытие',Icons.grid_on),
                        ZamerKitCommand('shift','Сдвиг',Icons.open_with),
                        ZamerKitCommand('exact','Точно',Icons.tune),
                        ZamerKitCommand('underlay','Подложка',Icons.layers_outlined),
                        ZamerKitCommand('plinth','Плинтус',Icons.border_bottom),
                      ],
                      if(_layer==2)...[
                        const ZamerKitCommand('catalog','Каталог',Icons.chair_outlined),
                        if(_selectionKind=='object')fan.second,
                      ],
                    ],
                    onCommand: _fanCommand,
                  ),
                ),
            ],
          )),
          ]))),
          if (_blending && space.maxHeight>46)
            Positioned(top:46,left:0,right:0,bottom:0,child:IgnorePointer(
              child:TweenAnimationBuilder<double>(
                key:ValueKey(_switchSerial),tween:Tween(begin:1.0,end:0.0),
                duration:Duration(milliseconds:MediaQuery.disableAnimationsOf(context)?0:(_livePlan?260:320)),curve:Curves.easeInOutCubic,
                builder:(_,v,child)=>Opacity(opacity:v,child:child),
                onEnd:(){if(mounted)setState(()=>_blending=false);},
                child:ZamerGpuViewportState.transitionFrame(widget.floor,_sharedViewport.value),
              ))),
          ]))),
          if(!_focusPlan)ZRecoveredWorkspacePrimaryNav(
            selectedIndex: 0,
            onSelected: widget.onPrimaryMode,
            onHome: widget.onHome,
            onProfile: widget.onProfile,
          ),
        ],
      ),
    );
  }
}
