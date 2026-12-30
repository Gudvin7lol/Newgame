import '../widgets/element_attachments.dart';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';

import '../design_system/zamer_tokens.dart';
import '../models/models.dart';
import '../renderer3d/zamer_gpu_viewport.dart';
import '../services/estimate_service.dart';
import '../services/work_floor_surface_service.dart';
import '../services/material_service.dart';

import '../services/floor_finish.dart';
import '../services/layout_service.dart';
import '../services/plan_direct_interaction.dart';
import '../services/material_catalog.dart';
import '../widgets/material_finish_swatch.dart';
import '../services/geometry_service.dart';
import '../services/plan_viewport_link.dart';
import '../widgets/cad_plan_painter.dart';
import '../widgets/floor_finish_plan_overlay.dart';


/// Floor layout editor presented on the same measured plan used by Measure.
class MeasureFloorPlanLayerScreen extends StatefulWidget {
  const MeasureFloorPlanLayerScreen({
    super.key,
    required this.floor,
    required this.onChanged,
    this.project,
    this.sharedViewport,
    this.livePlan,
    this.onLivePlanChanged,
    this.viewportActive = true,
    this.fanCommand,
    this.onStartModeChanged,
    this.onToolChanged,
  });

  final MeasureProject? project;
  final FloorPlan floor;
  final Future<void> Function() onChanged;
  final ValueNotifier<PlanViewportSnapshot?>? sharedViewport;
  final bool viewportActive;
  final bool? livePlan;
  final ValueChanged<bool>? onLivePlanChanged;
  final ValueNotifier<String?>? fanCommand;
  final ValueChanged<bool>? onStartModeChanged;
  final ValueChanged<String>? onToolChanged;

  @override
  State<MeasureFloorPlanLayerScreen> createState() =>
      _MeasureFloorPlanLayerScreenState();
}

