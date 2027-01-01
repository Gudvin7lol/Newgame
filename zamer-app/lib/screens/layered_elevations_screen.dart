import '../widgets/workspace_back.dart';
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
    this.onUndo, this.onRedo, this.onCheck, this.onMore, this.onFocusChanged,
  });

  final ValueChanged<bool>? onFocusChanged;
  final VoidCallback? onUndo, onRedo, onCheck, onMore;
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
  bool _expanded = false;
  void _focus(bool value) {
    _fit();
    setState(()=>_expanded=value);
    widget.onFocusChanged?.call(value);
  }
  double _step = 92;
  double _direction = 1;
  double _drag = 0;
  bool _swipe = false;
  bool _zoomed = false;
  Offset _zoomAnchor=Offset.zero;
  final _shift = ValueNotifier<double>(0);
  final _previews = _PreviewQueue();
  Duration get motion => Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 360);
  bool _dimensions = true;
  final _camera = TransformationController();
  final _strip = ScrollController();

  @override
  void dispose() {
    _previews.dispose();
    _shift.dispose();
    _camera.dispose();
    _strip.dispose();
    super.dispose();
  }

  void _fit() {
    _camera.value = Matrix4.identity();
    if (_zoomed) setState(() => _zoomed = false);
  }

  void _selectWall(int index, {double? direction}) {
    _direction = direction ?? (index < _wallIndex ? -1 : 1);
    _fit();
    setState(() => _wallIndex = index);
    if (_strip.hasClients && motion != Duration.zero) {
      final p = _strip.position;
      final target = ((index + .5) * _step - p.viewportDimension / 2)
          .clamp(0.0, p.maxScrollExtent).toDouble();
      _strip.animateTo(target, duration: motion, curve: Curves.easeOutCubic);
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

    final letter = String.fromCharCode(65 + _wallIndex);
    final gross = sourceRun.lengthMm * sourceHeight / 1000000;
    final holes=sourceRun.edges.fold<double>(0,(sum,e){
      final wall=widget.floor.wallById(e.wallId);
      if(wall==null)return sum;
      return sum+wall.openings.fold<double>(0,(v,o)=>v+GeometryService.openingAreaOnFaceM2(widget.floor,sourceFace,e,o));
    });
    String area(double v) => '${v.toStringAsFixed(2).replaceAll('.', ',')} м²';
    String? baseScene;
    String? packetFor(ElevationRun wall) {
      if (!NativeProjectScreen.enabled || wall.isCurved || wall.edges.length != 1) return null;
      try {
        baseScene ??= NativeProjectScene.encode(ZamerSceneGeometry.fromFloor(displayFloor));
        final camera = NativeElevationView.fromWall(widget.floor, sourceFace, wall, sourceHeight);
        return '{"elevationView":${jsonEncode(camera)},${baseScene!.substring(1)}';
      } catch (error) {
        debugPrint('Elevation packet: $error');
        return null;
      }
    }
    final packet = packetFor(sourceRun);
    final small = MediaQuery.sizeOf(context).height < 745;
    final duration = motion;
    final wallKey = (sourceFace.key,sourceRun.id);
    void locator() {
      showModalBottomSheet<void>(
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
                        );
    }
    Widget action(String name, IconData icon, VoidCallback? tap, {bool active=false}) =>
        _Press(IconButton(tooltip:name, onPressed:tap, icon:AnimatedSwitcher(duration:duration,child:Icon(icon,key:ValueKey(icon),size:20)),
          style: IconButton.styleFrom(
            foregroundColor:active ? ZamerColors.accentInk : ZamerColors.accent,
            backgroundColor:active ? ZamerColors.accent : ZamerColors.surface,
            side:BorderSide(color:active ? ZamerColors.accent : ZamerColors.outline),
            shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(13)))));
    final sheetMotion = duration == Duration.zero ? AnimationStyle.noAnimation :
        const AnimationStyle(duration:Duration(milliseconds:390),reverseDuration:Duration(milliseconds:245));
    void tools() {
      showModalBottomSheet<void>(context:context,showDragHandle:true,useSafeArea:true,
        isScrollControlled:true,sheetAnimationStyle:sheetMotion,backgroundColor:ZamerColors.surface,
        builder:(sheet)=>SafeArea(top:false,child:StatefulBuilder(builder:(ctx,refresh){
          void change(VoidCallback apply) {
            if(mounted) setState(apply);
            if(ctx.mounted) refresh((){});
          }
          return SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:<Widget>[
            Padding(padding:const EdgeInsets.symmetric(horizontal:16),child:Row(children:[
              Expanded(child:Text('Слои и правка · $letter',style:ZamerTypography.h3)),
              IconButton(onPressed:()=>Navigator.pop(sheet),icon:const Icon(Icons.close))
            ])),
            Padding(padding:const EdgeInsets.symmetric(horizontal:12), child:Wrap(spacing:6, children:<Widget>[
                  _layerChip(label: 'Привязки', icon: Icons.straighten_rounded, value: _dimensions,
                    onChanged: (v) => change(() => _dimensions = v)),
                  _layerChip(
                    label: 'Проёмы',
                    icon: Icons.door_front_door_outlined,
                    value: _showOpenings,
                    onChanged: (v) => change(() => _showOpenings = v),
                  ),
                  _layerChip(
                    label: 'Электрика',
                    icon: Icons.electrical_services_outlined,
                    value: _showElectrical,
                    onChanged: (v) => change(() => _showElectrical = v),
                  ),
                  Tooltip(message: 'Трасс на этаже: ${widget.floor.serviceRuns.length}',
                    child: _layerChip(
                    label: 'Инженерия',
                    icon: Icons.plumbing_outlined,
                    value: _showEngineering,
                    onChanged: (v) => change(() => _showEngineering = v),
                  )),
                  _layerChip(
                    label: 'Объекты',
                    icon: Icons.chair_alt_outlined,
                    value: _showObjects,
                    onChanged: (v) => change(() => _showObjects = v),
                  ),
                  _layerChip(
                    label: 'Материалы',
                    icon: Icons.inventory_2_outlined,
                    value: _showMaterials,
                    onChanged: (v) => change(() => _showMaterials = v),
                  ),
            ].asMap().entries.map((item)=>_StepIn(item.key,_Press(item.value))).toList())),
            const Divider(),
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
                onChanged: () async { await _changed(); if (ctx.mounted) refresh((){}); },
              ),
            ListTile(leading:const Icon(Icons.height),title:const Text('Высота помещения'),
              trailing:Text('${sourceHeight.round()} мм'),
              onTap:(){Navigator.pop(sheet);_editRoomHeight(sourceFace, sourceHeight);}),
            if(NativeProjectScreen.enabled && !sourceRun.isCurved && sourceRun.edges.length==1)
              ListTile(leading:const Icon(Icons.view_in_ar_outlined), title:const Text('3D-вид'),
                onTap:(){Navigator.pop(sheet);_openProjection(sourceFace,sourceRun,sourceHeight);}),
            Row(mainAxisAlignment:MainAxisAlignment.spaceEvenly,children:[
              action('Отменить',Icons.undo_rounded,widget.onUndo==null?null:(){Navigator.pop(sheet);widget.onUndo!();}),
              action('Повторить',Icons.redo_rounded,widget.onRedo==null?null:(){Navigator.pop(sheet);widget.onRedo!();}),
              if(widget.onCheck!=null) action('Проверка обмера',Icons.fact_check_outlined,(){Navigator.pop(sheet);widget.onCheck!();}),
              if(widget.onMore!=null) action('Действия проекта',Icons.more_horiz,(){Navigator.pop(sheet);widget.onMore!();}),
            ]),
            const SizedBox(height:14),
          ].asMap().entries.map((item)=>item.key<3?item.value:_StepIn(item.key+2,item.value)).toList()));
        })));
    }
    void materialDetails() {
      showModalBottomSheet<void>(context:context,showDragHandle:true,
        sheetAnimationStyle:sheetMotion,isScrollControlled:true,useSafeArea:true,
        backgroundColor:ZamerColors.surface,
        builder:(sheet)=>SafeArea(top:false,child:SingleChildScrollView(padding:const EdgeInsets.fromLTRB(18,0,18,16),
          child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:<Widget>[
            Row(children:[
              Container(width:40,height:40,decoration:BoxDecoration(
                color:finish.color,borderRadius:BorderRadius.circular(12),
                image:finish.textureAsset==null?null:DecorationImage(image:AssetImage(finish.textureAsset!),
                  fit:BoxFit.cover,onError:(_,_){}))),
              const SizedBox(width:12),
              Expanded(child:Text('Стена $letter · ${finish.name}',style:ZamerTypography.h3))
            ]),
            const SizedBox(height:10),
            for(final item in [
              ('Габариты','${sourceRun.lengthMm.round()} × ${sourceHeight.round()} мм'),
              ('Площадь стены',area(gross)),('Проёмы · $openings',area(holes)),
              ('Без проёмов',area(math.max(0.0,gross-holes))),('Электроточки','$points')
            ]) Padding(padding:const EdgeInsets.symmetric(vertical:7),child:Row(children:[
              Expanded(child:Text(item.$1)),Text(item.$2,style:ZamerTypography.h4)
            ])),
            const SizedBox(height:12),
            _Press(FilledButton(onPressed:(){Navigator.pop(sheet);tools();},child:const Text('Слои и правка'))),
          ].asMap().entries.map((item)=>_StepIn(item.key,item.value)).toList()))));
    }


    Widget enter(Widget child, double delay) => TweenAnimationBuilder<double>(
      duration: duration==Duration.zero ? duration : const Duration(milliseconds:540),
      tween:Tween(begin:0.0,end:1.0),curve:Interval(delay,1,curve:Curves.easeOutCubic),
      builder:(_,v,c)=>Opacity(opacity:v,child:Transform.translate(offset:Offset(0,12*(1-v)),child:c)),child:child);
    Widget toolbar() => enter(Padding(padding:EdgeInsets.fromLTRB(13,small?4:10,13,9),child:Column(mainAxisSize:MainAxisSize.min,children:[
      ...[
        Row(children:[
          action('Назад', Icons.arrow_back_ios_new_rounded,()=>Navigator.maybePop(context)),
          const SizedBox(width:10),
          Expanded(child:InkWell(onTap:()=>_pickRoom(sourceFaces),child:Column(
            crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text('Развёртки',style:ZamerTypography.h2),
              Row(children:[
                Flexible(child:Text('${sourceMeta.name} · ${area(sourceFace.areaM2)} · ${widget.floor.name}',
                  maxLines:1,overflow:TextOverflow.ellipsis,style:ZamerTypography.caption)),
                if(sourceFaces.length>1) const Icon(Icons.expand_more,size:16,color:ZamerColors.accent)
              ])
            ]))),
          const SizedBox(width:6),
          Semantics(label:'Положение стены $letter на плане',button:true,child:InkWell(
            key:const ValueKey('elevation-wall-locator'),onTap:locator,child:Container(
              width:65,height:47,padding:const EdgeInsets.all(2),
              decoration:_surfaceBox(), child:CustomPaint(painter:_WallLocatorPainter(widget.floor,sourceFace,sourceRuns,_wallIndex))))),
        ]),
        SizedBox(height:small?6:12),
      ],
      Row(children:[
        Expanded(child:Container(height:43,padding:const EdgeInsets.all(3),decoration:_surfaceBox(),child:Stack(children:[
          AnimatedAlign(duration:duration,curve:Curves.easeOutCubic,
            alignment:_visualFinish?Alignment.centerLeft:Alignment.centerRight,
            child:FractionallySizedBox(widthFactor:.5,heightFactor:1,
              child:DecoratedBox(decoration:BoxDecoration(borderRadius:BorderRadius.circular(10),
                gradient:const LinearGradient(colors:[Color(0xfff4d8b7),Color(0xffe0b68f)]))))),
          Row(children:[for(final (visual,label,icon) in const [
            (true,'Отделка',Icons.grid_view_rounded),(false,'Чертёж',Icons.architecture_rounded)
          ]) Expanded(child:_Press(InkWell(key:ValueKey('cashmere-elevation-view-$visual'),
              onTap:()=>setState(()=>_visualFinish=visual),
              child:Center(child:FittedBox(fit:BoxFit.scaleDown,child:Row(mainAxisSize:MainAxisSize.min,children:[
                Icon(icon,size:17,color:_visualFinish==visual?ZamerColors.accentInk:ZamerColors.textSecondary),
                const SizedBox(width:4),
                Text(label,style:TextStyle(fontSize:13,fontWeight:FontWeight.w700,
                  color:_visualFinish==visual?ZamerColors.accentInk:ZamerColors.textSecondary))
              ]))))))]),
        ]))),
        const SizedBox(width:6),
        action('Размеры',Icons.straighten_rounded,()=>setState(()=>_dimensions=!_dimensions),active:_dimensions),
        const SizedBox(width:4),
        KeyedSubtree(key:const ValueKey('elevation-tools'),child:action('Слои и правка',Icons.layers_outlined,tools)),
      ]),
    ])),0);

    Widget gallery() => enter(Padding(padding:const EdgeInsets.fromLTRB(13,0,13,8),
      child:Column(mainAxisSize:MainAxisSize.min,children:[
        SizedBox(height:small?34:40,child:Row(children:[
          Expanded(child:AnimatedSwitcher(duration:duration,child:Align(key:ValueKey(wallKey),alignment:Alignment.centerLeft,
            child:Semantics(label:'На стене $letter',child:Text('Стена $letter',style:ZamerTypography.h3))))),
          TextButton.icon(onPressed:locator,icon:const Icon(Icons.map_outlined,size:16),label:const Text('На плане')),
        ])),
        SizedBox(height:small?68:86,child:LayoutBuilder(builder:(_,box){
          _step = box.maxWidth / math.min(4,sourceRuns.length);
          final strip=ListView.builder(controller:_strip,scrollDirection:Axis.horizontal,itemExtent:_step,
            itemCount:sourceRuns.length,itemBuilder:(_,index){
              final wall=sourceRuns[index];
              final selected=index==_wallIndex;
              final label=String.fromCharCode(65+index);
              return enter(Semantics(label:'Выбрать стену $label',selected:selected,button:true,
                child:_Press(GestureDetector(onTap:()=>_selectWall(index),
                child:AnimatedContainer(key:ValueKey('wall-tab-$index'),duration:duration,curve:Curves.easeOutCubic,
                  padding:const EdgeInsets.all(4),margin:const EdgeInsets.symmetric(horizontal:3),
                  decoration:BoxDecoration(
                    color:selected?const Color(0xff47362a):ZamerColors.surface,borderRadius:BorderRadius.circular(14),
                    border:Border.all(color:selected && sourceRuns.length>4?ZamerColors.accent:ZamerColors.outline,width:1.3)),
                  child:Column(children:[
                    Expanded(child:ClipRRect(borderRadius:BorderRadius.circular(9),child:Stack(fit:StackFit.expand,children:[
                      AnimatedOpacity(duration:duration,opacity:selected?1:.72,
                        child:_WallFrame(packet:packetFor(wall),queue:_previews,builder:(image,loading,_){
                          return AnimatedSwitcher(duration:duration,child:loading?
                            const SizedBox.expand(child:ColoredBox(color:Color(0xff3c332c),child:Center(
                              child:Icon(Icons.panorama_horizontal_outlined,color:ZamerColors.textMuted,size:18)))):image==null?
                            SizedBox.expand(child:FittedBox(fit:BoxFit.cover,
                              child:SizedBox(width:wall.lengthMm*.12+98,height:sourceHeight*.12+116,
                                child:CustomPaint(painter:ElevationPainter(floor:displayFloor,face:face,
                                  run:runs[index],heightMm:height,settings:settings,badge:false,dimensionProgress:0)))))
                            : SizedBox.expand(key:ValueKey(image),child:RawImage(image:image,fit:BoxFit.cover)));
                        })),
                      Positioned(top:3,left:3,child:AnimatedContainer(duration:duration,
                        padding:const EdgeInsets.symmetric(horizontal:6,vertical:2),
                        decoration:BoxDecoration(borderRadius:BorderRadius.circular(6),
                          color:selected?ZamerColors.accent:const Color(0xd9201a15)),
                        child:Text(label,style:TextStyle(fontWeight:FontWeight.w800,fontSize:11,
                          color:selected?ZamerColors.accentInk:ZamerColors.textPrimary)))),
                    ]))),
                    const SizedBox(height:3),
                    FittedBox(child:Text('${wall.lengthMm.round()} мм',style:TextStyle(fontWeight:FontWeight.w700,
                      fontSize:11,color:selected?ZamerColors.accent:ZamerColors.textSecondary))),
                  ]))))),.15+.09*(index%4));
            });
          if (sourceRuns.length>4) return strip;
          return Stack(fit:StackFit.expand,children:[
            strip,
            AnimatedPositioned(
              duration:duration,curve:Curves.easeOutCubic,
              left:_wallIndex*_step+3,top:0,bottom:0,width:_step-6,
              child:IgnorePointer(child:DecoratedBox(decoration:BoxDecoration(
                borderRadius:BorderRadius.circular(14),
                border:Border.all(color:ZamerColors.accent,width:1.3),
                boxShadow:const [BoxShadow(color:Color(0x10edc59b),blurRadius:8)]
              ))))
          ]);
        })),
        const SizedBox(height:9),
        _Press(InkWell(onTap:materialDetails,child:Container(padding:EdgeInsets.all(small?7:10),decoration:_surfaceBox(),
          child:Row(children:[
            AnimatedContainer(duration:duration,width:36,height:36,decoration:BoxDecoration(
              color:_showMaterials?finish.color:ZamerColors.surfaceHigh,borderRadius:BorderRadius.circular(10),
              image:_showMaterials && finish.textureAsset!=null ? DecorationImage(image:AssetImage(finish.textureAsset!),
                fit:BoxFit.cover,onError:(_,_){}):null)),
            const SizedBox(width:10),
            Expanded(child:AnimatedSwitcher(duration:duration,child:Column(key:ValueKey(wallKey),crossAxisAlignment:CrossAxisAlignment.start,
              children:[
                SizedBox(width:double.infinity,child:Text(_showMaterials?finish.name:'Материал скрыт',maxLines:1,
                  overflow:TextOverflow.ellipsis,style:ZamerTypography.h4)),
                Text('${area(math.max(0.0,gross-holes))} без проёмов · $points точ. · $openings проём.',
                  overflow:TextOverflow.ellipsis,maxLines:1,style:ZamerTypography.caption)
              ]))),
            const Icon(Icons.chevron_right_rounded,color:ZamerColors.accent)
          ])))),
      ])),.12);


    Widget wallView(ui.Image? frame, bool loading, ui.Image? preview) {
      Widget layer(bool visual) => Stack(fit:StackFit.expand,children:[
        if(visual && (frame!=null || loading))
          LayoutBuilder(builder:(_,bounds){
            final scale=elevationScale(bounds.biggest,run.lengthMm,height);
            return Center(child:SizedBox(width:run.lengthMm*scale,height:height*scale,
              child:Stack(fit:StackFit.expand,children:[
                if(preview!=null)
                  RawImage(image:preview,fit:BoxFit.fill,filterQuality:FilterQuality.medium)
                else
                  const DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(
                    colors:[Color(0xff39312b),Color(0xff241f1b)],
                    begin:Alignment.topLeft,end:Alignment.bottomRight))),
                if(frame!=null)
                  TweenAnimationBuilder<double>(key:ValueKey(frame),duration:duration,
                    tween:Tween(begin:0.0,end:1.0),curve:Curves.easeOutCubic,
                    builder:(_,opacity,child)=>Opacity(opacity:opacity,child:child),
                    child:RawImage(image:frame,fit:BoxFit.fill,filterQuality:FilterQuality.medium)),
              ])));
          })
        else if(visual && _showMaterials)
          _ElevationMaterialSurface(runLengthMm:run.lengthMm,heightMm:height,material:finish),
        TweenAnimationBuilder<double>(
          key:ValueKey((wallKey,_dimensions,visual)),duration:duration==Duration.zero?duration:const Duration(milliseconds:560),
          tween:Tween(begin:0.0,end:_dimensions?1.0:0.0),curve:Curves.easeOutCubic,
          builder:(_,v,_)=>CustomPaint(painter:ElevationPainter(
            floor:displayFloor,face:face,run:run,heightMm:height,settings:settings,
            drawMaterialFill: false, projection: visual && (frame != null || loading), badge: false,
            dimensionProgress:v,drawBackground:false))),
        if (_showObjects && (!visual || (frame==null && !loading)))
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
      ]);
      return Semantics(label:frame!=null && _visualFinish?'Проекция стены $letter готова':'Стена $letter',
        child:Stack(fit:StackFit.expand,children:[
          TweenAnimationBuilder<double>(duration:duration==Duration.zero?duration:const Duration(milliseconds:540),
            tween:Tween(end:_visualFinish?0.0:1.0),curve:Curves.easeInOutCubic,
            builder:(_,t,_) {
              if(t==0) return layer(true);
              if(t==1) return layer(false);
              return LayoutBuilder(builder:(_,box)=>Stack(fit:StackFit.expand,children:[
                ClipRect(clipper:_Reveal(t,false),child:layer(true)),
                ClipRect(clipper:_Reveal(t,true),child:layer(false)),
                Positioned(left:box.maxWidth*t,top:18,bottom:18,width:1.6,
                  child:const DecoratedBox(decoration:BoxDecoration(color:Color(0xffffe7cd),
                    boxShadow:[BoxShadow(color:ZamerColors.accent,blurRadius:10,spreadRadius:2)])))
              ]));
            }),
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
          if (loading && _visualFinish) const Positioned(top:8,left:12,right:12,
            child:LinearProgressIndicator(minHeight:2,color:ZamerColors.accent)),
          if (!loading && frame==null && packet!=null && _visualFinish)
            const Positioned(bottom:2,left:0,right:0,child:Text('3D недоступно · показана схема',
              textAlign:TextAlign.center,style:TextStyle(fontSize:11))),
        ]));
    }
    return BackStep(BackLevel.panel,action:_zoomed?_fit:_expanded?()=>_focus(false):null,
      child:ColoredBox(color:ZamerColors.background,child:DrawingWorkspace(
      focused:_expanded,
      controls:_Fold(_expanded,toolbar(),fromTop:true),
      details:_Fold(_expanded,gallery()),
      drawing:DecoratedBox(decoration:const BoxDecoration(color:Color(0xff171411),
        border:Border.symmetric(horizontal:BorderSide(color:Color(0xff3d342d)))),
        child:ClipRect(child:Stack(fit:StackFit.expand,children:[
          const CustomPaint(painter:_Paper()),
          ValueListenableBuilder<double>(valueListenable:_shift,
            builder:(_,offset,child)=>AnimatedContainer(
              duration:offset==0?duration:Duration.zero,curve:Curves.easeOutCubic,
              transform:Matrix4.translationValues(offset,0,0),child:child),
            child:GestureDetector(
              onDoubleTapDown:(d)=>_zoomAnchor=d.localPosition,
              onDoubleTap:(){
                if(_zoomed){_fit();return;}
                final anchor=_zoomAnchor;
                _camera.value=Matrix4.diagonal3Values(2,2,1)..setTranslationRaw(-anchor.dx,-anchor.dy,0);
                setState(()=>_zoomed=true);
              },
              child:InteractiveViewer(transformationController:_camera,minScale:1,maxScale:5,
              boundaryMargin:const EdgeInsets.all(180),panEnabled:_zoomed,
              onInteractionStart:(details){
                _swipe=details.pointerCount==1 && _camera.value.getMaxScaleOnAxis()<=1.001;
                _drag=0;
              },
              onInteractionUpdate:(details){
                if(details.pointerCount>1 || details.scale!=1){
                  _swipe=false;
                  _shift.value=0;
                }
                if(_swipe){
                  _drag+=details.focalPointDelta.dx;
                  _fit();
                  _shift.value=(_drag*.36).clamp(-92.0,92.0).toDouble();
                }
              },
              onInteractionEnd:(details){
                _shift.value=0;
                if(!_swipe){
                  final zoom = _camera.value.getMaxScaleOnAxis()>1.001;
                  if (zoom!=_zoomed) setState(()=>_zoomed=zoom);
                  return;
                }
                _swipe=false;
                _fit();
                if(_drag.abs()>46 && sourceRuns.length>1){
                  final step=_drag<0?1:-1;
                  _selectWall((_wallIndex+step)%sourceRuns.length,direction:step.toDouble());
                }
              },
              child:SizedBox.expand(child:TweenAnimationBuilder<double>(
                key:const ValueKey('elevation-canvas'),tween:Tween(begin:0.0,end:1.0),
                duration:duration,curve:Curves.easeOutCubic,
                builder:(_,v,child)=>Opacity(opacity:v,child:child),
                child:_WallFrame(packet:packet,previewSource:_previews,builder:(frame,loading,preview)=>TweenAnimationBuilder<double>(
                  key:ValueKey(wallKey),tween:Tween(begin:0.0,end:1.0),duration:duration,curve:Curves.easeOutCubic,
                  builder:(_,v,c)=>Opacity(opacity:v,child:FractionalTranslation(translation:Offset(_direction*.26*(1-v),0),child:c)),
                  child:wallView(frame,loading,preview)))))))),
          Positioned(bottom:3,right:4,child:action(_expanded?'Свернуть':'Во весь экран',
            _expanded?Icons.fullscreen_exit_rounded:Icons.fullscreen_rounded,(){
              _focus(!_expanded);
            })),
          Positioned(top:3,right:4,child:ValueListenableBuilder<Matrix4>(valueListenable:_camera,
            builder:(_,m,_)=>m.getMaxScaleOnAxis()>1.001?
              action('Вписать стену',Icons.fit_screen_rounded,_fit):const SizedBox.shrink())),
        ]))),
    )));
  }
}

