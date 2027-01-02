import '../widgets/workspace_back.dart';
import '../services/furniture_slide.dart';
import '../widgets/element_attachments.dart';
import '../widgets/cad_focus.dart';
import '../widgets/ivory_projections.dart';
import 'dart:math' as math;
import 'dart:async';
import 'package:flutter/foundation.dart' show ValueListenable;

import 'package:flutter/material.dart';

import '../design_system/zamer_components.dart';
import '../design_system/zamer_master_page_header.dart';
import '../design_system/zamer_tokens.dart';
import '../models/models.dart';
import '../renderer3d/zamer_gpu_viewport.dart';
import '../renderer3d/scene_fingerprint.dart';
import '../services/object_catalog.dart';
import '../services/geometry_service.dart';
import '../services/imported_top_view_assets.dart';
import '../services/space_check_service.dart';
import '../services/plan_viewport_link.dart';
import '../widgets/model_thumbnail.dart';
import '../widgets/cad_plan_painter.dart';

import '../services/placement.dart';
import 'master_equipment_screen.dart';
import 'package:flutter/services.dart';
part 'precision_controls.dart';

enum _ObjectMode { add, select }

enum _AddSource { catalog, engineering }

class PlanningObjectsScreen extends StatefulWidget {
  const PlanningObjectsScreen({
    super.key,
    required this.floor,
    required this.onChanged,
    this.embedded = false,
    this.sharedViewport,
    this.livePlan,
    this.onLivePlanChanged,
    this.viewportActive = true,
    this.onSelectedObjectChanged,
    this.fanCommand,
  });
  final FloorPlan floor;
  final Future<void> Function() onChanged;

  /// In Measure the catalog lives in the parent workspace. Embedded mode keeps
  /// this screen focused on direct placement, movement and rotation only.
  final bool embedded;
  final ValueNotifier<PlanViewportSnapshot?>? sharedViewport;
  final bool viewportActive;
  final bool? livePlan;
  final ValueChanged<bool>? onLivePlanChanged;
  final ValueChanged<PlanObject?>? onSelectedObjectChanged;
  final ValueListenable<String?>? fanCommand;

  @override
  State<PlanningObjectsScreen> createState() => _PlanningObjectsScreenState();
}

class _PlanningObjectsScreenState extends State<PlanningObjectsScreen> {
  _ObjectMode _mode = _ObjectMode.add;
  _AddSource _source = _AddSource.catalog;
  ProjectLayer _layer = ProjectLayer.proposed;
  String? _selectedId,_collapsedId;
  final _picked=<String>{};
  PlanObject? _seed;
  Offset _grip=Offset.zero;
  bool _sizing=false;
  Offset _dialStart=Offset.zero,_dialOffset=Offset.zero;
  double _dialAngle=0;
  bool _onMagnet=false;
  PlanObject? _held;
  Offset _holdOrigin=Offset.zero;
  Offset? _dragWorld;
  bool _fine=false;
  bool _blocked=false;

  void _holdStart(LongPressStartDetails d,Size size){
    if(_navigationOnly||_contacts.length!=1)return;
    final hit=_near(_screenToMm(d.localPosition,size),preferSelected:true);
    if(hit==null)return;
    _holdOrigin=d.localPosition;
    _held=hit;
    HapticFeedback.selectionClick();
    setState((){});
  }

  void _holdMove(LongPressMoveUpdateDetails d,Size size){
    final o=_held;
    if(o==null||o.pinned||_picked.isNotEmpty||_navigationOnly)return;
    final travel=d.localPosition-_holdOrigin;
    if(!_fine){
      if(travel.distance<6)return;
      _beginMove(o,_holdOrigin,size);
      _fine=true;
    }
    final shift=fineShift(travel);
    final target=_dragWorld!+shift;
    final old=centerOf(o);
    if(o.bundle.isNotEmpty){
      transformSet(widget.floor,members(widget.floor,o),(v)=>centerOf(v)+(target-old));
    }else{
      o..xMm=target.dx..yMm=target.dy;
      _snapRadiatorToWall(o);
      _snapCatalogMount(o);
      if(ObjectCatalog.byId(o.catalogId).mount!=CatalogMount.wall&&
          SpaceCheckService.intersectsWall(widget.floor,o)){
        slideToWall(widget.floor,o,old.dx,old.dy,target.dx,target.dy);
      }
    }
    _blocked=(centerOf(o)-target).distance>1;
    _gestureDirty=(centerOf(o)-_dragWorld!).distance>.001;
    setState((){});
  }
  void _holdEnd(LongPressEndDetails d){
    final o=_held;
    if(o==null)return;
    _held=null;
    if(_fine){
      unawaited(_objectScaleEnd(ScaleEndDetails()));
    }else{
      setState((){});
      _toggleMember(o);
    }
  }
  void _cancelHold(){
    if(_held==null)return;
    _held=null;
    if(_fine)_cancelObjectDrag();
    if(mounted)setState((){});
  }

  List<SpaceIssue> _issues=const [];
  String? _gestureObjectId;
  double? _gestureSnapAngleDeg;
  Offset _gestureGrabOffset = Offset.zero;
  bool _gestureDirty = false;
  // Viewport transform is independent of object geometry.
  PlanViewportSnapshot? _camera;
  bool _localLivePlan = true;
  bool get _livePlan => widget.livePlan ?? _localLivePlan;

  void _togglePlan() {
    final next = !_livePlan;
    setState(() => _localLivePlan = next);
    widget.onLivePlanChanged?.call(next);
  }
  Size _viewportSize = Size.zero;
  PlanViewportSnapshot? _pinchCamera;
  double _pinchStartScale = 1;
  Offset _pinchStartFocal = Offset.zero;
  VoidCallback? _restoreDrag;
  final _contacts = <int>{};
  bool _navigationOnly = false;
  Offset? _touchOrigin;
  bool _panning = false;

  void _pointerDown(PointerDownEvent event) {
    _contacts.add(event.pointer);
    _navigationOnly = _contacts.length > 1;
    if (!_navigationOnly) {
      _touchOrigin = event.localPosition;
      return;
    }
    _touchOrigin = null;
    _cancelHold();
    // ScaleGestureRecognizer may end the one-finger segment before
    // starting the pinch. Cancel the tentative edit before that happens.
    _cancelObjectDrag();
  }

  void _cancelObjectDrag() {
    if (_gestureObjectId == null) return;
    setState(() {
      _restoreDrag?.call();
      _fine=false;
      _dragWorld=null;
      _onMagnet=false;
      _restoreDrag = null;
      _gestureObjectId = null;
      _gestureDirty = false;
      _gestureSnapAngleDeg = null;
    });
  }

  String _group = 'Мягкая мебель';
  String _catalogId = 'zm_l06';
  PlanObjectType _engineeringType = PlanObjectType.waterPoint;

  String _id() => 'obj-${DateTime.now().microsecondsSinceEpoch}';