class _MeasureFloorPlanLayerScreenState
    extends State<MeasureFloorPlanLayerScreen> {
  static const _canvasSize = Size(32000, 32000);
  static const _origin = Offset(16000, 16000);
  static const _mmToPx = PlanViewportSnapshot.canvasMmToPx;

  final TransformationController _transform = TransformationController();
  String? _selectedFaceKey;
  bool _placingLayoutStart = false;
  bool _shiftLayout = false, _linking=false;
  String? _detail;
  bool get _underlay=>_detail=='underlay';
  void _reportTool(){
    widget.onToolChanged?.call(_shiftLayout?'shift':_placingLayoutStart?'start':
      _linking?'link':_detail??'select');
  }
  void _syncGroup(RoomMeta room){
    final ids=widget.floor.carpetRoomIds;
    if(!ids.contains(room.id))return;
    for(final r in widget.floor.roomMetas){
      if(r.id!=room.id&&ids.contains(r.id)){
        LayoutService.copyFloorPattern(room.materials,r.materials);
        r.materials.tileMinCutMm=room.materials.tileMinCutMm;
      }
    }
  }
  bool _localLivePlan = true;
  bool get _livePlan => widget.livePlan ?? _localLivePlan;

  void _togglePlan() {
    final next = !_livePlan;
    setState(() => _localLivePlan = next);
    widget.onLivePlanChanged?.call(next);
  }
  RoomMeta? _dragRoom;
  bool _dragDirty = false;
  bool _centered = false;
  Size _viewport = Size.zero;

  List<RoomFace> get _faces => GeometryService.roomFaces(widget.floor);

  RoomFace? get _selectedFace {
    if (_selectedFaceKey == null) return null;
    for (final face in _faces) {
      if (face.key == _selectedFaceKey) return face;
    }
    return null;
  }

  RoomMeta? get _selectedMeta {
    final face = _selectedFace;
    return face == null ? null : widget.floor.roomMetaByKey(face.key);
  }

  @override
  void initState() {
    super.initState();
    // Includes inertial motion after InteractiveViewer.onInteractionEnd.
    _transform.addListener(_publishViewport);
    widget.fanCommand?.addListener(_handleFanCommand);
    GeometryService.syncRoomMetadata(widget.floor);
    if (_faces.isNotEmpty) _selectedFaceKey = _faces.first.key;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.viewportActive && widget.sharedViewport?.value != null) {
        _adoptViewport();
      } else {
        _fit();
      }
    });
  }

  @override
  void didUpdateWidget(covariant MeasureFloorPlanLayerScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fanCommand != widget.fanCommand) {
      oldWidget.fanCommand?.removeListener(_handleFanCommand);
      widget.fanCommand?.addListener(_handleFanCommand);
    }
    if (!widget.viewportActive) { _placingLayoutStart = false; _shiftLayout=false;_detail=null;_linking=false; }
    if (widget.viewportActive && (!oldWidget.viewportActive ||
        oldWidget.sharedViewport != widget.sharedViewport)) {
      _adoptViewport();
    }
  }

  @override
  void dispose() {
    widget.fanCommand?.removeListener(_handleFanCommand);
    _transform.removeListener(_publishViewport);
    _transform.dispose();
    super.dispose();
  }

  void _toggleShift() {
    if (_selectedMeta == null) { _hint('Выбери комнату'); return; }
    _setStartMode(false);
    setState(() => _shiftLayout = !_shiftLayout);
  }

  Offset _lastShiftPoint = Offset.zero;

  void _shiftStart(DragStartDetails details) {
    final face = _selectedFace;
    _lastShiftPoint = _transform.toScene(details.localPosition);
    _dragRoom = face != null && _pointInPolygon(_toMm(_lastShiftPoint), face.innerPolygon)
        ? _selectedMeta : null;
    _dragDirty = false;
  }

  void _shiftUpdate(DragUpdateDetails details) {
    final room = _dragRoom;
    final face = _selectedFace;
    if (room == null || face == null || room.faceKey != face.key) return;
    final s = room.materials;
    setState(() {
      final point = _transform.toScene(details.localPosition);
      final deltaMm = (point - _lastShiftPoint) / _mmToPx;
      _lastShiftPoint = point;
      final dx = deltaMm.dx, dy = deltaMm.dy;
      final anchor=LayoutService.floorPatternAnchor(widget.floor,face);
      if(_underlay){
        final delta=LayoutService.patternLocalPoint(math.Point(dx,dy),const math.Point<double>(0,0),s.floorDirectionDeg);
        s.underlayOffsetXMm+=delta.x;
        s.underlayOffsetYMm+=delta.y;
      }else{
        // Keep the entire phase across half/third row boundaries.
        if(s.floorLayoutStartXMm==null||s.floorLayoutStartYMm==null){
          _setLocalStart(s,anchor);
        }
        PlanDirectInteraction.shiftFloorLayout(s,worldDxMm:dx,worldDyMm:dy,anchor:anchor);
      }
      _syncGroup(room);
      _dragDirty = true;
    });
  }

  Future<void> _shiftEnd() async {
    _dragRoom = null;
    if (!_dragDirty) return;
    setState(() => _dragDirty = false);
    await widget.onChanged();
  }

  void _setStartMode(bool active) {
    if (!mounted || active == _placingLayoutStart) return;
    if (active && _faces.isEmpty) {
      _hint('Сначала замкни контур помещения');
      return;
    }
    setState(() { _placingLayoutStart = active; if (active) _shiftLayout = false; });
    widget.onStartModeChanged?.call(active);
  }

  void _hint(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        duration: const Duration(milliseconds: 1400),
        content: Text(text),
      ));
  }

  Future<void> _handleFanCommand() async {
    final raw = widget.fanCommand?.value;
    if (raw == null) return;
    final separator = raw.lastIndexOf(':');
    final command = separator < 0 ? raw : raw.substring(separator + 1);
    if(!mounted||!widget.viewportActive)return;
    if(command=='fit'){_fit();return;}
    if(command=='select'){
      _setStartMode(false);
      setState((){_detail=null;_linking=false;_shiftLayout=false;});
      _reportTool();return;
    }
    final room=_selectedMeta;
    final face=_selectedFace;
    if(room==null||face==null){
      _hint(_faces.isEmpty?'Сначала замкни контур помещения':'Выбери помещение на плане');return;
    }
    if(command!='start')_setStartMode(false);
    setState((){
      if(command!='shift')_shiftLayout=false;
      if(command!='link')_linking=false;
      if(command=='cover'||command=='strip'||command=='link')_detail=null;
    });
    switch(command){
      case 'start':_setStartMode(!_placingLayoutStart);break;
      case 'shift':_toggleShift();break;
      case 'cover':await _showFinishes();break;
      case 'exact':await _properties(room,face);break;
      case 'link':setState(()=>_linking=!_linking);break;
      case 'strip':await _setFloorMode('none');break;
      case 'underlay':
      case 'plinth':
        setState(()=>_detail=_detail==command?null:command);
        if(_underlay&&FloorFinish.mode(room.materials)!='laminate'){
          setState(()=>_detail=null);
          _hint('Подложка в смету не включена');
        }
        break;
      case 'balance':
        final anchor=LayoutService.floorPatternAnchor(widget.floor,face);
        final group=widget.floor.carpetRoomIds;
        final faces=group.contains(room.id)?_faces.where((r)=>group.contains(widget.floor.roomMetaByKey(r.key)?.id)).toList():[face];
        final s=room.materials;
        final v=LayoutService.originForGroup(faces,s,anchor,'symmetric',_underlay?'underlay':FloorFinish.mode(s));
        await _mutate((m){
          if(_underlay){m.underlayOffsetXMm=v.xMm;m.underlayOffsetYMm=v.yMm;return;}
          if(FloorFinish.mode(m)=='tile'){m.tileOffsetXMm=v.xMm;m.tileOffsetYMm=v.yMm;}
          else{m.laminateOffsetXMm=v.xMm;m.laminateOffsetYMm=v.yMm;}
          _setLocalStart(m,anchor);
        });
        break;
      case 'direction':await _rotate(90);break;
    }
    if(mounted)_reportTool();
  }

  void _setLocalStart(RoomMaterialSettings s,math.Point<double> anchor){
    final tile=FloorFinish.mode(s)=='tile';
    final a=(tile?LayoutService.tileDirection(s):s.floorDirectionDeg)*math.pi/180;
    final x=tile?s.tileOffsetXMm:s.laminateOffsetXMm;
    final y=tile?s.tileOffsetYMm:s.laminateOffsetYMm;
    LayoutService.setPatternStart(s,math.Point(anchor.x+x*math.cos(a)-y*math.sin(a),
      anchor.y+x*math.sin(a)+y*math.cos(a)),anchor);
  }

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
      if ((a.y > point.y) != (b.y > point.y)) {
        final divisor = (b.y - a.y).abs() < .000001 ? .000001 : b.y - a.y;
        final x = (b.x - a.x) * (point.y - a.y) / divisor + a.x;
        if (point.x < x) inside = !inside;
      }
      j = i;
    }
    return inside;
  }

  Future<void> _selectAt(Offset canvasPoint) async {
    final mm = _toMm(canvasPoint);
    for (final face in _faces) {
      if (!_pointInPolygon(mm, face.innerPolygon)) continue;
      if(_linking){
        final source=_selectedMeta,base=_selectedFace,target=widget.floor.roomMetaByKey(face.key);
        if(source==null||base==null||target==null||source.id==target.id)return;
        final ids=widget.floor.carpetRoomIds;
        if(ids.isNotEmpty&&!ids.contains(source.id)){
          _hint('Выбери комнату из существующей группы');return;
        }
        if(ids.contains(target.id)){
          final old=LayoutService.floorPatternAnchor(widget.floor,face);
          _setLocalStart(target.materials,old);
          ids.remove(target.id);
          if(ids.length<2){_setLocalStart(source.materials,old);ids.clear();}
          for(final r in [target,if(ids.isEmpty)source]){
            final m=r.materials;
            final rFace=r==target?face:base;
            LayoutService.setPatternStart(m,math.Point(m.floorLayoutStartXMm!,m.floorLayoutStartYMm!),rFace.centroid);
            final delta=LayoutService.patternLocalPoint(old,rFace.centroid,m.floorDirectionDeg);
            m.underlayOffsetXMm+=delta.x;m.underlayOffsetYMm+=delta.y;
          }
        }else{
          if(ids.isEmpty){
            widget.floor.carpetAnchorX=base.centroid.x;
            widget.floor.carpetAnchorY=base.centroid.y;
            ids.add(source.id);
          }
          ids.add(target.id);_syncGroup(source);
        }
        setState((){});await widget.onChanged();return;
      }
      if(_underlay&&_placingLayoutStart){
        final r=widget.floor.roomMetaByKey(face.key);
        if(r==null||FloorFinish.mode(r.materials)!='laminate')return;
        final local=LayoutService.patternLocalPoint(mm,LayoutService.floorPatternAnchor(widget.floor,face),r.materials.floorDirectionDeg);
        r.materials.underlayOffsetXMm=local.x;r.materials.underlayOffsetYMm=local.y;
        _syncGroup(r);_selectedFaceKey=face.key;_setStartMode(false);_reportTool();
        await widget.onChanged();return;
      }
      if (_placingLayoutStart) {
        final settings = widget.floor.roomMetaByKey(face.key)?.materials;
        if (settings != null) {
          final anchor = LayoutService.floorPatternAnchor(widget.floor, face);
          LayoutService.setPatternStart(settings, mm, anchor);
          final meta = widget.floor.roomMetaByKey(face.key);
          if (meta != null && widget.floor.carpetRoomIds.length > 1 &&
              widget.floor.carpetRoomIds.contains(meta.id)) {
            for (final other in widget.floor.roomMetas) {
              if (other.id == meta.id || !widget.floor.carpetRoomIds.contains(other.id)) continue;
              LayoutService.setPatternStart(other.materials, mm, anchor);
            }
          }
          _selectedFaceKey = face.key;
          _setStartMode(false);
          await widget.onChanged();
          return;
        }
      }
      setState((){
        _selectedFaceKey=face.key;
        if(_underlay&&_selectedMeta!=null&&FloorFinish.mode(_selectedMeta!.materials)!='laminate')_detail=null;
      });
      _reportTool();
      return;
    }
  }


  void _publishViewport() {
    if (!widget.viewportActive) return;
    final link = widget.sharedViewport;
    if (link == null) return;
    final snapshot = PlanViewportSnapshot.capture(
      viewport: _viewport, origin: _origin,
      mmToPx: _mmToPx, transform: _transform.value);
    if (snapshot == null) return;
    if (link.value case final previous?) {
      if (previous.nearlyEquals(snapshot)) return;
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

  void _fit() {
    if (_viewport.isEmpty || widget.floor.nodes.isEmpty) return;
    final minX = widget.floor.nodes.map((n) => n.xMm).reduce(math.min);
    final maxX = widget.floor.nodes.map((n) => n.xMm).reduce(math.max);
    final minY = widget.floor.nodes.map((n) => n.yMm).reduce(math.min);
    final maxY = widget.floor.nodes.map((n) => n.yMm).reduce(math.max);
    final width = math.max(1.0, (maxX - minX) * _mmToPx);
    final height = math.max(1.0, (maxY - minY) * _mmToPx);
    final usableW = math.max(160.0, _viewport.width - 48);
    final usableH = math.max(180.0, _viewport.height - (widget.sharedViewport==null?48:200));
    final scale = math.min(
      3.2,
      math.max(.28, math.min(usableW / width, usableH / height) * .92),
    );
    final center = _origin +
        Offset(
          (minX + maxX) * .5 * _mmToPx,
          (minY + maxY) * .5 * _mmToPx,
        );
    final target = Offset(_viewport.width / 2, _viewport.height / 2);
    _transform.value = Matrix4.identity()
      ..translate(target.dx - center.dx * scale, target.dy - center.dy * scale)
      ..scale(scale);
    if (mounted) setState(() => _centered = true);
    _publishViewport();
  }

  Future<void> _mutate(void Function(RoomMaterialSettings settings) change) async {
    final meta = _selectedMeta;
    if (meta == null) return;
    change(meta.materials);
    _syncGroup(meta);
    await widget.onChanged();
    if (mounted) setState(() {});
  }

  Future<void> _rotate(double delta) => _mutate((settings) {
        final face = _selectedFace;
        final meta = _selectedMeta;
        if (face == null || meta == null) return;
        final anchor = LayoutService.floorPatternAnchor(widget.floor, face);
        final grouped = widget.floor.carpetRoomIds;
        for (final room in widget.floor.roomMetas) {
          if (room.id != meta.id &&
              !(grouped.contains(meta.id) && grouped.contains(room.id))) continue;
          final material = room.materials;
          material.floorDirectionDeg = (material.floorDirectionDeg + delta) % 360;
          final x = material.floorLayoutStartXMm;
          final y = material.floorLayoutStartYMm;
          if (x != null && y != null) {
            LayoutService.setPatternStart(material, math.Point<double>(x, y), anchor);
          }
        }
      });

  Future<void> _setPattern(String pattern) => _mutate((settings) {
        settings.laminatePattern = pattern;
        FloorFinish.setMode(settings, 'laminate');
      });

  Future<void> _setFloorMode(String mode) => _mutate((settings) {
        FloorFinish.setMode(settings, mode);
      });

  Future<void> _showFinishes() async {
    final room = _selectedMeta;
    if (room == null) {
      _hint(_faces.isEmpty
          ? 'Сначала замкни контур помещения'
          : 'Выбери помещение на плане');
      return;
    }
    final current = room.materials;
    var tile = FloorFinish.mode(current) == 'tile';
    final selected = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(ctx).height * .64,
          child: StatefulBuilder(
            builder: (ctx, update) {
              final finishes = MaterialCatalog.forCategory(tile ? 'Плитка' : 'Пол');
              return Column(children: [
                if (widget.fanCommand != null)
                  Wrap(alignment: WrapAlignment.center,children:[
                    if(!tile) ...[
                      for(final pattern in ['straight','herringbone'])
                        ChoiceChip(label:Text(pattern=='straight'?'Прямая':'Ёлочка'),
                          selected:FloorFinish.mode(current)=='laminate' &&
                            current.laminatePattern==pattern,
                          onSelected:(_)=>Navigator.pop(ctx,'@$pattern')),
                    ],
                  ]),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Text('Покрытие · ${room.name}',
                      maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: Theme.of(ctx).textTheme.titleLarge),
                ),
                const SizedBox(height: 8),
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: false, label: Text('Ламинат / SPC')),
                    ButtonSegment(value: true, label: Text('Плитка')),
                  ],
                  selected: {tile},
                  onSelectionChanged: (v) => update(() => tile = v.first),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView.builder(
                    key: ValueKey('floor-finishes-$tile'),
                    itemCount: finishes.length,
                    itemBuilder: (_, index) {
                      final finish = finishes[index];
                      final active = finish.id == current.floorMaterialId &&
                          FloorFinish.mode(current) == (tile ? 'tile' : 'laminate');
                      return ListTile(
                        key: ValueKey('floor-finish-${finish.id}'),
                        selected: active,
                        leading: MaterialFinishSwatch(material: finish, size: 44),
                        title: Text(finish.name.split(' · Runtime').first),
                        trailing: active ? const Icon(Icons.check_rounded) : null,
                        onTap: () => Navigator.pop(ctx, finish.id),
                      );
                    },
                  ),
                ),
              ]);
            },
          ),
        ),
      ),
    );
    if (!mounted || selected == null || !identical(room, _selectedMeta)) return;
    if(selected=='@straight' || selected=='@herringbone'){
      return _setPattern(selected.substring(1));
    }
    await _mutate((s) => FloorFinish.choose(s, selected));
  }

  String _quantity(RoomMeta room,RoomFace face){
    final project=widget.project;
    final lines=project==null?MaterialService.roomEstimates(widget.floor,face,room)
        :EstimateService.roomMaterials(project,widget.floor,face,room);
    final title=_underlay?'Подложка':'Плинтус';
    final line=lines.where((item)=>item.name==title).firstOrNull;
    final net=GeometryService.roomSkirtingM(widget.floor,face);
    final area=project==null?face.areaM2:WorkFloorSurfaceService.areas(project.workBoard,widget.floor,face).laminateM2;
    String n(double v)=>v.toStringAsFixed(2).replaceAll('.',',');
    final base=_underlay?'Подложка   ${n(area)} м²':'Периметр ${n(face.perimeterM)} м   ·   Дверные проёмы −${n(face.perimeterM-net)} м';
    return '$base\n'+(line==null?'В смете не учитывается':'С запасом 5%   ${n(line.quantity)} ${line.unit}'+
      (line.packages==null?'':'   ·   ${line.packages} ${line.packageLabel}'));
  }

  Future<void> _properties(RoomMeta room, RoomFace face) async {
    _setStartMode(false);
    final s=room.materials;
    final under=_underlay,tile=!_underlay&&FloorFinish.mode(s)=='tile';
    final edit=RoomMaterialSettings.fromJson(s.toJson());
    final ok=await showModalBottomSheet<bool>(
      context:context,isScrollControlled:true,showDragHandle:true,useSafeArea:true,
      builder:(ctx)=>_FloorFields(edit:edit,tile:tile,under:under,
        files:ElementAttachments(widget.floor, 'room:${room.id}', room.name, widget.onChanged, room:room)),
    );
    if(!mounted||ok!=true||!identical(room,_selectedMeta))return;
    final anchor=LayoutService.floorPatternAnchor(widget.floor,face);
    final phaseChanged=tile?edit.tileOffsetXMm!=s.tileOffsetXMm||edit.tileOffsetYMm!=s.tileOffsetYMm
      :edit.laminateOffsetXMm!=s.laminateOffsetXMm||edit.laminateOffsetYMm!=s.laminateOffsetYMm;
    if(!under&&phaseChanged){
      _setLocalStart(edit,anchor);
    }else if(edit.floorLayoutStartXMm!=null&&edit.floorLayoutStartYMm!=null){
      LayoutService.setPatternStart(edit,math.Point(edit.floorLayoutStartXMm!,edit.floorLayoutStartYMm!),anchor);
    }
    await _mutate((material){
      if(FloorFinish.mode(edit)=='none')FloorFinish.setMode(edit,'laminate');
      LayoutService.copyFloorPattern(edit,material);
      material.tileMinCutMm=edit.tileMinCutMm;
    });
  }

  @override
  Widget build(BuildContext context) {
    GeometryService.syncRoomMetadata(widget.floor);
    final meta = _selectedMeta;
    final settings = meta?.materials;
    final face=_selectedFace;
    final summary=_detail!=null&&face!=null&&meta!=null?_quantity(meta,face):null;

    return ColoredBox(
      color: ZamerColors.background,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 2),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _linking?'Коснись смежной комнаты   ·   В группе ${widget.floor.carpetRoomIds.length}':
                    _shiftLayout ? (_underlay?'Двигай подложку пальцем':'Двигай раскладку пальцем') : _placingLayoutStart
                        ? 'Начало укладки'
                        : meta == null
                        ? 'Выбери комнату'
                        : '${meta.name} • ${_selectedFace?.areaM2.toStringAsFixed(2)} м²',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ZamerTypography.bodySmall.copyWith(
                      color: ZamerColors.textPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if(widget.fanCommand==null)IconButton.filledTonal(
                  tooltip: _placingLayoutStart
                      ? 'Отменить выбор начальной точки'
                      : 'Указать начало укладки',
                  onPressed: () => _setStartMode(!_placingLayoutStart),
                  icon: Icon(Icons.my_location_rounded,
                    color: _placingLayoutStart
                        ? ZamerColors.accent : null, size: 19),
                ),
                if(widget.fanCommand==null)IconButton.filledTonal(
                  tooltip: 'Вписать план',
                  onPressed: _fit,
                  icon: Icon(
                    _centered
                        ? Icons.center_focus_strong
                        : Icons.center_focus_weak,
                    size: 19,
                  ),
                ),
                if(widget.fanCommand==null)IconButton.filledTonal(
                  key: const ValueKey('floor-shift-layout'),
                  tooltip: _shiftLayout ? 'Завершить сдвиг раскладки' : 'Сдвинуть раскладку пальцем',
                  onPressed: meta == null ? null : _toggleShift,
                  icon: Icon(Icons.open_with_rounded, color: _shiftLayout ? ZamerColors.accent : null, size: 19),
                ),
                if(widget.fanCommand==null)FilledButton.tonalIcon(
                  onPressed: meta==null||face==null?null:()=>_properties(meta,face),
                  icon: const Icon(Icons.tune_rounded, size: 18),
                  label: const Text('Точно'),
                ),
              ],
            ),
          ),
          if(summary!=null)Align(alignment:Alignment.centerLeft,child:Padding(
            padding:const EdgeInsets.fromLTRB(8,0,8,4),
            child:Text(summary,key:const ValueKey('floor-quantity-inline'),style:const TextStyle(fontSize:11)))),
          if (widget.fanCommand == null) ...[
          SizedBox(
            height: 42,
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              scrollDirection: Axis.horizontal,
              children: [
                if (widget.floor.walls.isNotEmpty) ...[
                  IconButton(
                    key: const ValueKey('floor-plan-mode'),
                    tooltip: _livePlan ? 'Перейти в CAD' : 'Показать вид сверху',
                    onPressed: _togglePlan,
                    icon: Icon(_livePlan ? Icons.view_in_ar : Icons.view_in_ar_outlined,
                      size: 20, color: _livePlan ? ZamerColors.accent : null),
                  ),
                  const SizedBox(width: 4),
                ],
                ChoiceChip(
                  label: const Text('Ламинат'),
                  selected: settings != null && FloorFinish.mode(settings) == 'laminate',
                  onSelected:
                      meta == null ? null : (_) => _setFloorMode('laminate'),
                ),
                const SizedBox(width: 6),
                ChoiceChip(
                  label: const Text('Плитка'),
                  selected: settings != null && FloorFinish.mode(settings) == 'tile',
                  onSelected: meta == null ? null : (_) => _setFloorMode('tile'),
                ),
                const SizedBox(width: 6),
                if (settings != null && FloorFinish.mode(settings) == 'laminate')
                  ChoiceChip(label: const Text('Ёлочка'), selected: settings.laminatePattern == 'herringbone',
                    onSelected: (active) => _setPattern(active ? 'herringbone' : 'straight')),
                const SizedBox(width: 10),
                OutlinedButton.icon(
                  onPressed: meta == null ? null : () => _rotate(-90),
                  icon: const Icon(Icons.rotate_left_rounded, size: 18),
                  label: const Text('-90°'),
                ),
                const SizedBox(width: 6),
                if(widget.fanCommand==null)OutlinedButton.icon(
                  onPressed: meta == null ? null : () => _rotate(90),
                  icon: const Icon(Icons.rotate_right_rounded, size: 18),
                  label: const Text('+90°'),
                ),
                const SizedBox(width: 10),
                ChoiceChip(
                  label: const Text('Обычная'),
                  selected: settings != null && FloorFinish.mode(settings) == 'laminate' &&
                      settings.laminatePattern != 'herringbone',
                  onSelected:
                      meta == null ? null : (_) => _setPattern('straight'),
                ),
                const SizedBox(width: 6),

              ],
            ),
          ),
          const SizedBox(height: 4),
          ],
          Expanded(
            child: PlanDrawingArea.align(context, LayoutBuilder(
              builder: (context, constraints) {
                final nextViewport = constraints.biggest;
                final resized=PlanViewportSnapshot.resizeCanvas(before:_viewport,
                  after:nextViewport,origin:_origin,mmToPx:_mmToPx,transform:_transform.value);
                _viewport=nextViewport;
                if(resized!=null && _centered && widget.viewportActive)_transform.value=resized;
                if (!_centered && widget.floor.nodes.isNotEmpty) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (!mounted) return;
                    if (widget.viewportActive && widget.sharedViewport?.value != null) {
                      _adoptViewport();
                    } else {
                      _fit();
                    }
                  });
                }
                return ClipRect(child: AnimatedBuilder(
                  animation: _transform,
                  builder: (context, _) {
                    final camera = PlanViewportSnapshot.capture(
                      viewport: _viewport, origin: _origin,
                      mmToPx: _mmToPx, transform: _transform.value,
                    );
                    Widget drawFloor(bool projected) => Stack(
                      key: const ValueKey('floor-interaction'),
                      fit: StackFit.expand,
                      children: [
                        InteractiveViewer(
                          key:ValueKey(widget.viewportActive),
                          transformationController: _transform,
                          panEnabled: !_shiftLayout,
                          scaleEnabled: !_shiftLayout,
                          onInteractionEnd: (_) => _publishViewport(),
                          minScale: PlanViewportSnapshot.minCanvasScale,
                          maxScale: PlanViewportSnapshot.maxCanvasScale,
                          boundaryMargin: const EdgeInsets.all(32000),
                          constrained: false,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTapUp: (details) => _selectAt(details.localPosition),
                            child: CustomPaint(
                              size: _canvasSize,
                              painter: CadPlanPainter(
                                floor: widget.floor, mmToPx: _mmToPx,
                                origin: _origin, showGrid: true,
                                showDimensions: false,zoom:PlanViewportSnapshot.canvasScale(_transform.value),
                                projectionOverlay: projected,
                                blueprint:!_livePlan,
                              ),
                            ),
                          ),
                        ),
                        // Isolate dragging from InteractiveViewer's scale recognizer.
                        // Convert viewport points once, including motion before touch slop.
                        if (_shiftLayout)
                          Positioned.fill(child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            dragStartBehavior: DragStartBehavior.down,
                            onTapUp: (d) => _selectAt(_transform.toScene(d.localPosition)),
                            onPanStart: _shiftStart,
                            onPanUpdate: _shiftUpdate,
                            onPanEnd: (_) => _shiftEnd(),
                            onPanCancel: _shiftEnd,
                          )),
                        // Keep the marker and arrow in logical screen pixels.
                        if (camera != null)
                          IgnorePointer(child: CustomPaint(
                            painter: FloorFinishPlanOverlayPainter(
                              floor: widget.floor,
                              mmToPx: camera.pixelsPerMm,
                              origin: camera.worldToScreen(Offset.zero, _viewport),
                              selectedFaceKey: _selectedFaceKey,underlay:_underlay,linking:_linking,
                              layoutStartMm: settings?.floorLayoutStartXMm != null &&
                                  settings?.floorLayoutStartYMm != null && !_underlay
                                  ? math.Point<double>(settings!.floorLayoutStartXMm!,
                                      settings.floorLayoutStartYMm!)
                                  : null,
                            ),
                          )),
                      ],
                    );
                    if (!_livePlan || !widget.viewportActive ||
                        widget.floor.walls.isEmpty) return drawFloor(false);
                    if (!_centered || camera == null) return const PlanSceneLoading();
                    return ZamerGpuViewport(
                      key: const ValueKey('floor-top-plan'),
                      floor: widget.floor, rotation: 0, tilt: 1.42, zoom: 1,
                      cutaway: false, pan: Offset.zero, walkMode: false,
                      walkX: 0, walkY: 0, performanceMode: true,
                      topPlanViewport: camera, topPlanHeightPx: _viewport.height,
                      planBackdrop: true, deferPlanUpdates: _dragDirty,
                      planForeground: drawFloor,
                    );
                  },
                ));
              },
            )),
          ),

        ],
      ),
    );
  }
}


