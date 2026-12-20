import 'dart:convert';
import 'dart:async';
import 'dart:ui' as ui;
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../renderer3d/native_project_scene.dart';
import '../renderer3d/zamer_scene_geometry.dart';
import '../renderer3d/native_elevation_view.dart';
import 'native_project_screen.dart';

import '../widgets/elevation_scale.dart';

import '../design_system/zamer_components.dart';
import '../design_system/zamer_tokens.dart';
import '../models/models.dart';
import '../services/geometry_service.dart';
import '../services/material_catalog.dart';
import '../widgets/drawing_workspace.dart';
import '../widgets/elevation_dimension_overlay.dart';
import '../widgets/elevation_electrical_editor.dart';
import '../widgets/elevation_engineering_overlay.dart';
import '../widgets/elevation_material_editor.dart';
import '../widgets/elevation_object_editor.dart';
import '../widgets/elevation_painter.dart';
import '../widgets/elevation_radiator_overlay.dart';

/// Production wall elevations backed by the same project model as Measure/3D.
///
/// Layers are not exported snapshots. Electrical points, mounted objects,
/// engineering routes and finishes remain live project data and can be edited
/// without leaving the selected elevation.
class LayeredElevationsScreen extends StatefulWidget {
  const LayeredElevationsScreen({
    super.key,
    required this.project,
    required this.floor,
    required this.onChanged,
  });

  final MeasureProject project;
  final FloorPlan floor;
  final Future<void> Function() onChanged;

  @override
  State<LayeredElevationsScreen> createState() =>
      _LayeredElevationsScreenState();
}

class _LayeredElevationsScreenState extends State<LayeredElevationsScreen> {
  int _roomIndex = 0;
  int _wallIndex = 0;
  bool _showOpenings = true;
  bool _showElectrical = true;
  bool _showEngineering = true;
  bool _showObjects = true;
  bool _showMaterials = true;
  bool _visualFinish = NativeProjectScreen.enabled;
  bool _openingProjection = false;
  bool _tools = false;
  bool _dimensions = true;
  final _camera = TransformationController();
  final _strip = ScrollController();

  @override
  void dispose() {
    _camera.dispose();
    _strip.dispose();
    super.dispose();
  }

  void _fit() => _camera.value = Matrix4.identity();

  void _selectWall(int index) {
    _fit();
    setState(() => _wallIndex = index);
    if (_strip.hasClients) {
      final p = _strip.position;
      final target = (index * 114.0 + 69 - p.viewportDimension / 2)
          .clamp(0.0, p.maxScrollExtent).toDouble();
      _strip.animateTo(target, duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic);
    }
  }


  Future<void> _openProjection(RoomFace face, ElevationRun run, double height) async {
    if (_openingProjection) return;
    setState(() => _openingProjection = true);
    try {
      final view = NativeElevationView.fromWall(widget.floor, face, run, height);
      final packet = NativeProjectScene.encode(ZamerSceneGeometry.fromFloor(_displayFloor()), elevation: view);
      await const MethodChannel('ru.zamer/render_lab').invokeMethod<dynamic>('openProjectElevation', packet);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Не удалось открыть проекцию: $e')));
    } finally {
      if (mounted) setState(() => _openingProjection = false);
    }
  }

  Future<void> _changed() async {
    GeometryService.syncRoomMetadata(widget.floor);
    await widget.onChanged();
    if (mounted) setState(() {});
  }

  FloorPlan _displayFloor() {
    final copy = FloorPlan.fromJson(widget.floor.toJson());
    if (!_showOpenings) {
      for (final wall in copy.walls) {
        wall.openings.clear();
      }
    }
    if (!_showElectrical) {
      copy.electricalPoints.clear();
      copy.electricalRuns.clear();
    }
    if (!_showEngineering) copy.serviceRuns.clear();
    if (!_showObjects) copy.planObjects.clear();
    if (!_showMaterials) {
      for (final room in copy.roomMetas) {
        room.materials
          ..wallTile = false
          ..wallTileRunEnabled.clear()
          ..wallMaterialId = 'paint-warm-white'
          ..wallTileMaterialId = 'paint-warm-white';
      }
    }
    GeometryService.syncRoomMetadata(copy);
    return copy;
  }