  @override
  void initState() {
    super.initState();
    widget.fanCommand?.addListener(_handleFanCommand);
    if (widget.viewportActive) _adoptViewport();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      var changed = false;
      final liveFixtureIds = <String>{};
      for (final object in widget.floor.planObjects) {
        if (_isFixedLightingObject(object)) {
          liveFixtureIds.add(_fixtureElectricalId(object));
          changed |= _syncLightingElectricalPoint(object);
        }
      }
      final before = widget.floor.electricalPoints.length;
      widget.floor.electricalPoints.removeWhere(
        (point) =>
            point.id.startsWith('fixture:') &&
            !liveFixtureIds.contains(point.id),
      );
      changed |= before != widget.floor.electricalPoints.length;
      if (changed) await widget.onChanged();
      if (mounted) setState(() {});
    });
  }

  @override
  void didUpdateWidget(covariant PlanningObjectsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fanCommand != widget.fanCommand) {
      oldWidget.fanCommand?.removeListener(_handleFanCommand);
      widget.fanCommand?.addListener(_handleFanCommand);
    }
    if (widget.viewportActive && (!oldWidget.viewportActive ||
        oldWidget.sharedViewport != widget.sharedViewport)) {
      _adoptViewport();
    }
    // IndexedStack retains the actual object selection while the parent
    // resets its transient domain context. Undo/restore can also remove
    // that object without a canvas tap. Reconcile the stable ID after build.
    final missing = _selectedId != null && _objectById(_selectedId) == null;
    if (missing) _selectedId = null;
    if(!widget.viewportActive||oldWidget.floor!=widget.floor){_picked.clear();}
    _picked.removeWhere((id)=>_objectById(id)==null);
    if (widget.viewportActive && (!oldWidget.viewportActive || missing)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.viewportActive) _notifySelection();
      });
    }
  }

  @override
  void dispose() {
    widget.fanCommand?.removeListener(_handleFanCommand);
    super.dispose();
  }

  void _notifySelection() =>
      widget.onSelectedObjectChanged?.call(_objectById(_selectedId));

  String? _nudgeId;
  int _stepMm=10;
  bool _movingStep=false;
  Future<void> _moveStep(PlanObject o,Offset d)async{
    if(_movingStep||o.id!=_selectedId)return;
    final items=members(widget.floor,o);
    if(items.any((v)=>v.pinned||ObjectCatalog.byId(v.catalogId).mount!=CatalogMount.floor)){
      _hint('Сдвиг доступен для свободной напольной мебели');return;
    }
    final shift=d*_stepMm.toDouble();
    if(!transformSet(widget.floor,items,(v)=>centerOf(v)+shift)){
      _hint('Сдвиг заблокирован препятствием');return;
    }
    _movingStep=true;
    try{
      HapticFeedback.selectionClick();
      await _commitSet(o);
    }finally{_movingStep=false;}
  }
  Widget _stepBar(PlanObject o){
    Widget arrow(IconData icon,Offset d,String label)=>IconButton(
      tooltip:label,icon:Icon(icon),onPressed:()=>_moveStep(o,d));
    return Positioned(left:6,right:6,bottom:112,child:Center(child:Material(
      borderRadius:BorderRadius.circular(26),elevation:4,
      child:SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(mainAxisSize:MainAxisSize.min,children:[
        TextButton(onPressed:()=>setState(()=>_stepMm=_stepMm==100?1:_stepMm*10),child:Text('$_stepMm мм')),
        arrow(Icons.arrow_back,const Offset(-1,0),'Влево'),
        arrow(Icons.arrow_upward,const Offset(0,-1),'Вверх'),
        arrow(Icons.arrow_downward,const Offset(0,1),'Вниз'),
        arrow(Icons.arrow_forward,const Offset(1,0),'Вправо'),
        IconButton(onPressed:()=>setState(()=>_nudgeId=null),icon:const Icon(Icons.done)),
      ])))));
  }
  int _issueIndex=0;
  void _handleFanCommand() {
    final message = widget.fanCommand?.value;
    if (message == null || !mounted) return;
    final colon = message.indexOf(':');
    if (colon < 0) return;
    final command = message.substring(colon + 1);
    if (command == 'edit' || command.startsWith('edit:')) {
      final item = _objectById(command == 'edit' ? _selectedId : command.substring(5));
      if (item != null) unawaited(_edit(item));
      return;
    }
    if(_picked.isNotEmpty){
      if(command=='duplicate'){_copyPicked();}else{setState(_picked.clear);}
      return;
    }
    final chosen=_objectById(_selectedId);
    if(chosen!=null){
      if(command=='nudge'){
        if(chosen.pinned||ObjectCatalog.byId(chosen.catalogId).mount!=CatalogMount.floor){
          _hint('Сдвиг доступен для свободной напольной мебели');return;
        }
        setState(()=>_nudgeId=_nudgeId==chosen.id?null:chosen.id);
        return;
      }
      if(command=='pin'){_pin(chosen);return;}
      if(command=='group'&&!chosen.pinned){_editGroup(chosen);return;}
      if(chosen.pinned&&const {'group','cw','ccw','rotate','delete'}.contains(command)){
        _hint('Сначала сними фиксацию');return;
      }
    }
    if (command=='fit') {_resetViewport();return;}
    if (command=='issues') {
      final issues=SpaceCheckService.inspect(widget.floor).where((v)=>
        v.objectIds.any((id)=>_objectById(id)!=null)).toList();
      if(issues.isNotEmpty){
        final issue=issues[_issueIndex++%issues.length];
        _focusIssue(issue);
        ScaffoldMessenger.of(context)..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(duration:const Duration(seconds:2),content:Text(issue.description)));
      }else{
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Нет пересечений мебели')));
      }
      return;
    }
    if(command=='cw'||command=='ccw'){unawaited(_rotateSelected(command=='cw'?15:-15));return;}
    if (command.startsWith('pick:')) {
      final object = _objectById(command.substring('pick:'.length));
      if (object == null) return;
      setState(() {
        _selectedId = object.id;
        _mode = _ObjectMode.select;
      });
      _notifySelection();
    } else if (command == 'select' || command == 'move') {
      setState(() => _mode = _ObjectMode.select);
    } else if (command == 'rotate') {
      unawaited(_rotateSelected(90));
    } else if (command == 'duplicate') {
      unawaited(_duplicateSelected());
    } else if (command == 'delete') {
      unawaited(_deleteSelected());
    }
  }

  Future<void> _duplicateSelected() async {
    final original = _objectById(_selectedId);
    if (original == null) return;
    await _insertCopies(members(widget.floor,original));
  }

  Future<void> _deleteSelected() async {
    final object = _objectById(_selectedId);
    if (object == null) return;
    final approved = widget.fanCommand!=null ? true : await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить предмет?'),
        content: Text(object.label.isEmpty
            ? 'Удалить выбранную модель с плана?'
            : 'Удалить «${object.label}» с плана?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить')),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    _removeLightingElectricalPoint(object);
    widget.floor.planObjects.removeWhere((o) => o.id == object.id);
    setState(() => _selectedId = null);
    _notifySelection();
    await widget.onChanged();
  }

  String _fixtureElectricalId(PlanObject object) => 'fixture:${object.id}';

  bool _isFixedLightingObject(PlanObject object) {
    if (object.catalogId.isEmpty || object.type != PlanObjectType.lighting) {
      return false;
    }
    final mount = ObjectCatalog.byId(object.catalogId).mount;
    return mount == CatalogMount.wall || mount == CatalogMount.ceiling;
  }

  bool _removeLightingElectricalPoint(PlanObject object) {
    final before = widget.floor.electricalPoints.length;
    widget.floor.electricalPoints.removeWhere(
      (point) => point.id == _fixtureElectricalId(object),
    );
    return before != widget.floor.electricalPoints.length;
  }

  bool _syncLightingElectricalPoint(PlanObject object) {
    if (!_isFixedLightingObject(object)) {
      return _removeLightingElectricalPoint(object);
    }
    final item = ObjectCatalog.byId(object.catalogId);
    final id = _fixtureElectricalId(object);
    final isWall = item.mount == CatalogMount.wall;

    var x = object.xMm;
    var y = object.yMm;
    String? wallId;
    double? wallOffsetMm;
    var wallSide = 1;
    if (isWall) {
      final hit = GeometryService.nearestWallProjection(
        widget.floor,
        math.Point<double>(object.xMm, object.yMm),
        thresholdMm: 1600,
      );
      if (hit != null) {
        x = hit.point.x;
        y = hit.point.y;
        wallId = hit.wall.id;
        wallOffsetMm = widget.floor.wallLengthMm(hit.wall) * hit.t;
        final a = widget.floor.nodeById(hit.wall.startNodeId);
        final b = widget.floor.nodeById(hit.wall.endNodeId);
        if (a != null && b != null) {
          final dx = b.xMm - a.xMm;
          final dy = b.yMm - a.yMm;
          final len = math.sqrt(dx * dx + dy * dy);
          if (len > 1) {
            final nx = -dy / len;
            final ny = dx / len;
            final sideValue =
                (object.xMm - hit.point.x) * nx +
                (object.yMm - hit.point.y) * ny;
            wallSide = sideValue >= 0 ? 1 : -1;
          }
        }
      }
    }

    final type = isWall
        ? ElectricalPointType.wallLight
        : ElectricalPointType.ceilingLight;
    final height = isWall
        ? object.elevationMm + object.heightMm / 2
        : widget.floor.defaultHeightMm;

    ElectricalPoint? point;
    for (final candidate in widget.floor.electricalPoints) {
      if (candidate.id == id) {
        point = candidate;
        break;
      }
    }
    if (point == null) {
      widget.floor.electricalPoints.add(
        ElectricalPoint(
          id: id,
          type: type,
          xMm: x,
          yMm: y,
          label: item.name,
          heightMm: height,
          circuit: 'Освещение',
          powerW: isWall ? 12 : 24,
          wallId: wallId,
          wallOffsetMm: wallOffsetMm,
          wallSide: wallSide,
        ),
      );
      return true;
    }

    var changed = false;
    void assign(bool condition, void Function() update) {
      if (!condition) return;
      update();
      changed = true;
    }

    assign(point.type != type, () => point!.type = type);
    assign((point.xMm - x).abs() > 0.01, () => point!.xMm = x);
    assign((point.yMm - y).abs() > 0.01, () => point!.yMm = y);
    assign(point.label != item.name, () => point!.label = item.name);
    assign(
      (point.heightMm - height).abs() > 0.01,
      () => point!.heightMm = height,
    );
    assign(point.circuit != 'Освещение', () => point!.circuit = 'Освещение');
    assign(
      (point.powerW - (isWall ? 12 : 24)).abs() > 0.01,
      () => point!.powerW = isWall ? 12 : 24,
    );
    assign(point.wallId != wallId, () => point!.wallId = wallId);
    assign(
      point.wallOffsetMm != wallOffsetMm,
      () => point!.wallOffsetMm = wallOffsetMm,
    );
    assign(point.wallSide != wallSide, () => point!.wallSide = wallSide);
    return changed;
  }


  void _publishViewport() {
    if (!widget.viewportActive || _viewportSize.isEmpty) return;
    final link = widget.sharedViewport;
    if (link == null) return;
    final snapshot = _camera ?? _fitCamera(_viewportSize);
    if (!snapshot.valid || (link.value?.nearlyEquals(snapshot) ?? false)) return;
    link.value = snapshot;
  }

  void _adoptViewport() {
    final saved = widget.sharedViewport?.value;
    if (saved != null && saved.valid) _camera = saved;
  }

  void _focusIssue(SpaceIssue issue) {
    if (!mounted || _viewportSize.isEmpty) return;
    final object = issue.objectIds.map(_objectById).nonNulls.firstOrNull;
    if (object == null) return;
    final tx = _tx(_viewportSize);
    if (tx.scale <= 0) return;
    final extent = math.max(1200.0, math.max(object.widthMm, object.depthMm));
    final scale = _viewportSize.shortestSide * .55 / extent;
    setState(() {
      _mode = _ObjectMode.select;
      _selectedId = object.id;
      _camera = PlanViewportSnapshot(
        centerXMm: object.xMm,
        centerYMm: object.yMm,
        pixelsPerMm: PlanViewportSnapshot.limitScale(scale),
      );
    });
    _notifySelection();
    _publishViewport();
  }

  void _changeViewportZoom(double factor) {
    if (_viewportSize.isEmpty) return;
    final camera = _camera ?? _fitCamera(_viewportSize);
    setState(() => _camera = camera.transformGesture(
      focalBefore: Offset.zero, focalAfter: Offset.zero, scaleFactor: factor,
    ));
    _publishViewport();
  }

  void _resetViewport() {
    setState(() => _camera = null);
    _publishViewport();
  }

  _ObjTx _tx(Size size) {
    final camera = _camera ?? _fitCamera(size);
    return _ObjTx(
      scale: camera.pixelsPerMm,
      origin: camera.worldToScreen(Offset.zero, size),
    );
  }

  PlanViewportSnapshot _fitCamera(Size size) {
    final pts = <math.Point<double>>[];
    for (final n in widget.floor.nodes) pts.add(math.Point(n.xMm, n.yMm));
    // The viewport must be based on the fixed room geometry. Including the
    // dragged object's position rescales the plan on every touch update.
    if (pts.isEmpty) {
      return const PlanViewportSnapshot(
        centerXMm: 0, centerYMm: 0, pixelsPerMm: .08,
      );
    }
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
    final w = math.max(1800.0, maxX - minX + 1200);
    final h = math.max(1800.0, maxY - minY + 1200);
    final scale = math.min(size.width / w, size.height / h);
    return PlanViewportSnapshot(
      centerXMm: (minX + maxX) / 2,
      centerYMm: (minY + maxY) / 2,
      pixelsPerMm: PlanViewportSnapshot.limitScale(scale),
    );
  }

  math.Point<double> _screenToMm(Offset p, Size size) {
    final tx = _tx(size);
    return math.Point<double>(
      (p.dx - tx.origin.dx) / tx.scale,
      (p.dy - tx.origin.dy) / tx.scale,
    );
  }

  PlanObject? _objectById(String? id) {
    if (id == null) return null;
    for (final o in widget.floor.planObjects) {
      if (o.id == id) return o;
    }
    return null;
  }

  void _snapObjectGuides(PlanObject o) {
    final radius = _viewportSize.isEmpty ? 80.0 :
        (5.0 / _tx(_viewportSize).scale).clamp(8.0, 90.0).toDouble();
    final delta=magnet(widget.floor,o,radius);
    final hit=delta.distance>.01;
    if(hit&&!_onMagnet)HapticFeedback.selectionClick();
    _onMagnet=hit;
    o.xMm+=delta.dx;
    o.yMm+=delta.dy;
  }

  bool _kitchen(PlanObject o)=>o.catalogId.startsWith('kitchen-')||
    (o.catalogId.isNotEmpty&&ObjectCatalog.byId(o.catalogId).group.toLowerCase().contains('кух')&&
    ObjectCatalog.byId(o.catalogId).mount==CatalogMount.floor);

  void _alignKitchenPlane(PlanObject o) {
    if (!_kitchen(o)) return;
    PlanObject? best;
    var bestDistance = 1500.0;
    for (final other in widget.floor.planObjects) {
      if (other.id == o.id || !_kitchen(other)) continue;
      final dx = other.xMm - o.xMm;
      final dy = other.yMm - o.yMm;
      final d = math.sqrt(dx * dx + dy * dy);
      if (d < bestDistance) {
        bestDistance = d;
        best = other;
      }
    }
    if (best == null) return;
    final a = best.rotationDeg * math.pi / 180;
    final nx = -math.sin(a);
    final ny = math.cos(a);
    final targetPlane = best.xMm * nx + best.yMm * ny - best.depthMm / 2;
    final ownPlane = o.xMm * nx + o.yMm * ny - o.depthMm / 2;
    final delta = targetPlane - ownPlane;
    final tolerance=_viewportSize.isEmpty?35.0:(4/_tx(_viewportSize).scale).clamp(2.0,55.0);
    if(delta.abs()>tolerance)return;
    // Keep an intentional rotation, including a cabinet facing the other way.
    if(((o.rotationDeg-best.rotationDeg+180)%360-180).abs()>1)return;
    {
      o.xMm += nx * delta;
      o.yMm += ny * delta;
    }
    final tx = math.cos(a), ty = math.sin(a);
    final along = (o.xMm - best.xMm) * tx + (o.yMm - best.yMm) * ty;
    final endToStart = (best.widthMm + o.widthMm) / 2;
    final snapped = along >= 0 ? endToStart : -endToStart;
    if ((along - snapped).abs() <= tolerance) {
      o.xMm += tx * (snapped - along);
      o.yMm += ty * (snapped - along);
    }
  }

  void _snapRadiatorToWall(PlanObject o) {
    if (o.type != PlanObjectType.radiator && o.catalogId != 'radiator') return;
    final hit = GeometryService.nearestWallProjection(
      widget.floor,
      math.Point(o.xMm, o.yMm),
      thresholdMm: 600,
    );
    if (hit == null) return;
    final a = widget.floor.nodeById(hit.wall.startNodeId);
    final b = widget.floor.nodeById(hit.wall.endNodeId);
    if (a == null || b == null) return;
    final dx = b.xMm - a.xMm, dy = b.yMm - a.yMm;
    final length = math.sqrt(dx * dx + dy * dy);
    if (length < 1) return;
    final nx = -dy / length, ny = dx / length;
    final side = (o.xMm - hit.point.x) * nx + (o.yMm - hit.point.y) * ny >= 0
        ? 1.0
        : -1.0;
    final clearance = hit.wall.thicknessMm / 2 + o.depthMm / 2 + 8;
    o.xMm = hit.point.x + nx * side * clearance;
    o.yMm = hit.point.y + ny * side * clearance;
    o.rotationDeg = math.atan2(dy, dx) * 180 / math.pi;
  }

  void _snapCatalogMount(PlanObject o) {
    if (o.catalogId.isEmpty) return;
    final item = ObjectCatalog.byId(o.catalogId);
    if (item.mount == CatalogMount.ceiling) {
      o.elevationMm = math.max(0.0, widget.floor.defaultHeightMm - o.heightMm);
      return;
    }
    if (item.mount != CatalogMount.wall) return;

    final hit = GeometryService.nearestWallProjection(
      widget.floor,
      math.Point(o.xMm, o.yMm),
      thresholdMm: 900,
    );
    if (hit == null) return;
    final a = widget.floor.nodeById(hit.wall.startNodeId);
    final b = widget.floor.nodeById(hit.wall.endNodeId);
    if (a == null || b == null) return;
    final dx = b.xMm - a.xMm, dy = b.yMm - a.yMm;
    final length = math.sqrt(dx * dx + dy * dy);
    if (length < 1) return;
    final nx = -dy / length, ny = dx / length;
    final side = (o.xMm - hit.point.x) * nx + (o.yMm - hit.point.y) * ny >= 0
        ? 1.0
        : -1.0;
    final clearance = hit.wall.thicknessMm / 2 + o.depthMm / 2 + 6;
    o.xMm = hit.point.x + nx * side * clearance;
    o.yMm = hit.point.y + ny * side * clearance;
    o.rotationDeg = math.atan2(dy, dx) * 180 / math.pi;
  }

  void _objectScaleStart(ScaleStartDetails d, Size size) {
    _pinchCamera = null;
    _restoreDrag = null;
    _panning = false;
    if (_navigationOnly || d.pointerCount >= 2) {
      _pinchCamera = _camera ?? _fitCamera(size);
      _pinchStartFocal = d.localFocalPoint;
      _pinchStartScale = 1;
      return;
    }
    // Resolve the original hit, before the drag recognizer crosses its slop.
    final start = _touchOrigin ?? d.localFocalPoint;
    final o = _near(_screenToMm(start, size),preferSelected:true);
    if (o == null||o.pinned||_picked.isNotEmpty) {
      _panning = true;
      _pinchCamera = _camera ?? _fitCamera(size);
      _pinchStartFocal = start;
      _pinchStartScale = 1;
      return;
    }
    _beginMove(o,start,size);
  }

  void _beginMove(PlanObject o,Offset start,Size size){
    _dragWorld=centerOf(o);
    _blocked=false;
    {
      final x = o.xMm, y = o.yMm, angle = o.rotationDeg;
      final elevation = o.elevationMm;
      _onMagnet=false;
      final saved={for(final v in members(widget.floor,o))v:centerOf(v)};
      _restoreDrag = () {
        for(final v in saved.keys){v..xMm=saved[v]!.dx..yMm=saved[v]!.dy;}
        o.xMm = x;
        o.yMm = y;
        o.rotationDeg = angle;
        o.elevationMm = elevation;
      };
    }
    final tx = _tx(size);
    setState(() {
      _gestureObjectId = o.id;
      _selectedId = o.id;
      _gestureSnapAngleDeg = null;
      _gestureGrabOffset = start - (tx.origin + Offset(o.xMm, o.yMm) * tx.scale);
      _gestureDirty = false;
    });
    _notifySelection();
  }

  void _objectScaleUpdate(ScaleUpdateDetails d, Size size) {
    // Two fingers always navigate the plan; rotation has its own controls.
    if (d.pointerCount >= 2 || _pinchCamera != null) {
      // Ignore the remaining finger until the pinch ends. Flutter resets
      // its scale and focal point when the pointer count changes.
      if (d.pointerCount < 2 && !_panning) return;
      if (d.pointerCount >= 2 && _panning) {
        _panning = false;
        _pinchCamera = null;
      }
      if (_pinchCamera == null) {
        _cancelObjectDrag();
        _pinchCamera = _camera ?? _fitCamera(size);
        _pinchStartFocal = d.localFocalPoint;
        _pinchStartScale = d.scale;
      }
      final center = size.center(Offset.zero);
      setState(() {
        _camera = _pinchCamera!.transformGesture(
          focalBefore: _pinchStartFocal - center,
          focalAfter: d.localFocalPoint - center,
          scaleFactor: d.scale / math.max(.0001, _pinchStartScale),
        );
      });
      _publishViewport();
      return;
    }
    final o = _objectById(_gestureObjectId);
    if (o == null) return;
    final previousX = o.xMm, previousY = o.yMm;
    final previousAngle = o.rotationDeg;
    final target = _screenToMm(d.localFocalPoint - _gestureGrabOffset, size);
    o.xMm = target.x;
    o.yMm = target.y;
    _gestureSnapAngleDeg = null;
    _snapObjectGuides(o);
    if(o.bundle.isEmpty&&_kitchen(o))_alignKitchenPlane(o);
    if(o.bundle.isNotEmpty){
      final shift=centerOf(o)-Offset(previousX,previousY);
      o..xMm=previousX..yMm=previousY;
      if(transformSet(widget.floor,members(widget.floor,o),(v)=>centerOf(v)+shift)){
        _gestureDirty|=shift.distance>.001;
        setState((){});
      }
      return;
    }
    _snapRadiatorToWall(o);
    _snapCatalogMount(o);
    final mount = o.catalogId.isEmpty
        ? CatalogMount.floor
        : ObjectCatalog.byId(o.catalogId).mount;
    if (SpaceCheckService.intersectsWall(widget.floor, o) &&
        mount != CatalogMount.wall) {
      o.rotationDeg = previousAngle;
      o.xMm = target.x;
      o.yMm = target.y;
      if (SpaceCheckService.intersectsWall(widget.floor, o)) {
        slideToWall(widget.floor, o, previousX, previousY, target.x, target.y);
      }
    }
    _gestureDirty |=
        o.xMm != previousX ||
        o.yMm != previousY ||
        o.rotationDeg != previousAngle;
    setState(() {});
  }

  Future<void> _rotateSelected(double deltaDeg) async {
    final object = _objectById(_selectedId);
    if (object == null) return;
    if(object.pinned)return;
    if(object.bundle.isNotEmpty){
      if(turnSet(widget.floor,object,deltaDeg)){await _commitSet(object);}else{_hint('Группа упирается в стену');}
      return;
    }
    final previous = object.rotationDeg;
    object.rotationDeg = (object.rotationDeg + deltaDeg) % 360;
    if (object.rotationDeg < 0) object.rotationDeg += 360;
    if (SpaceCheckService.intersectsWall(widget.floor, object) &&
        (object.catalogId.isEmpty ||
            ObjectCatalog.byId(object.catalogId).mount != CatalogMount.wall)) {
      object.rotationDeg = previous;
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text('Поворот пересекает стену. Сдвинь объект и повтори.'),
            ),
          );
      }
      return;
    }
    _syncLightingElectricalPoint(object);
    await widget.onChanged();
    if (mounted) setState(() {});
  }

  Future<void> _objectScaleEnd(ScaleEndDetails d) async {
    _restoreDrag = null;
    if (_pinchCamera != null) {
      _panning = false;
      _pinchCamera = null;
      return;
    }
    if (_gestureObjectId == null) return;
    final object = _objectById(_gestureObjectId);
    _fine=false;
    _dragWorld=null;
    _onMagnet=false;
    if (object != null) {
      for(final v in members(widget.floor,object)){_gestureDirty |= _syncLightingElectricalPoint(v);}
    }
    final changed = _gestureDirty;
    if (mounted)
      setState(() {
        _gestureObjectId = null;
        _gestureSnapAngleDeg = null;
        _gestureDirty = false;
      });
    if (changed) await widget.onChanged();
  }

  PlanObject? _near(math.Point<double> p,{bool preferSelected=false}) {
    PlanObject? best;
    var distance = double.infinity;
    for (final o in widget.floor.planObjects.reversed) {
      final dx = o.xMm - p.x, dy = o.yMm - p.y;
      final a = o.rotationDeg * math.pi / 180;
      final localX = dx * math.cos(a) + dy * math.sin(a);
      final localY = -dx * math.sin(a) + dy * math.cos(a);
      final extra = math.max(0.0, math.max(localX.abs()-o.widthMm/2,
          localY.abs()-o.depthMm/2));
      final scale = _viewportSize.isEmpty ? .08 : _tx(_viewportSize).scale;
      final reach = math.min(250.0, (o.id == _selectedId ? 12 : 7)/scale);
      if (extra > reach) continue;
      if (extra == 0 && widget.embedded && !_livePlan && o.widthMm>0 && o.depthMm>0 &&
          !IvoryProjections.instance.contains(o.catalogId,.5-localX/o.widthMm,.5-localY/o.depthMm) &&
          o.id != _selectedId) continue;
      if(preferSelected&&o.id==_selectedId&&extra==0)return o;
      // A carpet beneath a chair should not swallow the chair's touch.
      final dd = (extra > 0 ? 1e9 + extra : 0.0) +
          (o.catalogId=='zm_dec03'?1e8:0.0)+math.sqrt(dx*dx+dy*dy);
      if (dd < distance) {
        distance = dd;
        best = o;
      }
    }
    return best;
  }

  ({double w, double d, double h, double elevation}) _engineeringDefaults(
    PlanObjectType t,
  ) => switch (t) {
    PlanObjectType.ceilingZone => (
      w: 2400,
      d: 1800,
      h: 100,
      elevation: widget.floor.defaultHeightMm - 120,
    ),
    PlanObjectType.waterPoint => (w: 120, d: 120, h: 120, elevation: 550),
    PlanObjectType.drainPoint => (w: 150, d: 150, h: 100, elevation: 100),
    PlanObjectType.radiator => (w: 900, d: 120, h: 600, elevation: 120),
    PlanObjectType.furniture => (w: 1200, d: 600, h: 800, elevation: 0),
    PlanObjectType.sanitary => (w: 700, d: 700, h: 850, elevation: 0),
    PlanObjectType.beam => (
      w: 2000,
      d: 300,
      h: 400,
      elevation: widget.floor.defaultHeightMm - 400,
    ),
    PlanObjectType.column => (
      w: 300,
      d: 300,
      h: widget.floor.defaultHeightMm,
      elevation: 0,
    ),
    PlanObjectType.box => (
      w: 500,
      d: 300,
      h: widget.floor.defaultHeightMm,
      elevation: 0,
    ),
    PlanObjectType.niche => (w: 800, d: 150, h: 1200, elevation: 500),
    PlanObjectType.lighting => (
      w: 500,
      d: 500,
      h: 200,
      elevation: math.max(0.0, widget.floor.defaultHeightMm - 200),
    ),
  };

  Future<void> _tap(TapUpDetails d, Size size) async {
    final tx = _tx(size);
    final p = math.Point<double>(
      (d.localPosition.dx - tx.origin.dx) / tx.scale,
      (d.localPosition.dy - tx.origin.dy) / tx.scale,
    );
    final existing = _near(p);
    if(_picked.isNotEmpty){
      if(existing!=null)_toggleMember(existing);
      return;
    }
    if (existing != null) {
      final repeated = _selectedId == existing.id;
      setState(() => _selectedId = existing.id);
      _notifySelection();
      if (!widget.embedded || repeated) await _edit(existing);
      return;
    }

    // The unified Measure flow adds furniture through its Catalog sheet.
    // Empty taps must not clone the last catalog selection behind the user's
    // back. In embedded mode the canvas is manipulation-only.
    if (widget.embedded) {
      if (_selectedId != null) {
        setState(() => _selectedId = null);
        _notifySelection();
      }
      return;
    }

    late PlanObject o;
    if (_source == _AddSource.catalog) {
      final item = ObjectCatalog.byId(_catalogId);
      o = PlanObject(
        id: _id(),
        type: item.type,
        xMm: (p.x / 10).round() * 10.0,
        yMm: (p.y / 10).round() * 10.0,
        widthMm: item.widthMm,
        depthMm: item.depthMm,
        heightMm: item.heightMm,
        elevationMm: item.elevationMm,
        label: item.name,
        layer: _layer,
        catalogId: item.id,
      );
    } else {
      final def = _engineeringDefaults(_engineeringType);
      o = PlanObject(
        id: _id(),
        type: _engineeringType,
        xMm: (p.x / 10).round() * 10.0,
        yMm: (p.y / 10).round() * 10.0,
        widthMm: def.w,
        depthMm: def.d,
        heightMm: def.h,
        elevationMm: def.elevation,
        layer: _layer,
      );
    }
    _snapObjectGuides(o);
    _alignKitchenPlane(o);
    _snapRadiatorToWall(o);
    _snapCatalogMount(o);
    if (SpaceCheckService.intersectsWall(widget.floor, o) &&
        ObjectCatalog.byId(o.catalogId).mount != CatalogMount.wall) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Предмет пересекает стену. Выбери свободное место.'),
        ),
      );
      return;
    }
    widget.floor.planObjects.add(o);
    _syncLightingElectricalPoint(o);
    await widget.onChanged();
    if (mounted) setState(() {});
  }

  Future<void> _edit(PlanObject o) async {
    if(_collapsedId!=null)setState(()=>_collapsedId=null);
    final width = TextEditingController(text: o.widthMm.round().toString());
    final depth = TextEditingController(text: o.depthMm.round().toString());
    final height = TextEditingController(text: o.heightMm.round().toString());
    final elevation = TextEditingController(
      text: o.elevationMm.round().toString(),
    );
    final rotation = TextEditingController(
      text: o.rotationDeg.round().toString(),
    );
    final slope = TextEditingController(text: o.slopePct.toStringAsFixed(1));
    final label = TextEditingController(text: o.label);
    var layer = o.layer;
    var finish=o.finish,topFinish=o.topFinish,baseFinish=o.baseFinish;
    var zone=0;
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setModal) => Padding(
          padding: EdgeInsets.fromLTRB(
            18,
            0,
            18,
            18 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children:[Expanded(child:Text(
                  o.catalogId.isEmpty
                      ? o.type.label
                      : ObjectCatalog.byId(o.catalogId).name,
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800),
                )),if(widget.viewportActive)IconButton(icon:const Icon(Icons.horizontal_rule),tooltip:'Свернуть с сохранением',
                  onPressed:()=>Navigator.pop(context,o.pinned?'fold':'keep'))]),
                const SizedBox(height: 10),
                ElementAttachments(widget.floor,'object:${o.id}',
                  o.label.isEmpty?o.type.label:o.label, widget.onChanged),
                Wrap(spacing:6,children:[
                  ActionChip(avatar:Icon(o.pinned?Icons.lock_open:Icons.lock_outline),label:Text(o.pinned?'Открепить':'Закрепить'),
                    onPressed:(){Navigator.pop(context);_pin(o);}),
                  if(!o.pinned)ActionChip(avatar:const Icon(Icons.group_work_outlined),label:const Text('Группа'),
                    onPressed:(){Navigator.pop(context);_editGroup(o);}),
                ]),
                if(!o.pinned)Wrap(spacing:6,children:[
                  for(final g in clearances(widget.floor,o)) ActionChip(
                    avatar:Transform.rotate(angle:(-g.normal).direction,child:const Icon(Icons.arrow_forward,size:16)),
                    label:Text('${g.mm.round()} мм'),onPressed:(){Navigator.pop(context);_distance(o,g);}),
                ]),
                if(!o.pinned)...[
                  if(o.type==PlanObjectType.furniture)...[
                    if(o.bundle.isEmpty&&{'Кухня','Хранение'}.contains(ObjectCatalog.byId(o.catalogId).group)&&ObjectCatalog.byId(o.catalogId).mount==CatalogMount.floor)
                      OutlinedButton.icon(icon:const Icon(Icons.view_column_outlined),label:const Text('Собрать ряд'),
                        onPressed:()=>Navigator.pop(context,'row')),
                    OutlinedButton.icon(icon:const Icon(Icons.swap_horiz),label:const Text('Заменить модель'),
                      onPressed:()=>Navigator.pop(context,'replace')),
                    Wrap(spacing:6,children:[for(final z in ['Корпус','Верх','Основание'].indexed)
                      ChoiceChip(label:Text(z.$2),selected:zone==z.$1,onSelected:(_)=>setModal(()=>zone=z.$1))]),
                    Wrap(spacing:6,children:[for(final f in {'':zone==1?'Как корпус':'Оригинал','oak':'Дуб','linen':'Лён','slate':'Графит'}.entries)
                      ChoiceChip(label:Text(f.value),selected:[finish,topFinish,baseFinish][zone]==f.key,onSelected:(_)=>setModal((){
                        if(zone==0){finish=f.key;}else if(zone==1){topFinish=f.key;}else{baseFinish=f.key;}
                      }))]),
                  ],
                TextField(
                  controller: label,
                  decoration: const InputDecoration(labelText: 'Подпись'),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: width,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Ширина',
                          suffixText: 'мм',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: depth,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Глубина',
                          suffixText: 'мм',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: height,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Высота',
                          suffixText: 'мм',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: elevation,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Отметка низа',
                          suffixText: 'мм',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: rotation,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                          signed: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Поворот',
                          suffixText: '°',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: slope,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                          signed: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Уклон',
                          suffixText: '%',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<ProjectLayer>(
                  value: layer,
                  decoration: const InputDecoration(labelText: 'Слой проекта'),
                  items: ProjectLayer.values
                      .map(
                        (e) => DropdownMenuItem(value: e, child: Text(e.label)),
                      )
                      .toList(),
                  onChanged: (v) => setModal(() => layer = v ?? layer),
                ),
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: () => Navigator.pop(context, 'save'),
                  child: const Text('Сохранить'),
                ),
                if(widget.fanCommand==null)TextButton(
                  onPressed: () => Navigator.pop(context, 'delete'),
                  style: TextButton.styleFrom(foregroundColor: Colors.red),
                  child: const Text('Удалить'),
                ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    if(result=='row'&&mounted){await _assemble(o);return;}
    if(result=='replace'&&mounted){
      final item=await Navigator.push<ObjectCatalogItem>(context,MaterialPageRoute(builder:(ctx)=>MasterEquipmentScreen(
        projectTitle:'Замена модели',onAdd:(v){
          if(v.type!=o.type||v.mount!=CatalogMount.floor){
            ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content:Text('Выбери напольную мебель')));
          }else{Navigator.pop(ctx,v);}
        })));
      if(item==null||!mounted)return;
      final proposal=PlanObject.fromJson(o.toJson())..widthMm=item.widthMm..depthMm=item.depthMm..heightMm=item.heightMm..catalogId=item.id;
      if(SpaceCheckService.intersectsWall(widget.floor,proposal)){_hint('Модель не помещается у стены');return;}
      o..catalogId=item.id..label=item.name..widthMm=item.widthMm..depthMm=item.depthMm..heightMm=item.heightMm;
      await _commitSet(o);return;
    }
    if(result=='fold'){setState(()=>_collapsedId=o.id);return;}
    if (result == 'delete') {
      _removeLightingElectricalPoint(o);
      widget.floor.planObjects.removeWhere((e) => e.id == o.id);
    } else if (result == 'save'||result=='keep') {
      final proposed=PlanObject.fromJson(o.toJson());
      double val(TextEditingController c)=>double.tryParse(c.text.replaceAll(',','.'))??double.nan;
      proposed..widthMm=val(width)..heightMm=val(height)..depthMm=val(depth)..rotationDeg=val(rotation)..elevationMm=val(elevation);
      if([proposed.widthMm,proposed.heightMm,proposed.depthMm].any((v)=>!v.isFinite||v<=0)||
         !proposed.rotationDeg.isFinite||!proposed.elevationMm.isFinite||!val(slope).isFinite||
         SpaceCheckService.intersectsWall(widget.floor,proposed)&&!SpaceCheckService.intersectsWall(widget.floor,o)){
        _hint('Проверь размеры и пересечения со стеной');return;
      }
      o..finish=finish..topFinish=topFinish..baseFinish=baseFinish;
      o.label = label.text.trim();
      o.widthMm = double.tryParse(width.text.replaceAll(',', '.')) ?? o.widthMm;
      o.depthMm = double.tryParse(depth.text.replaceAll(',', '.')) ?? o.depthMm;
      o.heightMm =
          double.tryParse(height.text.replaceAll(',', '.')) ?? o.heightMm;
      o.elevationMm =
          double.tryParse(elevation.text.replaceAll(',', '.')) ?? o.elevationMm;
      o.rotationDeg =
          double.tryParse(rotation.text.replaceAll(',', '.')) ?? o.rotationDeg;
      o.slopePct =
          double.tryParse(slope.text.replaceAll(',', '.')) ?? o.slopePct;
      o.layer = layer;
      _snapCatalogMount(o);
      _syncLightingElectricalPoint(o);
    } else {
      return;
    }
    await widget.onChanged();
    if (mounted) {
      setState(() {
        _selectedId=result=='keep'?o.id:null;
        _collapsedId=_selectedId;
      });
      _notifySelection();
    }
  }

  List<PlanObjectType> get _engineeringTypes => const [
    PlanObjectType.waterPoint,
    PlanObjectType.drainPoint,
    PlanObjectType.beam,
    PlanObjectType.column,
    PlanObjectType.box,
    PlanObjectType.niche,
  ];

  Widget _modelPreview(ObjectCatalogItem item, double size) {
    final preview = FloorPlan(
      id: 'preview',
      name: 'preview',
      planObjects: [
        PlanObject(
          id: item.id,
          type: item.type,
          xMm: 0,
          yMm: 0,
          widthMm: item.widthMm,
          depthMm: item.depthMm,
          heightMm: item.heightMm,
          catalogId: item.id,
        ),
      ],
    );
    final scale = math.min(
      (size - 12) / item.widthMm,
      (size - 12) / item.depthMm,
    );
    final fallback = ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: _PlanningPainter(
            floor: preview,
            scale: scale,
            origin: Offset(size / 2, size / 2),
            darkPreview: true,
          ),
        ),
      ),
    );
    // Curated +130 objects must be identical in the catalogue and CAD canvas.
    // The separate 3D-camera thumbnail uses a different look and angle.
    if (ImportedTopViewAssets.hasNeutralTopView(item.id) ||
        ImportedTopViewAssets.curated131Rects.containsKey(item.id) ||
        ImportedTopViewAssets.approvedRects.containsKey(item.id)) {
      return fallback;
    }
    return ZamerModelThumbnail(
      catalogId: item.id,
      size: size,
      fallback: fallback,
    );
  }

  Future<void> _chooseModel() async {
    var group = _group;
    var query = '';
    var showcase = true;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: ZamerColors.background,
      showDragHandle: true,
      builder: (sheetContext) => FractionallySizedBox(
        heightFactor: .94,
        child: StatefulBuilder(
          builder: (context, refresh) {
            final normalizedQuery = query.trim().toLowerCase();
            final sourceItems = normalizedQuery.isEmpty
                ? ObjectCatalog.inGroup(group)
                : ObjectCatalog.placeable;
            final items = sourceItems
                .where(
                  (item) =>
                      normalizedQuery.isEmpty ||
                      item.id.contains(normalizedQuery) ||
                      item.name.toLowerCase().contains(normalizedQuery) ||
                      item.group.toLowerCase().contains(normalizedQuery) ||
                      item.mountLabel.toLowerCase().contains(normalizedQuery),
                )
                .toList(growable: false);

            void choose(ObjectCatalogItem item) {
              setState(() {
                _group = item.group;
                _catalogId = item.id;
              });
              Navigator.pop(sheetContext);
            }

            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: Column(
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Оснащение',
                            style: TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        SegmentedButton<bool>(
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(
                              value: true,
                              icon: Icon(Icons.grid_view_outlined),
                              label: Text('Витрина'),
                            ),
                            ButtonSegment(
                              value: false,
                              icon: Icon(Icons.view_list_outlined),
                              label: Text('Список'),
                            ),
                          ],
                          selected: {showcase},
                          onSelectionChanged: (value) =>
                              refresh(() => showcase = value.first),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Поиск мебели, сантехники, техники…',
                      ),
                      onChanged: (value) => refresh(() => query = value),
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: showcase
                          ? Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SizedBox(
                                  width: 88,
                                  child: ListView.separated(
                                    itemCount: ObjectCatalog.groups.length,
                                    separatorBuilder: (_, __) =>
                                        const SizedBox(height: 4),
                                    itemBuilder: (context, index) {
                                      final candidate =
                                          ObjectCatalog.groups[index];
                                      final selected = candidate == group;
                                      return Material(
                                        color: selected
                                            ? ZamerColors.accent.withValues(
                                                alpha: .12,
                                              )
                                            : Colors.transparent,
                                        borderRadius: BorderRadius.circular(
                                          ZamerRadius.md,
                                        ),
                                        child: InkWell(
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          onTap: () => refresh(() {
                                            group = candidate;
                                            query = '';
                                          }),
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 11,
                                            ),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  candidate,
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: selected
                                                        ? FontWeight.w800
                                                        : FontWeight.w500,
                                                    color: selected
                                                        ? const Color(
                                                            0xFFF1C79E,
                                                          )
                                                        : Colors.white70,
                                                  ),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  '${ObjectCatalog.inGroup(candidate).length} моделей',
                                                  style: TextStyle(
                                                    fontSize: 9,
                                                    color: selected
                                                        ? const Color(
                                                            0xFFF1C79E,
                                                          ).withValues(
                                                            alpha: .75,
                                                          )
                                                        : Colors.white38,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                                const VerticalDivider(width: 14),
                                Expanded(
                                  child: items.isEmpty
                                      ? const Center(
                                          child: Text('Ничего не найдено'),
                                        )
                                      : GridView.builder(
                                          itemCount: items.length,
                                          gridDelegate:
                                              const SliverGridDelegateWithFixedCrossAxisCount(
                                                crossAxisCount: 2,
                                                mainAxisSpacing: 8,
                                                crossAxisSpacing: 8,
                                                childAspectRatio: .72,
                                              ),
                                          itemBuilder: (context, index) {
                                            final item = items[index];
                                            final selected =
                                                item.id == _catalogId;
                                            return InkWell(
                                              borderRadius:
                                                  BorderRadius.circular(
                                                    ZamerRadius.lg,
                                                  ),
                                              onTap: () => choose(item),
                                              child: Container(
                                                padding: const EdgeInsets.all(
                                                  9,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: const Color(
                                                    0xFF172125,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        ZamerRadius.lg,
                                                      ),
                                                  border: Border.all(
                                                    color: selected
                                                        ? const Color(
                                                            0xFFF1C79E,
                                                          )
                                                        : const Color(
                                                            0xFF29373B,
                                                          ),
                                                    width: selected ? 1.5 : 1,
                                                  ),
                                                ),
                                                child: Column(
                                                  children: [
                                                    Expanded(
                                                      child: Center(
                                                        child: _modelPreview(
                                                          item,
                                                          118,
                                                        ),
                                                      ),
                                                    ),
                                                    const SizedBox(height: 6),
                                                    Text(
                                                      item.name,
                                                      textAlign:
                                                          TextAlign.center,
                                                      maxLines: 2,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: const TextStyle(
                                                        fontWeight:
                                                            FontWeight.w700,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 3),
                                                    Text(
                                                      item.group,
                                                      textAlign:
                                                          TextAlign.center,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: const TextStyle(
                                                        fontSize: 9,
                                                        color: Color(
                                                          0xFFB8A28F,
                                                        ),
                                                        fontWeight:
                                                            FontWeight.w600,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 2),
                                                    Text(
                                                      '${item.widthMm.round()} × '
                                                      '${item.depthMm.round()} × '
                                                      '${item.heightMm.round()} мм',
                                                      textAlign:
                                                          TextAlign.center,
                                                      style: const TextStyle(
                                                        fontSize: 10,
                                                        color: Colors.white54,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 5),
                                                    Container(
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 7,
                                                            vertical: 3,
                                                          ),
                                                      decoration: BoxDecoration(
                                                        color: const Color(
                                                          0xFF233036,
                                                        ),
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              20,
                                                            ),
                                                      ),
                                                      child: Text(
                                                        item.mountLabel,
                                                        style: const TextStyle(
                                                          fontSize: 9,
                                                          color: Color(
                                                            0xFF9DE6C8,
                                                          ),
                                                          fontWeight:
                                                              FontWeight.w600,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                ),
                              ],
                            )
                          : ListView.separated(
                              itemCount: items.length,
                              separatorBuilder: (_, __) =>
                                  const Divider(height: 1),
                              itemBuilder: (context, index) {
                                final item = items[index];
                                return ListTile(
                                  leading: _modelPreview(item, 54),
                                  title: Text(item.name),
                                  subtitle: Text(
                                    '${item.widthMm.round()} × '
                                    '${item.depthMm.round()} × '
                                    '${item.heightMm.round()} мм • ${item.mountLabel}',
                                  ),
                                  trailing: const Icon(
                                    Icons.add_circle_outline,
                                  ),
                                  onTap: () => choose(item),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _viewportButton(IconData icon, VoidCallback onTap) => Material(
    color: const Color(0xF00D2028),
    borderRadius: BorderRadius.circular(9),
    child: IconButton(
      icon: Icon(icon, size: 18),
      onPressed: onTap,
      constraints: const BoxConstraints.tightFor(width: 36, height: 36),
      padding: EdgeInsets.zero,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final groupItems = ObjectCatalog.inGroup(_group);
    // Only the active, idle canvas needs a complete pairwise collision pass.
    final idle=!_sizing&&_gestureObjectId==null&&_gestureSnapAngleDeg==null&&_pinchCamera==null;
    if(widget.viewportActive&&idle)_issues=SpaceCheckService.inspect(widget.floor);
    final spaceIssues=idle?_issues:const <SpaceIssue>[];
    if (!groupItems.any((e) => e.id == _catalogId) && groupItems.isNotEmpty)
      _catalogId = groupItems.first.id;
    return BackStep(BackLevel.selection,action:widget.embedded&&widget.viewportActive&&
        (_picked.isNotEmpty||_selectedId!=null)?(){
      if(_nudgeId!=null&&_nudgeId==_selectedId){setState(()=>_nudgeId=null);return;}
      _cancelHold();
      _cancelObjectDrag();
      setState((){_picked.clear();_selectedId=null;_collapsedId=null;});
      _notifySelection();
    }:null,child:Column(
      children: [
        if (!widget.embedded)
          Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ZMasterPageHeader(
                icon: Icons.chair_alt_outlined,
                title: 'Оснащение',
                subtitle: 'Выбери объект и размести его касанием по плану',
                trailing: IconButton.filledTonal(
                  tooltip: 'Открыть каталог',
                  onPressed: _source == _AddSource.catalog
                      ? _chooseModel
                      : null,
                  icon: const Icon(Icons.grid_view_rounded),
                ),
              ),
              const SizedBox(height: 9),
              SegmentedButton<_AddSource>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: _AddSource.catalog,
                    icon: Icon(Icons.chair_alt_outlined),
                    label: Text('Каталог'),
                  ),
                  ButtonSegment(
                    value: _AddSource.engineering,
                    icon: Icon(Icons.engineering_outlined),
                    label: Text('Инженерия'),
                  ),
                ],
                selected: {_source},
                onSelectionChanged: (value) =>
                    setState(() => _source = value.first),
              ),
              const SizedBox(height: 9),
              if (_source == _AddSource.catalog)
                ZPanel(
                  padding: const EdgeInsets.all(ZamerSpace.sm),
                  color: ZamerColors.surfaceLow,
                  child: Row(
                    children: [
                      _modelPreview(ObjectCatalog.byId(_catalogId), 82),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              ObjectCatalog.byId(_catalogId).name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${ObjectCatalog.byId(_catalogId).widthMm.round()} × '
                              '${ObjectCatalog.byId(_catalogId).depthMm.round()} × '
                              '${ObjectCatalog.byId(_catalogId).heightMm.round()} мм',
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFFB3BDC1),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                _EquipmentChip(label: _group),
                                _EquipmentChip(
                                  label: ObjectCatalog.byId(_catalogId)
                                      .mountLabel,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        tooltip: 'Сменить модель',
                        onPressed: _chooseModel,
                        icon: const Icon(Icons.chevron_right_rounded),
                      ),
                    ],
                  ),
                )
              else
                DropdownButtonFormField<PlanObjectType>(
                  value: _engineeringType,
                  decoration: const InputDecoration(
                    labelText: 'Инженерный / конструктивный элемент',
                  ),
                  items: _engineeringTypes
                      .map(
                        (item) => DropdownMenuItem(
                          value: item,
                          child: Text(item.label),
                        ),
                      )
                      .toList(),
                  onChanged: (value) => setState(
                    () => _engineeringType = value ?? _engineeringType,
                  ),
                ),
              const SizedBox(height: 8),
              DropdownButtonFormField<ProjectLayer>(
                value: _layer,
                decoration: const InputDecoration(labelText: 'Слой проекта'),
                items: ProjectLayer.values
                    .map(
                      (item) => DropdownMenuItem(
                        value: item,
                        child: Text(item.label),
                      ),
                    )
                    .toList(),
                onChanged: (value) => setState(() => _layer = value ?? _layer),
              ),
            ],
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, c) {
              final size = Size(c.maxWidth, c.maxHeight);
              _viewportSize = size;
              final camera = _camera ?? _fitCamera(size);
              final tx = _ObjTx(
                origin: camera.worldToScreen(Offset.zero, size),
                scale: camera.pixelsPerMm,
              );
              final dragging = _objectById(_gestureObjectId);
              final canProject = widget.embedded && widget.viewportActive &&
                  widget.floor.walls.isNotEmpty && !size.isEmpty && camera.valid;
              Widget drawPlan(bool projected) => CustomPaint(
                key: ValueKey(projected ? 'objects-overlay' : 'objects-cad'),
                painter: _PlanningPainter(
                  floor: widget.floor,
                  scale: tx.scale,
                  origin: tx.origin,
                  selectedId: _selectedId,
                  snapAngleDeg: _gestureSnapAngleDeg,
                  collisionIssues: spaceIssues,
                  projectionOverlay: projected,
                  blueprint:widget.embedded&&!_livePlan,
                ),
                child: const SizedBox.expand(),
              );

              return Stack(children: [
                // Hard clip the 2D raster to its actual viewport. Drawing
                // operations at high zoom must never paint over the parent
                // mode/task header above this workspace.
                Positioned.fill(child: ClipRect(child: Listener(
                  onPointerDown: _pointerDown,
                  onPointerUp: (e) => _contacts.remove(e.pointer),
                  onPointerCancel: (e) {
                    _contacts.remove(e.pointer);
                    _cancelHold();
                    _cancelObjectDrag();
                  },
                  child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  key: const ValueKey('planning-objects-canvas'),
                  onLongPressStart:widget.embedded?(d)=>_holdStart(d,size):null,
                  onLongPressMoveUpdate:widget.embedded?(d)=>_holdMove(d,size):null,
                  onLongPressEnd:widget.embedded?_holdEnd:null,
                  onLongPressCancel:widget.embedded?_cancelHold:null,
                  onTapUp: (d) => _tap(d, size),
                  onScaleStart: (d) => _objectScaleStart(d, size),
                  onScaleUpdate: (d) => _objectScaleUpdate(d, size),
                  onScaleEnd: _objectScaleEnd,
                  child: canProject && _livePlan
                      ? ZamerGpuViewport(
                          key: const ValueKey('furniture-top-plan'),
                          floor: widget.floor, rotation: 0, tilt: 1.42, zoom: 1,
                          cutaway: false, pan: Offset.zero, walkMode: false,
                          walkX: 0, walkY: 0, performanceMode: true,
                          topPlanViewport: camera, topPlanHeightPx: size.height,
                          planBackdrop: true,
                          deferPlanUpdates: dragging != null &&
                              !ZamerSceneFingerprint.movable(dragging),
                          planForeground: drawPlan,
                        )
                      : drawPlan(false),
                )))),
                if(widget.embedded&&_picked.isNotEmpty)..._multiUi(size),
                if(widget.embedded&&(_held!=null||dragging!=null))
                  _movementReadout(dragging),
                if(widget.embedded&&_picked.isEmpty&&dragging==null&&_held==null&&_objectById(_selectedId)!=null)
                  ..._handles(size,_objectById(_selectedId)!),
                if(idle&&_held==null&&_picked.isEmpty&&_nudgeId!=null&&_nudgeId==_selectedId)
                  if(_objectById(_nudgeId) case final target?)_stepBar(target),
                if(_collapsedId!=null&&_collapsedId==_selectedId)
                  if(_objectById(_collapsedId) case final item?)
                    Positioned(left:10,top:62,child:InputChip(avatar:const Icon(Icons.tune,size:18),
                      label:Text('${item.widthMm.round()} × ${item.depthMm.round()} мм'),
                      onPressed:()=>_edit(item),onDeleted:()=>setState(()=>_collapsedId=null))),
                // Standalone canvases have no shared fan.
                if(widget.fanCommand==null)Positioned(
                  left: widget.embedded ? 8 : null,
                  right: widget.embedded ? null : 9,
                  bottom: 10,
                  child: Row(children: [
                  _viewportButton(Icons.remove_rounded,
                    () => _changeViewportZoom(1 / 1.2)),
                  const SizedBox(width: 5),
                  _viewportButton(Icons.add_rounded,
                    () => _changeViewportZoom(1.2)),
                  const SizedBox(width: 5),
                  _viewportButton(Icons.center_focus_strong_rounded,
                    _resetViewport),
                  if (canProject) ...[
                    const SizedBox(width: 5),
                    Tooltip(
                      message: _livePlan ? 'Перейти в CAD' : 'Показать вид сверху',
                      child: _viewportButton(
                        _livePlan ? Icons.view_in_ar : Icons.view_in_ar_outlined,
                        _togglePlan,
                      ),
                    ),
                  ],
                ])),
                if (widget.fanCommand == null)
                  if (_objectById(_selectedId) case final selected?)
                  Positioned(
                    // Follow the selected furniture, not a fixed footer.
                    left: (tx.origin.dx + selected.xMm * tx.scale - 95)
                      .clamp(8.0, math.max(8.0, size.width - 206))
                      .toDouble(),
                    top: (tx.origin.dy + selected.yMm * tx.scale +
                      selected.depthMm * tx.scale / 2 + 14 + 55 < size.height
                      ? tx.origin.dy + selected.yMm * tx.scale +
                          selected.depthMm * tx.scale / 2 + 14
                      : tx.origin.dy + selected.yMm * tx.scale -
                          selected.depthMm * tx.scale / 2 - 52)
                      .clamp(54.0, math.max(54.0, size.height - 56))
                      .toDouble(),
                    width: math.max(110.0, math.min(195.0, size.width - 16)),
                    child: Material(
                      key: const ValueKey('floating-object-inspector'),
                      color: const Color(0xF00D2028),
                      elevation: 7,
                      borderRadius: BorderRadius.circular(11),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 4),
                        child: Row(children: [
                          Expanded(child: InkWell(
                            key: const ValueKey('object-exact-dimensions'),
                            borderRadius: BorderRadius.circular(7),
                            onTap: () => _edit(selected),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    selected.label.trim().isEmpty
                                      ? selected.type.label : selected.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11, fontWeight: FontWeight.w700)),
                                  const SizedBox(height: 3),
                                  Text(
                                    '${selected.widthMm.round()} × '
                                    '${selected.depthMm.round()} мм',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: ZamerColors.accent, fontSize: 9.5)),
                                ],
                              ),
                            ),
                          )),
                          if (widget.fanCommand == null) ...[
                            IconButton(
                              tooltip: 'Повернуть −15°',
                              constraints: const BoxConstraints.tightFor(
                                width: 33, height: 35),
                              padding: EdgeInsets.zero,
                              onPressed: () => _rotateSelected(-15),
                              icon: const Icon(Icons.rotate_left_rounded, size: 19)),
                            IconButton(
                              tooltip: 'Повернуть +15°',
                              constraints: const BoxConstraints.tightFor(
                                width: 33, height: 35),
                              padding: EdgeInsets.zero,
                              onPressed: () => _rotateSelected(15),
                              icon: const Icon(Icons.rotate_right_rounded, size: 19)),
                          ],
                        ]),
                      ),
                    ),
                  ),
                if (spaceIssues.isNotEmpty && widget.fanCommand!=null)
                  Positioned(left:60,top:8,child:IgnorePointer(child:DecoratedBox(
                    decoration:BoxDecoration(color:const Color(0xeb492b27),borderRadius:BorderRadius.circular(9)),
                    child:Padding(padding:const EdgeInsets.symmetric(horizontal:10,vertical:6),
                      child:Text('Коллизии: ${spaceIssues.length}',style:const TextStyle(color:Colors.white,fontSize:11)))))),
                if (spaceIssues.isNotEmpty && widget.fanCommand==null)
                  Positioned(
                    left: 8, top: 8,
                    width: math.min(155.0, size.width - 16),
                    child: Padding(
            padding: EdgeInsets.zero,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 34),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                backgroundColor: const Color(0xFF351C25),
                foregroundColor: const Color(0xFFFF8793),
                side: const BorderSide(color: Color(0xFFA64D61)),
                textStyle: const TextStyle(fontSize: 11),
              ),
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                showDragHandle: true,
                builder: (context) => SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        Text(
                          'Коллизии и проходы',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 12),
                        if (spaceIssues.isEmpty)
                          const Text(
                            'Пересечений объектов и перекрытых дверных проходов не найдено.',
                          ),
                        for (final issue in spaceIssues)
                          ListTile(
                            leading: const Icon(Icons.warning_amber_outlined),
                            title: Text(issue.description),
                            trailing: const Icon(Icons.center_focus_strong),
                            subtitle: const Text('Показать на плане'),
                            onTap: () {
                              Navigator.pop(context);
                              _focusIssue(issue);
                            },
                          ),
                        const SizedBox(height: 10),
                        const Text(
                          'Для дверей проверяется зона глубиной 600 мм с каждой стороны. Сложные маршруты прохода требуют отдельной проверки.',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              icon: Icon(
                spaceIssues.isEmpty
                    ? Icons.check_circle_outline
                    : Icons.warning_amber_outlined,
              ),
              label: Text('Коллизии: ${spaceIssues.length}'),
            ),
          ),
                  ),
              ]);
            },
          ),
        ),

      ],
    ));
  }
}

