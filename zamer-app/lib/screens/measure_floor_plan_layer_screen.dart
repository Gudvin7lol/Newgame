import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../design_system/zamer_tokens.dart';
import '../models/models.dart';
import '../renderer3d/zamer_gpu_viewport.dart';
import '../services/estimate_service.dart';
import '../services/work_floor_surface_service.dart';
import '../services/material_service.dart';
import '../widgets/floor_layout_painter.dart';
import '../services/floor_finish.dart';
import '../services/layout_service.dart';
import '../services/plan_direct_interaction.dart';
import '../services/material_catalog.dart';
import '../widgets/material_finish_swatch.dart';
import '../services/geometry_service.dart';
import '../services/plan_viewport_link.dart';
import '../widgets/cad_plan_painter.dart';
import '../widgets/floor_finish_plan_overlay.dart';
import 'layouts_screen.dart';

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
  bool _shiftLayout = false;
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
    if (!widget.viewportActive) { _placingLayoutStart = false; _shiftLayout=false; }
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

  void _shiftStart(DragStartDetails details) {
    final face = _selectedFace;
    _dragRoom = face != null && _pointInPolygon(_toMm(details.localPosition), face.innerPolygon)
        ? _selectedMeta : null;
    _dragDirty = false;
  }

  void _shiftUpdate(DragUpdateDetails details) {
    final room = _dragRoom;
    final face = _selectedFace;
    if (room == null || face == null || room.faceKey != face.key) return;
    final s = room.materials;
    setState(() {
      PlanDirectInteraction.shiftFloorLayout(s, worldDxMm: details.delta.dx / _mmToPx,
          worldDyMm: details.delta.dy / _mmToPx,
          anchor: LayoutService.floorPatternAnchor(widget.floor, face));
      if (widget.floor.carpetRoomIds.contains(room.id)) {
        for (final other in widget.floor.roomMetas) {
          if (other.id == room.id || !widget.floor.carpetRoomIds.contains(other.id)) continue;
          other.materials
            ..laminateOffsetXMm = s.laminateOffsetXMm
            ..laminateOffsetYMm = s.laminateOffsetYMm
            ..tileOffsetXMm = s.tileOffsetXMm
            ..tileOffsetYMm = s.tileOffsetYMm
            ..floorLayoutStartXMm = s.floorLayoutStartXMm
            ..floorLayoutStartYMm = s.floorLayoutStartYMm;
        }
      }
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
    if(command!='shift' && _shiftLayout)setState(()=>_shiftLayout=false);
    switch (command) {
      case 'select':
        _setStartMode(false);
        break;
      case 'start':
        _setStartMode(!_placingLayoutStart);
        break;
      case 'shift':_toggleShift();break;
      case 'exact':await _openAdvanced();break;
      case 'cover':
        _setStartMode(false);
        await _showFinishes();
        break;
      case 'underlay':
      case 'plinth':
        _setStartMode(false);
        await _showQuantity(command == 'underlay');
        break;
      case 'direction':
        if (_selectedMeta == null) {
          _hint(_faces.isEmpty
              ? 'Сначала замкни контур помещения'
              : 'Выбери помещение на плане');
          return;
        }
        _setStartMode(false);
        await _rotate(90);
        if (mounted) _hint('Раскладка повёрнута на 90°');
    }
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
      setState(() => _selectedFaceKey = face.key);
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
                    IconButton(tooltip:'Повернуть влево на 90°',
                      icon:const Icon(Icons.rotate_left_rounded),
                      onPressed:()=>Navigator.pop(ctx,'@left')),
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
    if(selected=='@left')return _rotate(-90);
    if(selected=='@straight' || selected=='@herringbone'){
      return _setPattern(selected.substring(1));
    }
    await _mutate((s) => FloorFinish.choose(s, selected));
  }

  Future<void> _showQuantity(bool underlay) async {
    final face = _selectedFace;
    final room = _selectedMeta;
    if (face == null || room == null) {
      _hint(_faces.isEmpty
          ? 'Сначала замкни контур помещения'
          : 'Выбери помещение на плане');
      return;
    }
    final project = widget.project;
    final lines = project == null
        ? MaterialService.roomEstimates(widget.floor, face, room)
        : EstimateService.roomMaterials(project, widget.floor, face, room);
    final title = underlay ? 'Подложка' : 'Плинтус';
    final line = lines.where((item) => item.name == title).firstOrNull;
    final net = GeometryService.roomSkirtingM(widget.floor, face);
    final laminateArea = project == null ? face.areaM2 :
        WorkFloorSurfaceService.areas(project.workBoard, widget.floor, face).laminateM2;
    String number(double value) => value.toStringAsFixed(2).replaceAll('.', ',');
    final openLayout = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            key: ValueKey('floor-quantity-$title'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('$title · ${room.name}',
                  style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 12),
              if (!underlay) ...[
                Text('Периметр   ${number(face.perimeterM)} м'),
                Text('Дверные проёмы   −${number(face.perimeterM - net)} м'),
                Text('После вычета проёмов   ${number(net)} м'),
                const SizedBox(height: 8),
              ],
              if (line == null)
                Text(underlay
                    ? 'В этой комнате нет участка ламината или SPC. Подложка в смету не включена.'
                    : 'В смете плинтус учитывается только в комнатах с ламинатом или SPC.')
              else ...[
                if (underlay)
                  Text('Ламинат / SPC   ${number(laminateArea)} м²'),
                Text('С запасом 5%   ${number(line.quantity)} ${line.unit}',
                    style: Theme.of(ctx).textTheme.titleMedium),
                if (line.packages != null && line.packageSize != null)
                  Text('На комнату   ${line.packages} ${line.packageLabel} по ${number(line.packageSize!)} м²'),
                if (underlay)
                  const Text('В закупках округление идёт по общей площади.'),
              ],
              const SizedBox(height: 16),
              if (underlay && line != null)
                FilledButton.icon(
                  onPressed: () => Navigator.pop(ctx, true),
                  icon: const Icon(Icons.layers_outlined),
                  label: const Text('Раскладка подложки'),
                )
              else
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Готово'),
                ),
            ],
          ),
        ),
      ),
    );
    if (mounted && openLayout == true) {
      await _openAdvanced(FloorLayoutKind.underlay);
    }
  }

  Future<void> _openAdvanced([FloorLayoutKind? kind]) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Точная раскладка пола')),
          body: LayoutsScreen(
            floor: widget.floor,
            project: widget.project,
            initialFaceKey: _selectedFaceKey,
            initialKind: kind,
            onChanged: widget.onChanged,
          ),
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    GeometryService.syncRoomMetadata(widget.floor);
    final meta = _selectedMeta;
    final settings = meta?.materials;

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
                    _shiftLayout ? 'Сдвиг раскладки' : _placingLayoutStart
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
                if(widget.fanCommand!=null && widget.floor.walls.isNotEmpty)
                  IconButton(
                    key: const ValueKey('floor-plan-mode'),
                    tooltip: _livePlan ? 'Перейти в CAD' : 'Показать вид сверху',
                    onPressed: _togglePlan,
                    icon: Icon(_livePlan ? Icons.view_in_ar : Icons.view_in_ar_outlined),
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
                IconButton.filledTonal(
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
                  onPressed: _openAdvanced,
                  icon: const Icon(Icons.tune_rounded, size: 18),
                  label: const Text('Точно'),
                ),
              ],
            ),
          ),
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
                            onPanStart: _shiftLayout ? _shiftStart : null,
                            onPanUpdate: _shiftLayout ? _shiftUpdate : null,
                            onPanEnd: _shiftLayout ? (_) => _shiftEnd() : null,
                            onPanCancel: _shiftLayout ? _shiftEnd : null,
                            child: CustomPaint(
                              size: _canvasSize,
                              painter: CadPlanPainter(
                                floor: widget.floor, mmToPx: _mmToPx,
                                origin: _origin, showGrid: true,
                                showDimensions: false,
                                projectionOverlay: projected,
                                blueprint:!_livePlan,
                              ),
                            ),
                          ),
                        ),
                        // Keep the marker and arrow in logical screen pixels.
                        if (camera != null)
                          IgnorePointer(child: CustomPaint(
                            painter: FloorFinishPlanOverlayPainter(
                              floor: widget.floor,
                              mmToPx: camera.pixelsPerMm,
                              origin: camera.worldToScreen(Offset.zero, _viewport),
                              selectedFaceKey: _selectedFaceKey,
                              layoutStartMm: settings?.floorLayoutStartXMm != null &&
                                  settings?.floorLayoutStartYMm != null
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