BoxDecoration _surfaceBox()=>BoxDecoration(
  gradient:const LinearGradient(colors:[Color(0xff372e27),Color(0xff241f1b)],
    begin:Alignment.topLeft,end:Alignment.bottomRight),
  borderRadius:BorderRadius.circular(15),border:Border.all(color:ZamerColors.outline));

class _Reveal extends CustomClipper<Rect>{
  const _Reveal(this.t,this.left);
  final double t;
  final bool left;
  @override
  Rect getClip(Size s)=>Rect.fromLTRB(left?0:s.width*t,0,left?s.width*t:s.width,s.height);
  @override
  bool shouldReclip(_Reveal old)=>old.t!=t||old.left!=left;
}

class _Paper extends CustomPainter{
  const _Paper();
  @override
  void paint(Canvas canvas,Size size){
    final paint=Paint()..color=const Color(0x348e806e);
    for(double x=8;x<size.width;x+=16){
      for(double y=8;y<size.height;y+=16){canvas.drawCircle(Offset(x,y),.7,paint);}
    }
  }
  @override
  bool shouldRepaint(_Paper old)=>false;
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

class _PreviewQueue {
  // Keep the low resolution projection for the identical camera and scene only.
  final _images=<String,ui.Image>{};
  ui.Image? lookup(String packet)=>_images[packet]?.clone();
  void remember(String packet,ui.Image image){
    _images.remove(packet)?.dispose();
    _images[packet]=image.clone();
    if(_images.length>6) _images.remove(_images.keys.first)?.dispose();
  }
  void dispose(){
    for(final image in _images.values){image.dispose();}
    _images.clear();
  }
  Future<void> last = Future<void>.value();
  void add(Future<void> Function() task){
    last=last.then((_)=>task());
  }
}
/// Keep only the last three wall images in the active elevation workspace.
/// The full scene packet identifies both the camera and every visible layer.
class _WallFrame extends StatefulWidget {
  const _WallFrame({required this.packet, required this.builder, this.queue, this.previewSource});
  final _PreviewQueue? previewSource;
  final _PreviewQueue? queue;
  final String? packet;
  final Widget Function(ui.Image?, bool, ui.Image?) builder;
  @override
  State<_WallFrame> createState() => _WallFrameState();
}

class _WallFrameState extends State<_WallFrame> {
  final _frames = <String, ui.Image>{};
  ui.Image? _low;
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
    _low?.dispose();
    _low = packet == null ? null : widget.previewSource?.lookup(packet);
    if (!_loading || packet == null) return;
    final queue=widget.queue;
    _timer = Timer(Duration(milliseconds: queue==null?90:410), () {
      if(queue==null){
        _render(packet,revision);
      }else{
        queue.add(()async{
          if(mounted && revision==_revision) await _render(packet,revision);
        });
      }
    });
  }

