import '../widgets/workspace_back.dart';
import '../widgets/element_attachments.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/plan_viewport_link.dart';
import '../renderer3d/zamer_gpu_viewport.dart';
import '../widgets/cad_plan_painter.dart';
import '../widgets/zamer_ui_kit_v2.dart';
import '../services/engineering_service.dart';
import '../services/geometry_service.dart';
import '../services/layout_service.dart';

enum _EngineeringTab { ceiling, warmFloor, routes }

class EngineeringScreen extends StatefulWidget {
  const EngineeringScreen({
    super.key,
    required this.floor,
    required this.onChanged,
    this.sharedViewport,this.active=true,this.livePlan=true,
  });
  final ValueNotifier<PlanViewportSnapshot?>? sharedViewport;
  final bool active,livePlan;
  final FloorPlan floor;
  final Future<void> Function() onChanged;

  @override
  State<EngineeringScreen> createState() => _EngineeringScreenState();
}

class _EngineeringScreenState extends State<EngineeringScreen> {
  _EngineeringTab _tab = _EngineeringTab.ceiling;
  bool _leftFan=false;

  Widget _fan(RoomFace face, RoomMeta meta, List<RoomFace> faces){
    final ceiling=meta.ceiling;
    final heat=meta.heating;
    final first=switch(_tab){
      _EngineeringTab.ceiling=>const ZamerKitCommand('zone','Зона',Icons.add),
      _EngineeringTab.warmFloor=>const ZamerKitCommand('step','Шаг',Icons.straighten),
      _EngineeringTab.routes=>const ZamerKitCommand('ortho','90°',Icons.square_foot),
    };
    final second=switch(_tab){
      _EngineeringTab.ceiling=>const ZamerKitCommand('drop','Отступ',Icons.height),
      _EngineeringTab.warmFloor=>const ZamerKitCommand('cover','Площадь',Icons.grid_on),
      _EngineeringTab.routes=>ZamerKitCommand('undo','Назад',Icons.undo,enabled:_draft.isNotEmpty),
    };
    return ZamerKitFan(contextId:'engineering.${_tab.name}',first:first,second:second,
      onHandChanged:(v)=>setState(()=>_leftFan=v),
      selectedCommand:_tab==_EngineeringTab.routes&&_orthogonalRoutes?'ortho':'select',
      outer:const [
        ZamerKitCommand('ceiling','Потолок',Icons.layers_outlined),
        ZamerKitCommand('warmFloor','Обогрев',Icons.waves),
        ZamerKitCommand('routes','Трассы',Icons.route_outlined),
      ],
      onCommand:(id)async{
        switch(id){
          case 'select':
            final key=await showModalBottomSheet<String>(context:context,showDragHandle:true,
              builder:(ctx)=>SafeArea(child:ListView(shrinkWrap:true,children:[
                for(final f in faces)ListTile(selected:face.key==f.key,
                  title:Text(widget.floor.roomMetaByKey(f.key)?.name??'Помещение'),
                  onTap:()=>Navigator.pop(ctx,f.key))
              ])));
            if(mounted&&key!=null)setState(()=>_faceKey=key);
            return;
          case 'zone':
            ceiling.zones.add(CeilingZone(id:'cz-${DateTime.now().microsecondsSinceEpoch}',
              xMm:face.centroid.x,yMm:face.centroid.y));
            setState((){});
            await widget.onChanged();
            return;
          case 'drop':
            await _editNumber('Опускание потолка',ceiling.dropMm,'мм',
              (v)=>v>=0&&v<=1200&&v<GeometryService.roomHeightMm(widget.floor,face)-1800,(v)=>ceiling.dropMm=v);
            return;
          case 'step':
            await _editNumber('Шаг трубы',heat.spacingMm,'мм',(v)=>v>=75&&v<=300,(v)=>heat.spacingMm=v);
            return;
          case 'cover':
            await _editNumber('Покрытие площади',heat.coveragePct,'%',(v)=>v>=0&&v<=100,(v)=>heat.coveragePct=v);
            return;
          case 'ortho':setState(()=>_orthogonalRoutes=!_orthogonalRoutes);return;
          case 'undo':if(_draft.isNotEmpty)setState(()=>_draft.removeLast());return;
          default:setState(()=>_tab=_EngineeringTab.values.byName(id));return;
        }
      });
  }
  bool _settings=false,_hand=true;
  Offset? _anchor;
  PlanViewportSnapshot? _gesture;
  Widget _zoneGestures(RoomMeta meta,_PlanTransform tx,Widget child){
    final spec=meta.ceiling;
    return GestureDetector(behavior:HitTestBehavior.opaque,
                onPanStart: (d) {
                  final p = tx.toModel(d.localPosition);
                  _dragZoneId = null;
                  for (final zone in spec.zones.reversed) {
                    if ((p.x - zone.xMm).abs() <= zone.widthMm / 2 + 100 &&
                        (p.y - zone.yMm).abs() <= zone.depthMm / 2 + 100) {
                      _dragZoneId = zone.id;
                      break;
                    }
                  }
                  _dragDirty = false;
                },
                onPanUpdate: (d) {
                  if (_dragZoneId == null) return;
                  final zone = spec.zones.firstWhere(
                    (z) => z.id == _dragZoneId,
                  );
                  zone.xMm += d.delta.dx / tx.scale;
                  zone.yMm += d.delta.dy / tx.scale;
                  _dragDirty = true;
                  setState(() {});
                },
                onPanEnd: (_) {
                  if (_dragDirty) widget.onChanged();
                  _dragZoneId = null;
                },
      child:child);
  }
  Widget _routeGestures(_PlanTransform tx,Widget child)=>GestureDetector(
    behavior:HitTestBehavior.opaque,
              onTapUp: (d) {
                final p = tx.toModel(d.localPosition);
                final snapped = EngineeringService.snapRoutePoint(
                  widget.floor,
                  p,
                );
                final target = math.Point<double>(
                  snapped?.x ?? (p.x / 50).round() * 50.0,
                  snapped?.y ?? (p.y / 50).round() * 50.0,
                );
                setState(() {
                  if (_orthogonalRoutes && _draft.isNotEmpty) {
                    _draft.addAll(
                      EngineeringService.orthogonalStep(_draft.last, target),
                    );
                  } else {
                    _draft.add(ServiceVertex(target.x, target.y));
                  }
                });
              },
              onPanStart: (d) {
                final p = tx.toModel(d.localPosition);
                _dragRunId = null;
                _dragVertex = null;
                for (final run in widget.floor.serviceRuns.reversed) {
                  if (!_showAllRoutes && run.type != _routeType) continue;
                  for (var i = 0; i < run.points.length; i++) {
                    final v = run.points[i];
                    if (math.sqrt(
                          math.pow(p.x - v.xMm, 2) + math.pow(p.y - v.yMm, 2),
                        ) <
                        140) {
                      _dragRunId = run.id;
                      _dragVertex = i;
                      break;
                    }
                  }
                  if (_dragRunId != null) break;
                }
                _dragDirty = false;
              },
              onPanUpdate: (d) {
                if (_dragRunId == null || _dragVertex == null) return;
                final run = widget.floor.serviceRuns.firstWhere(
                  (r) => r.id == _dragRunId,
                );
                final point = run.points[_dragVertex!];
                point.xMm += d.delta.dx / tx.scale;
                point.yMm += d.delta.dy / tx.scale;
                _dragDirty = true;
                setState(() {});
              },
              onPanEnd: (_) {
                if (_dragDirty) widget.onChanged();
                _dragRunId = null;
              },
    child:child);