class _FloorFields extends StatefulWidget {
  final Widget files;
  const _FloorFields({required this.files, required this.edit,required this.tile,required this.under});
  final RoomMaterialSettings edit;
  final bool tile,under;
  @override
  State<_FloorFields> createState()=>_FloorFieldsState();
}
class _FloorFieldsState extends State<_FloorFields>{
  final form=GlobalKey<FormState>();
  Widget field(String label,double value,ValueChanged<double> save,{double? min,double? max}){
    String fmt(double v)=>double.parse(v.toStringAsFixed(3)).toString().replaceFirst(RegExp(r'\.0$'),'');
    final original=fmt(value);
    double? parse(String? s)=>s==original?value:double.tryParse((s??'').trim().replaceAll(',','.'));
    return TextFormField(
      key:ValueKey(label),initialValue:original,
      keyboardType:const TextInputType.numberWithOptions(decimal:true,signed:true),
      decoration:InputDecoration(labelText:label),
      validator:(text){
        final v=parse(text);
        if(v==null||!v.isFinite)return 'Введи число';
        if(min!=null&&v<min)return 'От ${fmt(min)}';
        if(max!=null&&v>max)return 'До ${fmt(max)}';
        return null;
      },
      onSaved:(text)=>save(parse(text)!),
    );
  }
  Widget pair(Widget a,Widget b)=>Padding(padding:const EdgeInsets.only(top:12),
    child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[Expanded(child:a),
      const SizedBox(width:10),Expanded(child:b)]));
  @override
  Widget build(BuildContext context){
    final s=widget.edit,tile=widget.tile,under=widget.under;
    final modes=under?const {'roll':'Рулон','sheet':'Листы'}:
      tile?const {'straight':'Прямая','diagonal':'Диагональ','half':'½','third':'⅓'}:
      const {'straight':'Прямая','half':'½','third':'⅓','herringbone':'Ёлочка'};
    final mode=under?s.underlayMode:tile?s.tilePattern:s.laminatePattern=='herringbone'?'herringbone':s.laminateOffsetMode;
    return SafeArea(child:SingleChildScrollView(
      key:const ValueKey('floor-properties'),
      padding:EdgeInsets.fromLTRB(16,0,16,16+MediaQuery.viewInsetsOf(context).bottom),
      child:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text(under?'Подложка':tile?'Плитка':'Ламинат',style:Theme.of(context).textTheme.titleLarge),
        widget.files,
        const SizedBox(height:8),
        Wrap(spacing:6,runSpacing:4,children:[
          for(final m in modes.entries)ChoiceChip(label:Text(m.value),showCheckmark:false,
            selected:mode==m.key||(m.key=='straight'&&!modes.containsKey(mode)),
            onSelected:(_)=>setState((){
              if(under){s.underlayMode=m.key;}
              else if(tile){s.tilePattern=m.key;}
              else if(m.key=='herringbone'){s.laminatePattern=m.key;}
              else{s.laminatePattern='straight';s.laminateOffsetMode=m.key;}
            })),
        ]),
        if(under&&mode=='roll')
          field('Ширина рулона, мм',s.underlayRollWidthMm,(v)=>s.underlayRollWidthMm=v,min:20,max:10000)
        else if(under)
          pair(field('Ширина листа, мм',s.underlaySheetWidthMm,(v)=>s.underlaySheetWidthMm=v,min:20,max:10000),
            field('Длина листа, мм',s.underlaySheetHeightMm,(v)=>s.underlaySheetHeightMm=v,min:20,max:10000))
        else if(tile)...[
          pair(field('Ширина, мм',s.tileWidthMm,(v)=>s.tileWidthMm=v,min:20,max:10000),
            field('Длина, мм',s.tileHeightMm,(v)=>s.tileHeightMm=v,min:20,max:10000)),
          pair(field('Шов, мм',s.floorTileGroutMm,(v)=>s.floorTileGroutMm=v,min:0.5,max:30),
            field('Подрезка, мм',s.tileMinCutMm,(v)=>s.tileMinCutMm=v,min:0)),
        ]else
          pair(field('Длина, мм',s.laminatePlankLengthMm,(v)=>s.laminatePlankLengthMm=v,min:100,max:10000),
            field('Ширина, мм',s.laminatePlankWidthMm,(v)=>s.laminatePlankWidthMm=v,min:40,max:10000)),
        pair(field('Сдвиг X, мм',under?s.underlayOffsetXMm:tile?s.tileOffsetXMm:s.laminateOffsetXMm,
            (v){if(under){s.underlayOffsetXMm=v;}else if(tile){s.tileOffsetXMm=v;}else{s.laminateOffsetXMm=v;}}),
          field('Сдвиг Y, мм',under?s.underlayOffsetYMm:tile?s.tileOffsetYMm:s.laminateOffsetYMm,
            (v){if(under){s.underlayOffsetYMm=v;}else if(tile){s.tileOffsetYMm=v;}else{s.laminateOffsetYMm=v;}})),
        const SizedBox(height:12),
        field('Угол укладки, °',s.floorDirectionDeg,(v)=>s.floorDirectionDeg=v%360),
        const SizedBox(height:16),
        FilledButton(onPressed:(){
          if(!form.currentState!.validate())return;
          form.currentState!.save();Navigator.pop(context,true);
        },child:const Text('Сохранить')),
      ]))));
  }
}