  Future<void> _render(String packet, int revision) async {
    try {
      final view = jsonDecode(packet)['elevationView'];
      final width = (view['width'] as num).toDouble();
      final height = (view['height'] as num).toDouble();
      final density = (widget.queue==null?1200:240) / math.max(width, height);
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
      widget.queue?.remember(packet,frame);
      _frames[packet] = frame;
      if (_frames.length > 3) _frames.remove(_frames.keys.first)?.dispose();
    } catch (error) {
      debugPrint('Elevation frame: $error');
    } finally {
      if (mounted && revision == _revision) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => widget.builder(_frames[widget.packet], _loading, _low);

  @override
  void dispose() {
    _timer?.cancel();
    _low?.dispose();
    for (final image in _frames.values) { image.dispose(); }
    super.dispose();
  }
}

class _Fold extends StatelessWidget {
  const _Fold(this.hidden, this.child, {this.fromTop = false});
  final bool hidden, fromTop;
  final Widget child;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    duration: Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 340),
    curve: Curves.easeInOutCubic,
    tween: Tween(end: hidden ? 0.0 : 1.0),
    builder: (_,v,c) => ClipRect(child: Align(
      alignment: fromTop ? Alignment.bottomCenter : Alignment.topCenter,
      heightFactor:v, child:IgnorePointer(ignoring:hidden,
        child: ExcludeSemantics(excluding:hidden,child:Opacity(opacity:v,child:c))))),
    child:child,
  );
}