  Widget _map(RoomFace face,RoomMeta meta,Size size){
    final link=widget.sharedViewport!;
    final fitted=_PlanTransform.fromFloor(widget.floor,size);
    final center=fitted.toModel(size.center(Offset.zero));
    final camera=link.value??PlanViewportSnapshot(centerXMm:center.x,
      centerYMm:center.y,pixelsPerMm:PlanViewportSnapshot.limitScale(fitted.scale));
    final tx=_PlanTransform(camera.pixelsPerMm,camera.worldToScreen(Offset.zero,size));
    Widget guides(bool projected)=>CustomPaint(
      painter:projected?null:CadPlanPainter(floor:widget.floor,mmToPx:tx.scale,
        origin:tx.origin,showGrid:true,showDimensions:false,blueprint:true),
      foregroundPainter:_EngineeringPainter(overlay:true,floor:widget.floor,face:face,meta:meta,
        tab:_tab,tx:tx,draft:_draft,routeType:_routeType,showAllRoutes:_showAllRoutes),
      child:const SizedBox.expand());
    final content=widget.livePlan?ZamerGpuViewport(
      floor:widget.floor,rotation:0,tilt:1.42,zoom:1,cutaway:false,pan:Offset.zero,
      walkMode:false,walkX:0,walkY:0,performanceMode:true,topPlanViewport:camera,
      topPlanHeightPx:size.height,planBackdrop:true,planForeground:guides):guides(false);
    if(!_hand && _tab==_EngineeringTab.routes)return _routeGestures(tx,content);
    if(!_hand && _tab==_EngineeringTab.ceiling)return _zoneGestures(meta,tx,content);
    return GestureDetector(behavior:HitTestBehavior.opaque,
      onScaleStart:(d){_gesture=camera;_anchor=d.localFocalPoint-size.center(Offset.zero);},
      onScaleUpdate:(d){
        if(!widget.active||_gesture==null||_anchor==null)return;
        setState(()=>link.value=_gesture!.transformGesture(focalBefore:_anchor!,
          focalAfter:d.localFocalPoint-size.center(Offset.zero),scaleFactor:d.scale));
      },child:content);
  }