class _EquipmentChip extends StatelessWidget {
  const _EquipmentChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      decoration: BoxDecoration(
        color: ZamerColors.background,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: ZamerColors.outline),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 9.5,
          color: Color(0xFFC7CFD2),
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// CAD draws the whole plan until the projected scene is current. The
/// selection, collision outlines and alignment guides remain interactive.
class _PlanningPainter extends CustomPainter {
  _PlanningPainter({
    required this.floor,
    required this.scale,
    required this.origin,
    this.selectedId,
    this.snapAngleDeg,
    this.darkPreview = false,
    this.projectionOverlay = false,
    this.blueprint=false,
    this.collisionIssues = const <SpaceIssue>[],
  }) : super(repaint: blueprint?IvoryProjections.instance:ImportedTopViewAssets.instance);

  final FloorPlan floor;
  final double scale;
  final Offset origin;
  final String? selectedId;
  final double? snapAngleDeg;
  final bool darkPreview;
  final bool projectionOverlay;
  final bool blueprint;
  final List<SpaceIssue> collisionIssues;

  Path _objectFootprint(PlanObject object) {
    final cx = origin.dx + object.xMm * scale;
    final cy = origin.dy + object.yMm * scale;
    final w = object.widthMm * scale / 2;
    final h = object.depthMm * scale / 2;
    final angle = object.rotationDeg * math.pi / 180;
    final cosAngle = math.cos(angle);
    final sinAngle = math.sin(angle);
    final corners = <Offset>[
      Offset(-w, -h), Offset(w, -h),
      Offset(w, h), Offset(-w, h),
    ].map((p) => Offset(
      cx + p.dx * cosAngle - p.dy * sinAngle,
      cy + p.dx * sinAngle + p.dy * cosAngle,
    )).toList(growable: false);
    return Path()
      ..moveTo(corners[0].dx, corners[0].dy)
      ..lineTo(corners[1].dx, corners[1].dy)
      ..lineTo(corners[2].dx, corners[2].dy)
      ..lineTo(corners[3].dx, corners[3].dy)
      ..close();
  }