// Observe press and release without competing with sheet and gallery scrolling.
class _Press extends StatefulWidget {
  const _Press(this.child);
  final Widget child;
  @override
  State<_Press> createState() => _PressState();
}
class _PressState extends State<_Press> {
  int? pointer;
  Offset origin=Offset.zero;
  void release(PointerEvent e) {
    if(pointer==e.pointer) setState(()=>pointer=null);
  }
  @override
  Widget build(BuildContext context) {
    if(MediaQuery.disableAnimationsOf(context)) return widget.child;
    final down=pointer!=null;
    return Listener(
      onPointerDown:(e){
        origin=e.position;
        setState(()=>pointer=e.pointer);
      },
      onPointerMove:(e){if((e.position-origin).distance>12)release(e);},
      onPointerCancel:release, onPointerUp:release,
      child:TweenAnimationBuilder<double>(
        tween:Tween(end:down?1.0:0.0),
        duration:Duration(milliseconds:down?85:245),
        curve:down?Curves.easeOutCubic:Curves.easeOutBack,
        builder:(_,v,c)=>Transform.translate(offset:Offset(0,1.8*v),
          child:Transform.scale(scale:1-.055*v,
            child:DecoratedBox(decoration:BoxDecoration(
              borderRadius:BorderRadius.circular(14),
              boxShadow:[BoxShadow(color:ZamerColors.accent.withValues(alpha:(.2*v).clamp(0.0,1.0).toDouble()),
                blurRadius:9,spreadRadius:1)]),child:c))),
        child:widget.child));
  }
}

class _StepIn extends StatelessWidget {
  const _StepIn(this.order,this.child);
  final int order;
  final Widget child;
  @override
  Widget build(BuildContext context){
    if(MediaQuery.disableAnimationsOf(context))return child;
    final start=.06+order.clamp(0,10)*.048;
    return TweenAnimationBuilder<double>(
      duration:const Duration(milliseconds:590),
      curve:Interval(start,start+.43,curve:Curves.easeOutCubic),
      tween:Tween(begin:0.0,end:1.0),
      builder:(_,v,c)=>Opacity(opacity:v,child:Transform.translate(
        offset:Offset(0,(1-v)*14),child:Transform.scale(scale:.96+.04*v,child:c))),
      child:child);
  }
}