  Widget _workspace(RoomFace face,RoomMeta meta,List<RoomFace> faces,String name){
    if(!widget.active)return const SizedBox.expand();
    return Column(children:[
      SizedBox(height:46,child:Row(children:[
        Expanded(child:DropdownButtonHideUnderline(child:DropdownButton<String>(
          padding:const EdgeInsets.symmetric(horizontal:10),isExpanded:true,value:face.key,
          items:[for(final f in faces)DropdownMenuItem(value:f.key,
            child:Text(widget.floor.roomMetaByKey(f.key)?.name??name,overflow:TextOverflow.ellipsis))],
          onChanged:(key)=>setState(()=>_faceKey=key)))),
        if(_tab!=_EngineeringTab.warmFloor)
          IconButton(tooltip:_hand?'Редактировать на плане':'Двигать план',
            onPressed:()=>setState((){_settings=false;_hand=!_hand;}),
            icon:Icon(_hand?Icons.pan_tool_outlined:Icons.edit_outlined,color:ZamerKitColors.peach)),
        TextButton.icon(icon:Icon(_settings?Icons.close:Icons.tune,size:18),
          onPressed:()=>setState(()=>_settings=!_settings),
          label:Text(_settings?'К плану':'Параметры')),
      ])),
      Expanded(child:Stack(fit:StackFit.expand,children:[
        ClipRect(child:LayoutBuilder(builder:(_,c)=>_map(face,meta,c.biggest))),
        Positioned(top:8,left:8,right:8,child:Row(children:[
          for(final t in _EngineeringTab.values)Expanded(child:Padding(
            padding:const EdgeInsets.symmetric(horizontal:2),
            child:Material(color:_tab==t?ZamerKitColors.peach:ZamerKitColors.panel,
              borderRadius:BorderRadius.circular(14),clipBehavior:Clip.antiAlias,
              child:InkWell(onTap:()=>setState((){_tab=t;_hand=true;}),
                child:Padding(padding:const EdgeInsets.symmetric(vertical:11),
                  child:Text(['Потолок','Тёплый пол','Трассы'][t.index],textAlign:TextAlign.center,
                    style:TextStyle(fontSize:12,color:_tab==t?ZamerKitColors.ink:ZamerKitColors.text))))))),
        ])),
        if(_tab==_EngineeringTab.routes)Positioned(left:10,bottom:12,child:ActionChip(
          label:Text('${_routeType.label} · ${_draft.length}'),onPressed:()=>setState(()=>_settings=true))),
        if(!_settings)Positioned(left:_leftFan?12:null,right:_leftFan?null:12,bottom:12,child:_fan(face,meta,faces)),
        if(_settings)Positioned.fill(top:54,child:Material(color:ZamerKitColors.bg,child:switch(_tab){
          _EngineeringTab.ceiling=>_ceiling(face,meta),
          _EngineeringTab.warmFloor=>_warmFloor(face,meta),
          _EngineeringTab.routes=>_routes(face,meta),
        })),
      ])),
    ]);
  }

  String? _faceKey;
  String? _dragZoneId;
  String? _dragRunId;
  int? _dragVertex;
  bool _dragDirty = false;
  ServiceRunType _routeType = ServiceRunType.coldWater;
  bool _orthogonalRoutes = true;
  bool _showAllRoutes = false;
  final _draft = <ServiceVertex>[];