  Future<void> _pickRoom(List<RoomFace> faces) async {
    if (faces.length < 2) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: ZamerColors.surface,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: ListView.separated(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
          itemCount: faces.length,
          separatorBuilder: (_, __) => const Divider(height: 1),
          itemBuilder: (_, index) {
            final meta = widget.floor.roomMetaByKey(faces[index].key);
            final selected = index == _roomIndex;
            return ListTile(
              leading: Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: selected ? ZamerColors.accent : null,
              ),
              title: Text(meta?.name ?? 'Помещение ${index + 1}'),
              subtitle: Text('${faces[index].areaM2.toStringAsFixed(2)} м²'),
              onTap: () {
                _roomIndex = index;
                _selectWall(0);
                Navigator.pop(sheetContext);
              },
            );
          },
        ),
      ),
    );
  }

  Future<void> _editRoomHeight(RoomFace face, double currentHeight) async {
    var raw = currentHeight.round().toString();
    final value = await showDialog<double>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Высота помещения'),
        content: TextFormField(
          autofocus: true,
          initialValue: raw,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Высота от чистого пола',
            suffixText: 'мм',
          ),
          onChanged: (text) => raw = text,
          onFieldSubmitted: (text) => Navigator.pop(
            dialogContext,
            double.tryParse(text.replaceAll(',', '.')),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(
              dialogContext,
              double.tryParse(raw.replaceAll(',', '.')),
            ),
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
    if (value == null || !value.isFinite || value < 1800 || value > 6000) {
      return;
    }

    final meta = widget.floor.roomMetaByKey(face.key);
    if (meta == null) return;
    final key = 'room:${meta.id}:height';
    final old = widget.floor.dimensionRecords[key];
    if (old == null) {
      widget.floor.dimensionRecords[key] = DimensionRecord(
        valueMm: value,
        source: DimensionSource.manual,
        author: 'Не указан',
        recordedAt: DateTime.now(),
      );
    } else if (old.valueMm != value) {
      old.revise(value, DimensionSource.manual, 'Не указан');
    }
    meta.ceilingHeightMm = value;
    await _changed();
  }

  Widget _layerChip({
    required String label,
    required IconData icon,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) => FilterChip(
    selected: value,
    avatar: Icon(icon, size: 16),
    label: Text(label),
    onSelected: onChanged,
    showCheckmark: false,
    selectedColor: ZamerColors.accent,
    backgroundColor: ZamerColors.surface,
    side: BorderSide(color: value ? ZamerColors.accent : ZamerColors.outline),
    labelStyle: TextStyle(
      color: value ? ZamerColors.accentInk : ZamerColors.textSecondary,
      fontSize: 11,
      fontWeight: FontWeight.w700,
    ),
  );

  @override
  Widget build(BuildContext context) {
    GeometryService.syncRoomMetadata(widget.floor);
    final sourceFaces = GeometryService.roomFaces(widget.floor);
    if (sourceFaces.isEmpty) {
      return const ZEmptyState(
        icon: Icons.view_carousel_outlined,
        title: 'Развёртки появятся после замыкания помещения',
        subtitle:
            'Контур, проёмы, электрика, инженерия, объекты и материалы берутся напрямую из «Замера».',
      );
    }

    if (_roomIndex >= sourceFaces.length) _roomIndex = 0;
    final sourceFace = sourceFaces[_roomIndex];
    final sourceMeta = widget.floor.roomMetaByKey(sourceFace.key);
    final sourceRuns = GeometryService.elevationRuns(widget.floor, sourceFace);
    if (sourceMeta == null || sourceRuns.isEmpty) {
      return const ZEmptyState(
        icon: Icons.view_carousel_outlined,
        title: 'Для помещения нет стен развёртки',
        subtitle: 'Проверь геометрию помещения в «Замере».',
      );
    }
    if (_wallIndex >= sourceRuns.length) _wallIndex = 0;
    final sourceRun = sourceRuns[_wallIndex];
    final wallIds = sourceRun.edges.map((e) => e.wallId).toSet();
    final openings = widget.floor.walls.where((w) => wallIds.contains(w.id))
        .fold<int>(0, (n,w) => n + w.openings.length);
    final points = widget.floor.electricalPoints.where((p) => p.isWallDevice &&
        sourceRun.edges.any((edge) {
          if (edge.wallId != p.wallId) return false;
          final wall = widget.floor.wallById(edge.wallId);
          return wall != null && p.wallSide == (edge.fromNodeId == wall.startNodeId ? 1 : -1);
        })).length;
    final sourceHeight = GeometryService.roomHeightMm(widget.floor, sourceFace);

    final displayFloor = _displayFloor();
    final displayFaces = GeometryService.roomFaces(displayFloor);
    final face = displayFaces.where((f) => f.key == sourceFace.key).firstOrNull;
    if (face == null) return const Center(child: Text('Проверьте контур комнаты'));
    final meta = displayFloor.roomMetaByKey(face.key);
    final runs = GeometryService.elevationRuns(displayFloor, face);
    if (meta == null || runs.isEmpty) {
      return const ZEmptyState(
        icon: Icons.view_carousel_outlined,
        title: 'Развёртка не построена',
        subtitle: 'Обнови геометрию помещения в «Замере».',
      );
    }
    if (_wallIndex >= runs.length) _wallIndex = 0;
    final run = runs[_wallIndex];
    final height = GeometryService.roomHeightMm(displayFloor, face);
    final settings = meta.materials;
    final finish = MaterialCatalog.byId(
      settings.wallTileEnabledFor(run.id)
          ? settings.wallTileMaterialId
          : settings.wallMaterialId,
    );

    String? packet;
    final requestFrame = _visualFinish && NativeProjectScreen.enabled &&
        !sourceRun.isCurved && sourceRun.edges.length == 1;
    if (requestFrame) {
      try {
        packet = NativeProjectScene.encode(ZamerSceneGeometry.fromFloor(displayFloor),
          elevation: NativeElevationView.fromWall(widget.floor, sourceFace, sourceRun, sourceHeight));
      } catch (error) {
        debugPrint('Elevation packet: $error');
      }
    }
    return ColoredBox(
      color: ZamerColors.background,
      child: DrawingWorkspace(
        controls: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
              child: Container(
                constraints: const BoxConstraints(minHeight: 54),
                padding: const EdgeInsets.only(left: 14, right: 6),
                decoration: BoxDecoration(
                  color: ZamerColors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: ZamerColors.outline),
                ),
                child: Row(
                  children: [
                    Semantics(
                      button: true,
                      label: 'Положение стены ${String.fromCharCode(65 + _wallIndex)} на плане',
                      child: InkWell(
                        key: const ValueKey('elevation-wall-locator'),
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => showModalBottomSheet<void>(
                          context: context,
                          showDragHandle: true,
                          useSafeArea: true,
                          builder: (sheet) => SafeArea(top: false, child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
                            child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
                              Text('${sourceMeta.name} · стена ${String.fromCharCode(65 + _wallIndex)}',
                                style: ZamerTypography.h3),
                              const SizedBox(height: 8),
                              const Text('Нажмите на стену или её букву. Стрелка показывает направление взгляда.',
                                style: ZamerTypography.caption, textAlign: TextAlign.center),
                              const SizedBox(height: 12),
                              SizedBox(height: 300, width: double.infinity, child: Builder(builder: (_) {
                                final locator = _WallLocatorPainter(widget.floor, sourceFace, sourceRuns, _wallIndex, large: true);
                                return GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTapUp: (tap) {
                                    final index = locator.pick(tap.localPosition);
                                    if (index == null) return;
                                    Navigator.pop(sheet);
                                    _selectWall(index);
                                  },
                                  child: CustomPaint(painter: locator),
                                );
                              })),
                              Wrap(spacing: 6, children: [
                                for (var i=0; i<sourceRuns.length; i++)
                                  ChoiceChip(selected: i==_wallIndex, showCheckmark: false,
                                    label: Text('Стена ${String.fromCharCode(65+i)}'),
                                    onSelected: (_) {
                                      Navigator.pop(sheet);
                                      _selectWall(i);
                                    }),
                              ]),
                            ])),
                          )),
                        ),
                        child: SizedBox(width: 62, height: 48, child: CustomPaint(
                          painter: _WallLocatorPainter(widget.floor, sourceFace, sourceRuns, _wallIndex))),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: InkWell(
                        onTap: () => _pickRoom(sourceFaces),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              sourceMeta.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ZamerTypography.bodySmall.copyWith(
                                color: ZamerColors.textPrimary,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              '${sourceFace.areaM2.toStringAsFixed(2)} м² • ${sourceRuns.length} стен',
                              maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: ZamerTypography.caption,
                            ),
                          ],
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () =>
                          _editRoomHeight(sourceFace, sourceHeight),
                      icon: const Icon(Icons.height_rounded, size: 17),
                      label: Text('${sourceHeight.round()} мм'),
                    ),
                    IconButton(
                      tooltip: 'Выбрать помещение',
                      onPressed: () => _pickRoom(sourceFaces),
                      icon: const Icon(Icons.keyboard_arrow_down_rounded),
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(
              height: 46,
              child: ListView.builder(
                controller: _strip,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                scrollDirection: Axis.horizontal,
                itemExtent: 114,
                itemCount: sourceRuns.length,
                itemBuilder: (_, index) {
                  final selected = index == _wallIndex;
                  return Semantics(selected: selected, button: true, label: 'Выбрать стену ${String.fromCharCode(65+index)}', child: GestureDetector(
                    onTap: () => _selectWall(index),
                    child: AnimatedContainer(
                      key: ValueKey('wall-tab-$index'),
                      duration: const Duration(milliseconds: 210),
                      margin: const EdgeInsets.only(right: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: BoxDecoration(
                        color: selected ? ZamerColors.accent : ZamerColors.surface,
                        border: Border.all(color: selected ? ZamerColors.accent : ZamerColors.outline),
                        borderRadius: BorderRadius.circular(14)),
                      child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: Text(
                        '${String.fromCharCode(65 + index)}  ${sourceRuns[index].lengthMm.round()} мм',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13,
                          color: selected ? ZamerColors.accentInk : ZamerColors.textSecondary)))),
                    ),
                  ));
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
              child: Row(children: [
                for (final (visual, label, icon) in const [
                  (false, 'Чертёж', Icons.straighten_rounded),
                  (true, 'Отделка', Icons.texture_rounded),
                ]) ...[
                  if (visual) const SizedBox(width: 6),
                  Expanded(child: Material(
                    color: _visualFinish == visual ? ZamerColors.accent : ZamerColors.surface,
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      key: ValueKey('cashmere-elevation-view-$visual'),
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => setState(() => _visualFinish = visual),
                      child: Padding(padding: const EdgeInsets.symmetric(vertical: 9),
                        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Icon(icon, size: 15, color: _visualFinish == visual
                              ? ZamerColors.accentInk : ZamerColors.textSecondary),
                          const SizedBox(width: 6),
                          Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700,
                            color: _visualFinish == visual ? ZamerColors.accentInk : ZamerColors.textSecondary)))),
                        ])),
                    ),
                  )),
                ],
                if (NativeProjectScreen.enabled && !sourceRun.isCurved) ...[
                  const SizedBox(width: 6),
                  Expanded(child: OutlinedButton.icon(
                    onPressed: _openingProjection ? null : () => _openProjection(sourceFace, sourceRun, sourceHeight),
                    icon: const Icon(Icons.view_in_ar_outlined, size: 15),
                    label: const Text('3D-вид'),
                    style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4)),
                  )),
                ],
                IconButton(tooltip: 'Слои и правка', key: const ValueKey('elevation-tools'),
                  onPressed: () => setState(() => _tools = !_tools),
                  color: _tools ? ZamerColors.accent : ZamerColors.textPrimary,
                  icon: Icon(_tools ? Icons.close_rounded : Icons.tune_rounded)),
              ]),
            ),
            AnimatedSize(duration: const Duration(milliseconds: 240), curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: !_tools ? const SizedBox(width: double.infinity) : Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(
              height: 44,
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                scrollDirection: Axis.horizontal,
                children: [
                  _layerChip(label: 'Привязки', icon: Icons.straighten_rounded, value: _dimensions,
                    onChanged: (v) => setState(() => _dimensions = v)),
                  const SizedBox(width: 6),
                  _layerChip(
                    label: 'Проёмы',
                    icon: Icons.door_front_door_outlined,
                    value: _showOpenings,
                    onChanged: (v) => setState(() => _showOpenings = v),
                  ),
                  const SizedBox(width: 6),
                  _layerChip(
                    label: 'Электрика',
                    icon: Icons.electrical_services_outlined,
                    value: _showElectrical,
                    onChanged: (v) => setState(() => _showElectrical = v),
                  ),
                  const SizedBox(width: 6),
                  Tooltip(message: 'Трасс на этаже: ${widget.floor.serviceRuns.length}',
                    child: _layerChip(
                    label: 'Инженерия',
                    icon: Icons.plumbing_outlined,
                    value: _showEngineering,
                    onChanged: (v) => setState(() => _showEngineering = v),
                  )),
                  const SizedBox(width: 6),
                  _layerChip(
                    label: 'Объекты',
                    icon: Icons.chair_alt_outlined,
                    value: _showObjects,
                    onChanged: (v) => setState(() => _showObjects = v),
                  ),
                  const SizedBox(width: 6),
                  _layerChip(
                    label: 'Материалы',
                    icon: Icons.inventory_2_outlined,
                    value: _showMaterials,
                    onChanged: (v) => setState(() => _showMaterials = v),
                  ),
                ],
              ),
            ),
            if (_showElectrical)
              ElevationElectricalEditor(
                face: sourceFace,
                floor: widget.floor,
                run: sourceRun,
                onChanged: _changed,
              ),
            if (_showObjects)
              ElevationObjectEditor(
                floor: widget.floor,
                run: sourceRun,
                onChanged: _changed,
              ),
            if (_showMaterials)
              ElevationMaterialEditor(
                settings: sourceMeta.materials,
                run: sourceRun,
                heightMm: sourceHeight,
                onChanged: _changed,
              ),
              ])),
            const Divider(height: 1, color: ZamerColors.outlineSoft),
          ],
        ),
        drawing: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Container(
            decoration: BoxDecoration(
              color: ZamerColors.surfaceLow,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: ZamerColors.outline),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(fit: StackFit.expand, children: [
              InteractiveViewer(
              transformationController: _camera,
              minScale: .8,
              maxScale: 5,
              boundaryMargin: const EdgeInsets.all(180),
              child: SizedBox.expand(
                child: _WallFrame(packet: packet, builder: (frame, loading) => Stack(
                  fit: StackFit.expand,
                  children: [
                    if (frame != null)
                      Semantics(label: 'Проекция стены ${String.fromCharCode(65+_wallIndex)} готова',
                        child: LayoutBuilder(builder: (_, bounds) {
                          final scale = elevationScale(bounds.biggest, run.lengthMm, height);
                          return Center(child: SizedBox(width: run.lengthMm * scale,
                            height: height * scale, child: RawImage(image: frame,
                              fit: BoxFit.fill, filterQuality: FilterQuality.medium)));
                        }))
                    else if (!loading && _visualFinish && _showMaterials)
                    _ElevationMaterialSurface(
                    _ElevationMaterialSurface(
                      runLengthMm: run.lengthMm,
                      heightMm: height,
                      material: finish,
                    ),
                    CustomPaint(
                      painter: ElevationPainter(
                        floor: displayFloor,
                        face: face,
                        run: run,
                        heightMm: height,
                        settings: settings,
                        drawMaterialFill: false,
                        projection: frame != null || loading,
                        drawBackground: frame == null && !(_visualFinish && _showMaterials),
                      ),
                    ),
                    if (_showObjects && frame == null && !loading)
                      IgnorePointer(
                        child: CustomPaint(
                          painter: ElevationRadiatorOverlayPainter(
                            floor: displayFloor,
                            face: face,
                            run: run,
                            heightMm: height,
                          ),
                        ),
                      ),
                    if (_showEngineering)
                      IgnorePointer(
                        child: CustomPaint(
                          painter: ElevationEngineeringOverlayPainter(
                            floor: displayFloor,
                            face: face,
                            run: run,
                            heightMm: height,
                          ),
                        ),
                      ),
                    if (_dimensions)
                    IgnorePointer(
                      child: CustomPaint(
                        painter: ElevationDimensionOverlayPainter(
                          floor: displayFloor,
                          face: face,
                          run: run,
                          heightMm: height,
                        ),
                      ),
                    ),
                    if (loading)
                      const Center(child: SizedBox.square(dimension: 26,
                        child: CircularProgressIndicator(strokeWidth: 2, color: ZamerColors.accent))),
                    if (!loading && frame == null && requestFrame)
                      Positioned(bottom: 3, left: 0, right: 0, child: Text(
                        '3D недоступно · показана схема', textAlign: TextAlign.center,
                        style: ZamerTypography.caption)),
                  ],
                )),
              ),
            ),
              Positioned(top: 5, right: 6, child: IconButton.filledTonal(
                tooltip: 'Вписать стену', onPressed: _fit,
                icon: const Icon(Icons.fit_screen_rounded, size: 19))),
              Positioned(top: 10, left: 12, child: IgnorePointer(child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: Text('Стена ${String.fromCharCode(65 + _wallIndex)}',
                  key: ValueKey(sourceRun.id), style: ZamerTypography.h4.copyWith(color: ZamerColors.accent))))),
            ]),
          ),
        ),
        details: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          child: Row(
            children: [
              Expanded(
                child: _InfoCard(
                  icon: Icons.inventory_2_outlined,
                  title: _showMaterials ? finish.name : 'Материал скрыт',
                  subtitle: '${run.lengthMm.round()} × ${height.round()} мм',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _InfoCard(
                  icon: Icons.architecture_rounded,
                  title: 'На стене ${String.fromCharCode(65+_wallIndex)}',
                  subtitle: 'Точек $points · проёмов $openings',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WallLocatorPainter extends CustomPainter {
  _WallLocatorPainter(this.floor, this.face, this.runs, this.selected, {this.large = false});
  final _segments = <(Offset,Offset,int)>[];
  int? pick(Offset p) {
    var best = 24.0;
    int? result;
    for (final (a,b,i) in _segments) {
      final v = b-a;
      final t = v.distanceSquared == 0 ? 0.0 :
          (((p-a).dx*v.dx+(p-a).dy*v.dy)/v.distanceSquared).clamp(0.0,1.0).toDouble();
      final distance = (p-(a+v*t)).distance;
      if (distance < best) { best = distance; result = i; }
    }
    return result;
  }
  final FloorPlan floor;
  final RoomFace face;
  final List<ElevationRun> runs;
  final int selected;
  final bool large;

  @override
  void paint(Canvas canvas, Size size) {
    _segments.clear();
    if (floor.nodes.isEmpty || size.isEmpty || runs.isEmpty) return;
    final minX = floor.nodes.map((n) => n.xMm).reduce(math.min);
    final maxX = floor.nodes.map((n) => n.xMm).reduce(math.max);
    final minY = floor.nodes.map((n) => n.yMm).reduce(math.min);
    final maxY = floor.nodes.map((n) => n.yMm).reduce(math.max);
    final pad = large ? 28.0 : 4.0;
    final scale = math.min(math.max(1.0, size.width - 2*pad) / math.max(1.0, maxX-minX),
        math.max(1.0, size.height - 2*pad) / math.max(1.0, maxY-minY));
    Offset p(double x, double y) => Offset(size.width/2+(x-(minX+maxX)/2)*scale,
        size.height/2+(y-(minY+maxY)/2)*scale);
    final polygon = face.innerPolygon;
    if (polygon.length >= 3) {
      final path = Path()..moveTo(p(polygon.first.x, polygon.first.y).dx, p(polygon.first.x, polygon.first.y).dy);
      for (final pt in polygon.skip(1)) { final q = p(pt.x, pt.y); path.lineTo(q.dx, q.dy); }
      canvas.drawPath(path..close(), Paint()..color = ZamerColors.accent.withValues(alpha: .16));
    }
    for (final wall in floor.walls) {
      final a = floor.nodeById(wall.startNodeId), b = floor.nodeById(wall.endNodeId);
      if (a == null || b == null) continue;
      canvas.drawLine(p(a.xMm,a.yMm),p(b.xMm,b.yMm), Paint()
        ..color = ZamerColors.textMuted..strokeWidth = large ? 2 : 1);
    }
    for (var i = 0; i < runs.length; i++) {
      final active = selected == i;
      Offset? target;
      for (final edge in runs[i].edges) {
        final wall = floor.wallById(edge.wallId);
        if (wall == null) continue;
        final a = floor.nodeById(wall.startNodeId), b = floor.nodeById(wall.endNodeId);
        if (a == null || b == null) continue;
        final x = p(a.xMm,a.yMm), y = p(b.xMm,b.yMm);
        if (large) _segments.add((x,y,i));
        target ??= (x+y)/2;
        if (active) canvas.drawLine(x,y,Paint()..color=ZamerColors.accent..strokeWidth=large?5:3..strokeCap=StrokeCap.round);
      }
      if (target == null) continue;
      final center = p(face.centroid.x, face.centroid.y);
      final delta = target - center;
      if (active && delta.distance > 3) {
        final v = delta / delta.distance;
        final a = target - v * (large ? 22 : 8);
        final tip = target - v * (large ? 6 : 2);
        final normal = Offset(-v.dy, v.dx);
        final brush = Paint()..color = ZamerColors.accent..strokeWidth = large?2:1;
        canvas.drawLine(a,tip,brush);
        canvas.drawLine(tip,tip-v*(large?6:3)+normal*(large?4:2),brush);
        canvas.drawLine(tip,tip-v*(large?6:3)-normal*(large?4:2),brush);
      }
      if (large) {
        final label = TextPainter(text: TextSpan(text: String.fromCharCode(65+i),
          style: TextStyle(color: active ? ZamerColors.accent : ZamerColors.textPrimary,
            fontWeight: FontWeight.w800,fontSize: 13)),textDirection: TextDirection.ltr)..layout();
        final pos = delta.distance > 0 ? target + delta/delta.distance*12 : target;
        _segments.add((pos,pos,i));
        label.paint(canvas,pos-Offset(label.width/2,label.height/2));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _WallLocatorPainter oldDelegate) => true;
}

class _ElevationMaterialSurface extends StatelessWidget {
  const _ElevationMaterialSurface({
    required this.runLengthMm,
    required this.heightMm,
    required this.material,
  });

  final double runLengthMm;
  final double heightMm;
  final VisualMaterialPreset material;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final size = constraints.biggest;
      if (!size.width.isFinite ||
          !size.height.isFinite ||
          runLengthMm <= 0 ||
          heightMm <= 0) {
        return const SizedBox.shrink();
      }
      final scale = elevationScale(size, runLengthMm, heightMm);
      final width = runLengthMm * scale;
      final height = heightMm * scale;
      final left = (size.width - width) / 2;
      final top = (size.height - height) / 2;
      return Stack(
        children: [
          Positioned(
            left: left,
            top: top,
            width: width,
            height: height,
            child: ClipRect(
              child: ColoredBox(
                color: material.color,
                child: material.textureAsset == null
                    ? const SizedBox.expand()
                    : Image.asset(
                        material.textureAsset!,
                        fit: BoxFit.cover,
                        repeat: ImageRepeat.repeat,
                        filterQuality: FilterQuality.high,
                        errorBuilder: (_, __, ___) => const SizedBox.expand(),
                      ),
              ),
            ),
          ),
        ],
      );
    },
  );
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 66),
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: ZamerColors.surface,
      borderRadius: BorderRadius.circular(11),
      border: Border.all(color: ZamerColors.outline),
    ),
    child: Row(
      children: [
        Icon(icon, color: ZamerColors.accent, size: 20),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: ZamerTypography.caption.copyWith(
                  color: ZamerColors.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 2),
              Text(subtitle, style: ZamerTypography.caption),
            ],
          ),
        ),
      ],
    ),
  );
}