  Path? _wallFootprint(PlanWall wall) {
    final a = floor.nodeById(wall.startNodeId);
    final b = floor.nodeById(wall.endNodeId);
    if (a == null || b == null) return null;
    final dx = b.xMm - a.xMm;
    final dy = b.yMm - a.yMm;
    final length = math.sqrt(dx * dx + dy * dy);
    if (length < 1) return null;
    final normalX = -dy * wall.thicknessMm / (2 * length);
    final normalY = dx * wall.thicknessMm / (2 * length);
    Offset point(double x, double y) =>
      origin + Offset(x * scale, y * scale);
    final points = <Offset>[
      point(a.xMm + normalX, a.yMm + normalY),
      point(b.xMm + normalX, b.yMm + normalY),
      point(b.xMm - normalX, b.yMm - normalY),
      point(a.xMm - normalX, a.yMm - normalY),
    ];
    return Path()
      ..moveTo(points[0].dx, points[0].dy)
      ..lineTo(points[1].dx, points[1].dy)
      ..lineTo(points[2].dx, points[2].dy)
      ..lineTo(points[3].dx, points[3].dy)
      ..close();
  }

  void _drawCollisionContours(Canvas canvas) {
    if (collisionIssues.isEmpty) return;
    final byId = <String, PlanObject>{
      for (final object in floor.planObjects) object.id: object,
    };
    final critical = <String>{};
    final doorClearances = <String>{};
    final overlapPaint = Paint()
      ..color = const Color(0xFFFF435B).withValues(alpha: .40);
    for (final issue in collisionIssues) {
      if (issue.kind == SpaceIssueKind.doorClearance) {
        doorClearances.addAll(issue.objectIds);
      } else {
        critical.addAll(issue.objectIds);
      }
      // True polygon intersection, not a red bounding box or a guessed
      // warning coordinate. This area remains bound to real CAD geometry.
      if (issue.kind == SpaceIssueKind.objectObject &&
          issue.objectIds.length == 2) {
        final a = byId[issue.objectIds[0]];
        final b = byId[issue.objectIds[1]];
        if (a == null || b == null) continue;
        try {
          // Render ONLY the footprint where the colliding pieces share a
          // vertical height. A chair's low seat under a raised table must
          // not get the same red fill as a collision with its high backrest.
          Path projectVolume(List<math.Point<double>> corners) {
            final ordered = [corners[0], corners[2],
                             corners[3], corners[1]];
            final start = ordered.first;
            final path = Path()..moveTo(
              origin.dx + start.x * scale, origin.dy + start.y * scale);
            for (final p in ordered.skip(1)) {
              path.lineTo(origin.dx + p.x * scale,
                          origin.dy + p.y * scale);
            }
            return path..close();
          }
          for (final (volumeA, volumeB) in
              SpaceCheckService.overlappingVolumePairs(a, b)) {
            final crossing = Path.combine(
              PathOperation.intersect,
              projectVolume(volumeA), projectVolume(volumeB));
            canvas.drawPath(crossing, overlapPaint);
          }
        } catch (_) { /* An invalid imported polygon must not crash CAD. */ }
      }
      if (issue.kind == SpaceIssueKind.objectWall &&
          issue.objectIds.isNotEmpty) {
        final object = byId[issue.objectIds.first];
        if (object == null) continue;
        final objectPath = _objectFootprint(object);
        for (final wall in floor.walls) {
          if (wall.demolition || wall.projectLayer == ProjectLayer.demolition) {
            continue;
          }
          final wallPath = _wallFootprint(wall);
          if (wallPath == null ||
              !objectPath.getBounds().overlaps(wallPath.getBounds())) continue;
          try {
            canvas.drawPath(
              Path.combine(PathOperation.intersect, objectPath, wallPath),
              overlapPaint);
          } catch (_) { /* Imported wall curves may be incomplete. */ }
        }
      }
    }
    for (final entry in <(Set<String>, Color)>[
      (critical, const Color(0xFFFF435B)),
      (doorClearances.difference(critical), const Color(0xFFF6B35B)),
    ]) {
      for (final id in entry.$1) {
        final object = byId[id];
        if (object == null) continue;
        final path = _objectFootprint(object);
        canvas.drawPath(path, Paint()
          ..color = entry.$2.withValues(alpha: .30)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5));
        canvas.drawPath(path, Paint()
          ..color = entry.$2
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4);
        final bounds = path.getBounds();
        final mark = Offset(bounds.right, bounds.top);
        canvas.drawCircle(mark, 9, Paint()
          ..color = const Color(0xFF101820));
        canvas.drawCircle(mark, 7.5, Paint()..color = entry.$2);
        final text = TextPainter(
          text: const TextSpan(text: '!',
            style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800,
              color: Colors.white)),
          textDirection: TextDirection.ltr,
        )..layout();
        text.paint(canvas, mark - Offset(text.width / 2, text.height / 2));
      }
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    CadPlanPainter(
      floor: floor,
      mmToPx: scale,
      origin: origin,
      showGrid: !darkPreview,
      blueprint:blueprint,
      projectionOverlay: projectionOverlay,
      // Furniture editing should not re-enable exterior dimension chains.
      showDimensions: false,
    ).paint(canvas, size);