  Future<double?> _number(String label, double value, String unit) async {
    var raw = value.toStringAsFixed(value % 1 == 0 ? 0 : 1);
    final result = await showDialog<double>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(label),
        content: TextFormField(
          initialValue: raw,
          onChanged: (value) => raw = value,
          textInputAction:TextInputAction.done,
          onFieldSubmitted:(value)=>Navigator.pop(context,double.tryParse(value.replaceAll(',','.'))),
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(suffixText: unit),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(
              context,
              double.tryParse(raw.replaceAll(',', '.')),
            ),
            child: const Text('Готово'),
          ),
        ],
      ),
    );
    return result;
  }

  Future<void> _editNumber(
    String label,
    double initial,
    String unit,
    bool Function(double) accept,
    void Function(double) assign,
  ) async {
    final value = await _number(label, initial, unit);
    if (value == null || !value.isFinite || !accept(value)) return;
    assign(value);
    await widget.onChanged();
    if (mounted) setState(() {});
  }

  Widget _setting(String label, String value, VoidCallback edit) =>
      ListTile(title: Text(label), trailing: Text(value), onTap: edit);

  Widget _ceiling(RoomFace face, RoomMeta meta) {
    final spec = meta.ceiling;
    final baseHeight = GeometryService.roomHeightMm(widget.floor, face);
    final zoneArea = spec.zones.fold<double>(
      0,
      (sum, zone) => sum + EngineeringService.zoneAreaM2(face, zone),
    );
    return ListView(
      key: const PageStorageKey<String>('engineering-ceiling'),
      padding: const EdgeInsets.fromLTRB(12,12,12,158),
      children: [
        ElementAttachments(widget.floor,'ceiling:${meta.id}','Потолок · ${meta.name}',widget.onChanged),
        if (widget.floor.planObjects.any(
          (o) => o.type == PlanObjectType.ceilingZone,
        ))
          FilledButton.tonalIcon(
            onPressed: () async {
              final moved = EngineeringService.migrateLegacyCeilingZones(
                widget.floor,
              );
              await widget.onChanged();
              if (mounted) {
                setState(() {});
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Перенесено потолочных зон: $moved')),
                );
              }
            },
            icon: const Icon(Icons.move_down_outlined),
            label: const Text('Перенести старые потолочные зоны'),
          ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Потолок • ${face.areaM2.toStringAsFixed(2)} м²',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text('Чистая высота: ${(baseHeight - spec.dropMm).round()} мм'),
                Text('Зоны по помещению: ${zoneArea.toStringAsFixed(2)} м²'),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          value: {'paint', 'drywall', 'stretch'}.contains(spec.finish)
              ? spec.finish
              : 'paint',
          decoration: const InputDecoration(labelText: 'Отделка потолка'),
          items: const [
            DropdownMenuItem(value: 'paint', child: Text('Покраска')),
            DropdownMenuItem(value: 'drywall', child: Text('ГКЛ')),
            DropdownMenuItem(value: 'stretch', child: Text('Натяжной')),
          ],
          onChanged: (value) async {
            if (value == null) return;
            spec.finish = value;
            await widget.onChanged();
            if (mounted) setState(() {});
          },
        ),
        _setting(
          'Общее опускание',
          '${spec.dropMm.round()} мм',
          () => _editNumber(
            'Опускание потолка',
            spec.dropMm,
            'мм',
            (v) => v >= 0 && v <= 1200 && v < baseHeight - 1800,
            (v) => spec.dropMm = v,
          ),
        ),
        const SizedBox(height: 8),
        if(widget.sharedViewport==null) SizedBox(
          height: 260,
          child: LayoutBuilder(
            builder: (context, c) {
              final size = Size(c.maxWidth, c.maxHeight);
              final tx = _PlanTransform.fromFloor(widget.floor, size);
              return _zoneGestures(meta,tx,CustomPaint(
                  painter: _EngineeringPainter(
                    floor: widget.floor,
                    face: face,
                    meta: meta,
                    tab: _EngineeringTab.ceiling,
                    tx: tx,
                  ),
                  child: const SizedBox.expand(),
              ));
            },
          ),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: () async {
            spec.zones.add(
              CeilingZone(
                id: 'cz-${DateTime.now().microsecondsSinceEpoch}',
                xMm: face.centroid.x,
                yMm: face.centroid.y,
              ),
            );
            await widget.onChanged();
            if (mounted) setState(() {});
          },
          icon: const Icon(Icons.add),
          label: const Text('Добавить потолочную зону'),
        ),
        const Text('Перетащи зону пальцем. Размеры и опускание задаются ниже.'),
        for (final zone in spec.zones)
          Card(
            child: Column(
              children: [
                ElementAttachments(widget.floor,'zone:${zone.id}','Зона потолка',widget.onChanged),
                ListTile(
                  title: Text('Зона ${(spec.zones.indexOf(zone) + 1)}'),
                  subtitle: Text(
                    '${EngineeringService.zoneAreaM2(face, zone).toStringAsFixed(2)} м²',
                  ),
                  trailing: IconButton(
                    tooltip: 'Удалить зону',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      spec.zones.remove(zone);
                      await widget.onChanged();
                      if (mounted) setState(() {});
                    },
                  ),
                ),
                Wrap(
                  spacing: 6,
                  children: [
                    TextButton(
                      onPressed: () => _editNumber(
                        'Ширина зоны',
                        zone.widthMm,
                        'мм',
                        (v) => v >= 100 && v <= 10000,
                        (v) => zone.widthMm = v,
                      ),
                      child: Text('Ш ${zone.widthMm.round()}'),
                    ),
                    TextButton(
                      onPressed: () => _editNumber(
                        'Глубина зоны',
                        zone.depthMm,
                        'мм',
                        (v) => v >= 100 && v <= 10000,
                        (v) => zone.depthMm = v,
                      ),
                      child: Text('Г ${zone.depthMm.round()}'),
                    ),
                    TextButton(
                      onPressed: () => _editNumber(
                        'Дополнительное опускание',
                        zone.extraDropMm,
                        'мм',
                        (v) => v >= 0 && v <= 800,
                        (v) => zone.extraDropMm = v,
                      ),
                      child: Text('−${zone.extraDropMm.round()} мм'),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _warmFloor(RoomFace face, RoomMeta meta) {
    final spec = meta.heating;
    final takeoff = EngineeringService.warmFloor(face, spec);
    return ListView(
      key: const PageStorageKey<String>('engineering-warm-floor'),
      padding: const EdgeInsets.fromLTRB(12,12,12,158),
      children: [
        ElementAttachments(widget.floor,'heat:${meta.id}','Тёплый пол · ${meta.name}',widget.onChanged),
        SwitchListTile.adaptive(
          title: const Text('Водяной тёплый пол'),
          subtitle: const Text('Расчёт трубы и контуров для помещения'),
          value: spec.enabled,
          onChanged: (value) async {
            spec.enabled = value;
            await widget.onChanged();
            if (mounted) setState(() {});
          },
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Отапливаемая площадь: ${takeoff.areaM2.toStringAsFixed(2)} м²',
                ),
                Text('Труба с запасом: ${takeoff.pipeM.toStringAsFixed(1)} м'),
                Text('Контуры: ${takeoff.circuits}'),
              ],
            ),
          ),
        ),
        if(widget.sharedViewport==null) SizedBox(
          height: 310,
          child: LayoutBuilder(
            builder: (context, c) => CustomPaint(
              painter: _EngineeringPainter(
                floor: widget.floor,
                face: face,
                meta: meta,
                tab: _EngineeringTab.warmFloor,
                tx: _PlanTransform.fromFloor(
                  widget.floor,
                  Size(c.maxWidth, c.maxHeight),
                ),
              ),
              child: const SizedBox.expand(),
            ),
          ),
        ),
        const Text(
          'Эскиз шага трубы. Зоны исключения и положение коллектора требуют отдельной монтажной схемы.',
        ),
        _setting(
          'Покрытие площади',
          '${spec.coveragePct.round()}%',
          () => _editNumber(
            'Покрытие площади',
            spec.coveragePct,
            '%',
            (v) => v >= 0 && v <= 100,
            (v) => spec.coveragePct = v,
          ),
        ),
        _setting(
          'Исключить под мебелью',
          '${spec.excludedAreaM2.toStringAsFixed(2)} м²',
          () => _editNumber(
            'Исключённая площадь',
            spec.excludedAreaM2,
            'м²',
            (v) => v >= 0 && v <= face.areaM2,
            (v) => spec.excludedAreaM2 = v,
          ),
        ),
        _setting(
          'Шаг укладки',
          '${spec.spacingMm.round()} мм',
          () => _editNumber(
            'Шаг трубы',
            spec.spacingMm,
            'мм',
            (v) => v >= 75 && v <= 300,
            (v) => spec.spacingMm = v,
          ),
        ),
        _setting(
          'Максимум на контур',
          '${spec.maxCircuitLengthM.round()} м',
          () => _editNumber(
            'Длина одного контура',
            spec.maxCircuitLengthM,
            'м',
            (v) => v >= 20 && v <= 150,
            (v) => spec.maxCircuitLengthM = v,
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          'Площадь вводится как процент помещения за вычетом зон без отопления. '
          'Это расчёт количества, не схема трассы трубы.',
        ),
      ],
    );
  }

  double _allowance=10;
  Widget _pipes(){
    final totals=<(ServiceRunType,int),double>{};
    final turns=<(ServiceRunType,int),Map<int,int>>{};
    for(final run in widget.floor.serviceRuns){
      final key=(run.type,run.diameterMm.round());
      totals[key]=(totals[key]??0)+run.installedM;
      final group=turns.putIfAbsent(key,()=>{});
      for(final bend in run.bends.entries){group[bend.key]=(group[bend.key]??0)+bend.value;}
    }
    String details((ServiceRunType,int) key)=>turns[key]!.entries.map((v)=>'${v.key}° × ${v.value}').join(' · ');
    return Card(child:ExpansionTile(leading:const Icon(Icons.format_list_numbered),title:const Text('Ведомость труб'),
      subtitle:Text('Все трассы этажа · ${totals.values.fold<double>(0,(a,b)=>a+b).toStringAsFixed(1)} м'),
      children:[
        Row(children:[const SizedBox(width:16),Text('Запас ${_allowance.round()} %'),Expanded(child:Slider(
          min:0,max:25,divisions:25,value:_allowance,onChanged:(v)=>setState(()=>_allowance=v)))]),
        for(final e in totals.entries)ListTile(title:Text('${e.key.$1.label} · Ø${e.key.$2}'),
          subtitle:Text('${e.value.toStringAsFixed(2)} м · ${details(e.key)}'),
          trailing:Text('${(e.value*(100+_allowance)).ceil()/100} м')),
        const Padding(padding:EdgeInsets.all(12),child:Text('Справа метры с запасом. Учтены уклон и введённые вертикали. Углы указаны по плану, переходы на вертикаль приняты за 90°. Фитинги уточни по месту.')),
      ]));
  }
  Widget _routes(RoomFace face, RoomMeta meta) => ListView(
    key: const PageStorageKey<String>('engineering-routes'),
    padding: const EdgeInsets.fromLTRB(12,12,12,158),
    children: [
      if(widget.floor.serviceRuns.isNotEmpty)_pipes(),
      if(_draft.length>1)ListTile(contentPadding:EdgeInsets.zero,
        title:Text('Черновик · ${ServiceRun(id:'draft',type:_routeType,points:_draft).lengthM.toStringAsFixed(2)} м'),
        trailing:IconButton(tooltip:'Развернуть трассу',icon:const Icon(Icons.swap_horiz),
          onPressed:()=>setState((){final reversed=_draft.reversed.toList();_draft..clear()..addAll(reversed);}))),
      Row(
        children: [
          Expanded(
            child: DropdownButtonFormField<ServiceRunType>(
              value: _routeType,
              decoration: const InputDecoration(labelText: 'Тип новой трассы'),
              items: ServiceRunType.values
                  .map(
                    (type) =>
                        DropdownMenuItem(value: type, child: Text(type.label)),
                  )
                  .toList(),
              onChanged: _draft.isNotEmpty
                  ? null
                  : (type) => setState(() => _routeType = type ?? _routeType),
            ),
          ),
          if (_draft.isNotEmpty)
            IconButton(
              tooltip: 'Отменить точку',
              onPressed: () => setState(() => _draft.removeLast()),
              icon: const Icon(Icons.undo),
            ),
          if (_draft.isNotEmpty)
            IconButton(
              tooltip: 'Очистить черновик трассы',
              onPressed: () => setState(_draft.clear),
              icon: const Icon(Icons.clear),
            ),
        ],
      ),
      if (_draft.isNotEmpty)
        const Padding(
          padding: EdgeInsets.fromLTRB(12, 4, 12, 0),
          child: Text('Сохрани или очисти черновик перед сменой типа трубы.'),
        ),
      SwitchListTile.adaptive(
        dense: true,
        title: const Text('Показать все трассы'),
        subtitle: Text(
          _showAllRoutes
              ? 'Все типы на плане'
              : 'На плане только выбранный тип',
        ),
        value: _showAllRoutes,
        onChanged: (value) => setState(() => _showAllRoutes = value),
      ),
      SwitchListTile.adaptive(
        title: const Text('Привязка трассы 90°'),
        subtitle: const Text('Углы добавляются как отдельные точки'),
        value: _orthogonalRoutes,
        onChanged: (value) => setState(() => _orthogonalRoutes = value),
      ),
      const Padding(
        padding: EdgeInsets.symmetric(horizontal: 12),
        child: Text(
          'ХВС — синий · ГВС — красный · канализация — коричневый · отопление — оранжевый',
        ),
      ),
      FilledButton.icon(
        onPressed: _draft.length < 2
            ? null
            : () async {
                widget.floor.serviceRuns.add(
                  ServiceRun(
                    id: 'sr-${DateTime.now().microsecondsSinceEpoch}',
                    type: _routeType,
                    diameterMm: _routeType == ServiceRunType.drain ? 50 : 20,
                    slopePct: _routeType == ServiceRunType.drain ? 2 : 0,
                    points: _draft
                        .map((p) => ServiceVertex(p.xMm, p.yMm))
                        .toList(),
                  ),
                );
                _draft.clear();
                await widget.onChanged();
                if (mounted) setState(() {});
              },
        icon: const Icon(Icons.check),
        label: Text('Сохранить трассу (${_draft.length} точек)'),
      ),
      const SizedBox(height: 6),
      if(widget.sharedViewport==null) SizedBox(
        height: 300,
        child: LayoutBuilder(
          builder: (context, c) {
            final size = Size(c.maxWidth, c.maxHeight);
            final tx = _PlanTransform.fromFloor(widget.floor, size);
            return _routeGestures(tx,CustomPaint(
                painter: _EngineeringPainter(
                  floor: widget.floor,
                  face: face,
                  meta: meta,
                  tab: _EngineeringTab.routes,
                  tx: tx,
                  draft: _draft,
                  routeType: _routeType,
                  showAllRoutes: _showAllRoutes,
                ),
                child: const SizedBox.expand(),
            ));
          },
        ),
      ),
      const SizedBox(height: 6),
      const Text(
        'Нажимай на плане для точек новой трассы. Узлы стен, точки воды, '
        'канализации и радиаторы привязываются; '
        'готовые точки можно перетаскивать.',
      ),
      for (final run in widget.floor.serviceRuns)
        Card(
          child: Column(
            children: [
              ElementAttachments(widget.floor,'run:${run.id}',run.type.label,widget.onChanged),
              ListTile(
                title: Text(run.type.label),
                subtitle: Text(
                  '${run.installedM.toStringAsFixed(2)} м • Ø${run.diameterMm.round()} мм'
                  '${run.type == ServiceRunType.drain ? ' • падение ${run.fallMm.round()} мм' : ''}',
                ),
                trailing: IconButton(
                  tooltip: 'Удалить трассу',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    widget.floor.serviceRuns.remove(run);
                    await widget.onChanged();
                    if (mounted) setState(() {});
                  },
                ),
              ),
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: () => _editNumber(
                      'Диаметр трубы',
                      run.diameterMm,
                      'мм',
                      (v) => v >= 10 && v <= 200,
                      (v) => run.diameterMm = v,
                    ),
                    child: Text('Ø ${run.diameterMm.round()} мм'),
                  ),
                  for(final first in [true,false])
                    TextButton(onPressed:()=>_editNumber(first?'Вертикаль в начале':'Вертикаль в конце',
                      first?run.startRiseMm:run.endRiseMm,'мм',(v)=>v.isFinite&&v>=0,
                      (v){if(first){run.startRiseMm=v;}else{run.endRiseMm=v;}}),
                      child:Text('${first?"Начало":"Конец"} ↕ ${(first?run.startRiseMm:run.endRiseMm).round()} мм')),
                  if (run.type == ServiceRunType.drain)
                    TextButton(
                      onPressed: () => _editNumber(
                        'Уклон канализации',
                        run.slopePct,
                        '%',
                        (v) => v >= 0 && v <= 15,
                        (v) => run.slopePct = v,
                      ),
                      child: Text('Уклон ${run.slopePct.toStringAsFixed(1)}%'),
                    ),
                ],
              ),
            ],
          ),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    GeometryService.syncRoomMetadata(widget.floor);
    final faces = GeometryService.roomFaces(widget.floor);
    if (faces.isEmpty)
      return const Center(child: Text('Сначала создай помещение.'));
    final face = faces.firstWhere(
      (f) => f.key == _faceKey,
      orElse: () => faces.first,
    );
    final meta = widget.floor.roomMetaByKey(face.key)!;
    final roomName = widget.floor.roomMetaByKey(face.key)?.name ?? 'Помещение';
    if(widget.sharedViewport!=null)return BackStep(BackLevel.panel,
      action:widget.active&&(_settings||!_hand)?()=>setState((){
        if(_settings){_settings=false;}else{_hand=true;}
      }):null,child:_workspace(face,meta,faces,roomName));
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Инженерия',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            letterSpacing: .1,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Потолки, тёплый пол и инженерные трассы',
                          style: TextStyle(
                            fontSize: 11,
                            color: Color(0xFF8C989D),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF171F23),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFF2A3941)),
                    ),
                    child: Text(
                      roomName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFFF1C79E),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                value: face.key,
                decoration: const InputDecoration(labelText: 'Помещение'),
                items: faces
                    .map(
                      (f) => DropdownMenuItem(
                        value: f.key,
                        child: Text(
                          '${widget.floor.roomMetaByKey(f.key)?.name ?? 'Помещение'} • '
                          '${f.areaM2.toStringAsFixed(2)} м²',
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (value) => setState(() => _faceKey = value),
              ),
              const SizedBox(height: 8),
              SegmentedButton<_EngineeringTab>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: _EngineeringTab.ceiling,
                    icon: Icon(Icons.layers_outlined),
                    label: Text('Потолок'),
                  ),
                  ButtonSegment(
                    value: _EngineeringTab.warmFloor,
                    icon: Icon(Icons.waves_rounded),
                    label: Text('Тёплый пол'),
                  ),
                  ButtonSegment(
                    value: _EngineeringTab.routes,
                    icon: Icon(Icons.route_outlined),
                    label: Text('Трассы'),
                  ),
                ],
                selected: {_tab},
                onSelectionChanged: (value) =>
                    setState(() => _tab = value.first),
              ),
            ],
          ),
        ),
        Expanded(
          child:Stack(children:[Positioned.fill(child:switch (_tab) {
            _EngineeringTab.ceiling => _ceiling(face, meta),
            _EngineeringTab.warmFloor => _warmFloor(face, meta),
            _EngineeringTab.routes => _routes(face, meta),
          }), Positioned(left:_leftFan?12:null,right:_leftFan?null:12,bottom:12,child:_fan(face,meta,faces))]),
        ),
      ],
    );
  }
}