/// Keep only the last three wall images in the active elevation workspace.
/// The full scene packet identifies both the camera and every visible layer.
class _WallFrame extends StatefulWidget {
  const _WallFrame({required this.packet, required this.builder});
  final String? packet;
  final Widget Function(ui.Image?, bool) builder;
  @override
  State<_WallFrame> createState() => _WallFrameState();
}

class _WallFrameState extends State<_WallFrame> {
  final _frames = <String, ui.Image>{};
  Timer? _timer;
  bool _loading = false;
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(_WallFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.packet != widget.packet) _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    final revision = ++_revision;
    final packet = widget.packet;
    _loading = packet != null && !_frames.containsKey(packet);
    if (!_loading || packet == null) return;
    _timer = Timer(const Duration(milliseconds: 110), () => _render(packet, revision));
  }

  Future<void> _render(String packet, int revision) async {
    try {
      final view = jsonDecode(packet)['elevationView'];
      final width = (view['width'] as num).toDouble();
      final height = (view['height'] as num).toDouble();
      final density = 1200 / math.max(width, height);
      final w = math.max(1, (width * density).round());
      final h = math.max(1, (height * density).round());
      final bytes = await const MethodChannel('ru.zamer/render_lab')
          .invokeMethod<Uint8List>('renderPlanProjection', {
            'scene': packet, 'width': w, 'height': h,
          });
      if (!mounted || revision != _revision) return;
      if (bytes == null || bytes.length != w*h*4) throw StateError('Invalid elevation frame');
      final ready = Completer<ui.Image>();
      ui.decodeImageFromPixels(bytes, w, h, ui.PixelFormat.rgba8888, ready.complete);
      final frame = await ready.future;
      if (!mounted || revision != _revision) {
        frame.dispose();
        return;
      }
      _frames[packet] = frame;
      if (_frames.length > 3) _frames.remove(_frames.keys.first)?.dispose();
    } catch (error) {
      debugPrint('Elevation frame: $error');
    } finally {
      if (mounted && revision == _revision) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => widget.builder(_frames[widget.packet], _loading);

  @override
  void dispose() {
    _timer?.cancel();
    for (final image in _frames.values) { image.dispose(); }
    super.dispose();
  }
}