    _drawCollisionContours(canvas);
    if (selectedId == null) return;
    PlanObject? selected;
    for (final object in floor.planObjects) {
      if (object.id == selectedId) {
        selected = object;
        break;
      }
    }
    if (selected == null) return;

    final center = origin + Offset(selected.xMm * scale, selected.yMm * scale);
    final width = math.max(1.0, selected.widthMm * scale);
    final depth = math.max(1.0, selected.depthMm * scale);

    if (snapAngleDeg != null) {
      final guide = Paint()
        ..color = const Color(0xFF18A979).withValues(alpha: .48)
        ..strokeWidth = 1.2;
      canvas.drawLine(Offset(0, center.dy), Offset(size.width, center.dy), guide);
      canvas.drawLine(Offset(center.dx, 0), Offset(center.dx, size.height), guide);
    }

    // The highlight is intentionally separate from the model. Selection
    // never changes its physical footprint, rotation or raster appearance.
    if(selected.bundle.isNotEmpty){
      for(final v in members(floor,selected)){
        if(v==selected)continue;
        CadHighlight.furniture(canvas,origin+centerOf(v)*scale,v.widthMm*scale,v.depthMm*scale,v.rotationDeg);
      }
    }
    final selectedObjectId = selected.id;
    final colliding = collisionIssues.any((issue) =>
      issue.objectIds.contains(selectedObjectId) &&
      issue.kind != SpaceIssueKind.doorClearance);
    CadHighlight.furniture(canvas, center, width, depth, selected.rotationDeg,
        error: colliding);
    // Name and dimensions are already in the interactive properties strip.
    if (snapAngleDeg == null) return;

    final name =
        selected.label.isEmpty ? selected.type.label : selected.label;
    final label = '$name • ${selected.rotationDeg.round()}°';
    final tp = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: const Color(0xFF087A5B),
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: math.min(180.0, math.max(80.0, size.width - 24)));
    final x = (center.dx - tp.width / 2)
        .clamp(8.0, math.max(8.0, size.width - tp.width - 8))
        .toDouble();
    final y = (center.dy - depth / 2 - 25)
        .clamp(8.0, math.max(8.0, size.height - tp.height - 8))
        .toDouble();
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x - 4, y - 2, tp.width + 8, tp.height + 4),
        const Radius.circular(4),
      ),
      Paint()..color = const Color(0xFFE5F7F0),
    );
    tp.paint(canvas, Offset(x, y));
  }

  @override
  bool shouldRepaint(covariant _PlanningPainter oldDelegate) => true;
}

class _ObjTx {
  const _ObjTx({required this.scale, required this.origin});
  final double scale;
  final Offset origin;
}