class _PlanTransform {
  const _PlanTransform(this.scale, this.origin);
  final double scale;
  final Offset origin;
  factory _PlanTransform.fromFloor(FloorPlan floor, Size size) {
    if (floor.nodes.isEmpty) {
      return _PlanTransform(.08, Offset(size.width / 2, size.height / 2));
    }
    var minX = floor.nodes.first.xMm, maxX = minX;
    var minY = floor.nodes.first.yMm, maxY = minY;
    for (final n in floor.nodes.skip(1)) {
      minX = math.min(minX, n.xMm);
      maxX = math.max(maxX, n.xMm);
      minY = math.min(minY, n.yMm);
      maxY = math.max(maxY, n.yMm);
    }
    final scale = math.min(
      (size.width - 24) / math.max(1200, maxX - minX),
      (size.height - 24) / math.max(1200, maxY - minY),
    );
    return _PlanTransform(
      scale,
      Offset(
        size.width / 2 - (minX + maxX) / 2 * scale,
        size.height / 2 - (minY + maxY) / 2 * scale,
      ),
    );
  }
  Offset point(double x, double y) => origin + Offset(x * scale, y * scale);
  math.Point<double> toModel(Offset p) =>
      math.Point((p.dx - origin.dx) / scale, (p.dy - origin.dy) / scale);
}

class _EngineeringPainter extends CustomPainter {
  const _EngineeringPainter({
    required this.floor,
    required this.face,
    required this.meta,
    required this.tab,
    required this.tx,
    this.overlay=false,
    this.draft = const [],
    this.routeType = ServiceRunType.coldWater,
    this.showAllRoutes = false,
  });
  final FloorPlan floor;
  final RoomFace face;
  final RoomMeta meta;
  final _EngineeringTab tab;
  final _PlanTransform tx;
  final bool overlay;
  final List<ServiceVertex> draft;
  final ServiceRunType routeType;
  final bool showAllRoutes;

  @override
  void paint(Canvas canvas, Size size) {
    if(!overlay){
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF0B1115),
    );
    final gridPaint = Paint()
      ..color = const Color(0xFF172229)
      ..strokeWidth = .7;
    const gridStep = 32.0;
    for (var x = 0.0; x <= size.width; x += gridStep) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (var y = 0.0; y <= size.height; y += gridStep) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
    }
    final polygon = LayoutService.finishPolygon(face);
    if (polygon.isEmpty) return;
    final path = Path()
      ..moveTo(
        tx.point(polygon.first.x, polygon.first.y).dx,
        tx.point(polygon.first.x, polygon.first.y).dy,
      );
    for (final p in polygon.skip(1)) {
      final q = tx.point(p.x, p.y);
      path.lineTo(q.dx, q.dy);
    }
    path.close();
    canvas.drawPath(path, Paint()..color = overlay?const Color(0x39e5c5a3):const Color(0xFF111A1F));
    canvas.save();
    canvas.clipPath(path);
    if (tab == _EngineeringTab.ceiling) {
      for (final zone in meta.ceiling.zones) {
        final center = tx.point(zone.xMm, zone.yMm);
        final rect = Rect.fromCenter(
          center: center,
          width: zone.widthMm * tx.scale,
          height: zone.depthMm * tx.scale,
        );
        canvas.drawRect(rect, Paint()..color = const Color(0xFF29483E));
        canvas.drawRect(
          rect,
          Paint()
            ..color = const Color(0xFF8AC8AE)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
    } else if (tab == _EngineeringTab.warmFloor && meta.heating.enabled) {
      final b = path.getBounds();
      final spacing = math.max(8.0, meta.heating.spacingMm * tx.scale);
      final pipe = Paint()
        ..color = const Color(0xFFE89B67)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round;
      final inset = math.min(18.0, b.shortestSide * .07);
      final left = b.left + inset, right = b.right - inset;
      final top = b.top + inset, bottom = b.bottom - inset;
      if (right > left && bottom > top) {
        final contour = Path()..moveTo(left, top);
        var row = 0;
        for (var y = top; y <= bottom && row < 300; y += spacing, row++) {
          contour.lineTo(row.isEven ? right : left, y);
          if (y + spacing <= bottom) {
            contour.lineTo(row.isEven ? right : left, y + spacing);
          }
        }
        canvas.drawPath(contour, pipe);
        canvas.drawCircle(
          Offset(left, top),
          5,
          Paint()..color = const Color(0xFFE89B67),
        );
      }
    }
    canvas.restore();
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFFD4DEE2)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    if (tab != _EngineeringTab.routes) return;
    final colors = {
      ServiceRunType.coldWater: const Color(0xFF62A9E6),
      ServiceRunType.hotWater: const Color(0xFFE66E67),
      ServiceRunType.drain: const Color(0xFFB69B79),
      ServiceRunType.heating: const Color(0xFFEBA45A),
    };
    void draw(List<ServiceVertex> points, Color color) {
      if (points.isEmpty) return;
      final paint = Paint()
        ..color = color
        ..strokeWidth = 3
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      final route = Path();
      for (var i = 0; i < points.length; i++) {
        final q = tx.point(points[i].xMm, points[i].yMm);
        if (i == 0)
          route.moveTo(q.dx, q.dy);
        else
          route.lineTo(q.dx, q.dy);
      }
      canvas.drawPath(route, paint);
      for (final p in points) {
        canvas.drawCircle(tx.point(p.xMm, p.yMm), 5, Paint()..color = color);
      }
    }

    for (final run in floor.serviceRuns) {
      if (showAllRoutes || run.type == routeType) {
        draw(run.points, colors[run.type]!);
      }
    }
    draw(draft, colors[routeType]!);
  }

  @override
  bool shouldRepaint(covariant _EngineeringPainter old) => true;
}
