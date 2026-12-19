import 'dart:convert';
import 'package:flutter/material.dart';

import '../models/electrical_network.dart';
import '../models/electrical_route_3d.dart';
import '../models/models.dart';
import '../services/electrical_auto_routes.dart';
import '../services/electrical_cable_journal_service.dart';
import '../services/electrical_plan_tools.dart';
import '../services/electrical_route_service.dart';

String _m(double mm) => '${(mm / 1000).toStringAsFixed(2).replaceAll('.', ',')} м';

/// A detached network for the existing plan. Nothing is written on sheet close.
class PlanCableSession {
  PlanCableSession(FloorPlan floor,{bool journal = false})
      : auto = ElectricalAutoRoutes(floor), preview = FloorPlan.fromJson(floor.toJson()) {
    saved = journal || auto.targets.isEmpty;
    refresh();
  }
  final ElectricalAutoRoutes auto;
  final FloorPlan preview;
  late bool saved;
  bool corners = false;
  String? focus;
  String? issue;
  final bends = <String,List<ElectricalRouteVertex>>{};
  bool get ready => saved ? preview.electricalNetwork != null : auto.ready;
  String? get cableId => saved ? focus : auto.routes[focus]?.cable.id;
  ElectricalCableRecord? get cable => saved ?
      preview.electricalNetwork?.cables.where((c) => c.id == focus).firstOrNull :
      auto.routes[focus]?.cable;
  ElectricalCableJournal get report => ElectricalCableJournalService.create(preview);
  ElectricalRoute3d? get currentPath => saved
      ? preview.electricalNetwork?.routes3d.where((r)=>r.id==cable?.route3dId).firstOrNull
      : auto.routes[focus]?.path;
  int get planeLeg => currentPath?.methods.indexWhere((m) =>
      m == ElectricalInstallationMethod.inFloor || m == ElectricalInstallationMethod.aboveCeiling) ?? -1;
  bool get top => planeLeg < 0 ? auto.ceiling :
      currentPath!.methods[planeLeg] == ElectricalInstallationMethod.aboveCeiling;
  double get level => planeLeg < 0 ? auto.z : currentPath!.vertices[planeLeg].zMm;
  bool get xFirst => directions[focus] ?? auto.xFirst;
  final directions = <String,bool>{};

  void setPlane(bool ceiling) {
    if (cable == null) {
      auto.ceiling = ceiling;
      refresh();
    } else if (ceiling != top || currentPath == null) {
      redraw(bends[focus] ?? [],ceiling:ceiling,z:ceiling?auto.height:auto.floorLevel);
    }
  }

  void settings(double z,double? extra) {
    final c = cable;
    if (c == null) {
      if (saved) return;
      if (auto.ceiling) { auto.height=z; } else { auto.floorLevel=z; }
      auto.reserveMm=extra;
      refresh();
      return;
    }
    if (z!=level || currentPath==null) {
      redraw(bends[focus] ?? [],z:z);
    }
    if (saved) {
      cable!.explicitReserveMm=extra;
    } else {
      auto.edit(focus!,currentPath!,extra);
      refresh();
    }
  }

  void reset() {
    final id = focus!;
    if (saved) {
      final original = auto.floor.electricalNetwork!;
      final prev = original.cables.singleWhere((c)=>c.id==id);
      final net = preview.electricalNetwork!;
      final path = original.routes3d.where((r)=>r.id==prev.route3dId).firstOrNull;
      if (path == null) {
        ElectricalRouteService.clearCableRoute(net,id);
        cable!.explicitReserveMm=prev.explicitReserveMm;
      } else {
        ElectricalRouteService.upsertForCable(preview,net,id,path,reserveMm:prev.explicitReserveMm);
      }
    } else {
      auto.reset(id);
      refresh();
    }
    directions.remove(id);
    bends.remove(id);
    corners=false;
  }


  void refresh() {
    if (saved) return;
    auto.rebuild();
    preview.electricalNetwork = auto.ready ? auto.apply() :
        FloorPlan.fromJson(jsonDecode(auto.sourceJson) as Map<String,dynamic>).electricalNetwork;
  }

  void select(String? key) {
    focus = key;
    corners = false;
    issue = null;
  }

  void setSpec(String spec) {
    if (saved) {
      cable!.cableSpec = spec;
    } else {
      auto.specs[focus!] = spec;
      refresh();
    }
  }

  void redraw(List<ElectricalRouteVertex> points,{bool? ceiling,double? z,bool? horizontal}) {
    final c = cable;
    if (c == null) return;
    final id = focus!;
    final network = preview.electricalNetwork;
    String routeId;
    if (saved) {
      routeId = c.route3dId ?? 'route-inline-${c.id}';
      final existing = network!.routes3d.where((r) => r.id == routeId).firstOrNull;
      if (existing?.source == ElectricalPathSource.measured) {
        throw const FormatException('Обмеренная трасса защищена от замены.');
      }
      if (c.route3dId == null && existing != null) {
        throw const FormatException('Идентификатор трассы уже занят.');
      }
    } else {
      routeId = auto.routes[id]!.path.id;
    }
    final candidate = ElectricalRouteService.planeCandidate(preview,c,
        planeZMm:z ?? level,planeMethod:(ceiling ?? top)
          ? ElectricalInstallationMethod.aboveCeiling : ElectricalInstallationMethod.inFloor,
        xFirst:horizontal ?? xFirst,
        routeId:routeId,waypoints:points);
    if (saved) {
      ElectricalRouteService.upsertForCable(preview,network!,c.id,candidate,
          reserveMm:c.explicitReserveMm);
    } else {
      auto.edit(id,candidate,c.explicitReserveMm);
    }
    if (horizontal != null) directions[id]=horizontal;
    bends[id] = [...points];
    refresh();
  }

  void hit(String? point, Offset mm) {
    issue = null;
    if (corners && focus != null) {
      redraw([...?bends[focus], ElectricalRouteVertex(xMm:(mm.dx/10).round()*10.0,
          yMm:(mm.dy/10).round()*10.0,zMm:auto.z)]);
      return;
    }
    if (!saved) {
      if (point != null && auto.panels.any((p) => p.id == point)) {
        if (auto.hasManual && point != auto.panelId) {
          issue = 'Сбрось ручные углы перед сменой щита.';
          return;
        }
        auto.changePanel(point);
        refresh();
      }
      select(auto.targets.containsKey(point) ? point : null);
    } else {
      final match = preview.electricalNetwork?.cables.where((c) =>
          c.toPointId == point || c.fromPointId == point).firstOrNull;
      select(match?.id);
    }
  }
}

class InlineRoutes extends StatefulWidget {
  const InlineRoutes({super.key, required this.session, required this.changed,
    required this.cancel, required this.save});
  final PlanCableSession session;
  final VoidCallback changed, cancel, save;

  @override
  State<InlineRoutes> createState() => _InlineRoutesState();
}

class _InlineRoutesState extends State<InlineRoutes> {
  PlanCableSession get s => widget.session;
  ElectricalAutoRoutes get a => s.auto;
  String? tab;
  String zText = '', reserveText = '';
  void change(VoidCallback action) {
    try {
      s.issue = null;
      action();
    } on FormatException catch (e) {
      s.issue = e.message;
    }
    widget.changed();
  }

  Widget strip(List<Widget> children) => SingleChildScrollView(scrollDirection: Axis.horizontal,
      child: Row(children: [for (final child in children)
        Padding(padding: const EdgeInsets.only(right: 6), child: child)]));

  Widget chip(String text, String key, bool active, VoidCallback action) => ChoiceChip(
    key: ValueKey(key), selected: active, showCheckmark: false,
    label: Text(text, style: const TextStyle(fontSize: 13)),
    onSelected: (_) => change(action));

  void toggle(String value) {
    tab = tab == value ? null : value;
    if (tab == 'options') {
      zText = s.level.toString();
      reserveText = (s.cable != null ? s.cable!.explicitReserveMm : a.reserveMm)?.toString() ?? '';
    }
  }

  void settings() {
    double? parse(String raw) => double.tryParse(raw.trim().replaceAll(',', '.'));
    final z = parse(zText), extra = parse(reserveText);
    if (z == null || !z.isFinite || z.abs() > 10000000 || (s.top ? z <= 0 : z > 0) ||
        (reserveText.trim().isNotEmpty && (extra == null || !extra.isFinite || extra < 0 || extra > 10000000))) {
      throw const FormatException('Проверь отметку и запас в мм.');
    }
    s.settings(z,extra);
    tab = null;
  }

  String? editing;

  @override
  Widget build(BuildContext context) {
    final c = s.cable;
    if (editing != s.focus) {
      editing = s.focus;
      if (tab == 'options' || tab == 'spec') tab = null;
    }
    final typing = tab=='options' && MediaQuery.viewInsetsOf(context).bottom>0;
    final journal = s.report;
    final total = journal.totals;
    final length = s.saved ? total.knownGeometricMm : a.length;
    final reserve = s.saved ? total.complete ? total.knownWithReserveMm : null : a.withReserve;
    final active = journal.rows.where((row) => row.cable.id == c?.id).firstOrNull;
    final enabled = !s.saved && a.selected.contains(s.focus);
    final labels = <String,double>{};
    for (final row in journal.rows) {
      if (!s.saved && !a.included.any((v)=>v.cable.id==row.cable.id)) continue;
      final key = row.cable.cableSpec ?? 'Без марки';
      labels[key] = (labels[key] ?? 0) + (row.geometricMm ?? 0);
    }
    final hint = s.issue ?? (!s.saved ? a.errors[s.focus] ?? a.errors.values.firstOrNull : null) ??
        (s.corners ? 'Тап по плану добавит угол. Первый тап перестроит путь.'
      : !s.saved && a.panelId == null ? 'Выбери щит на плане'
      : s.saved && journal.rows.isEmpty ? 'Кабелей нет. Построй автотрассы или выбери две точки вручную.'
      : c != null ? '${active?.toLabel ?? a.names.point(c.toPointId)} · ${active?.geometricMm == null ? "без длины" : _m(active!.geometricMm!)} · ${c.cableSpec ?? "без марки"}'
      : s.saved ? 'Нажми точку для правки · без длины ${total.cableCount-total.routedCount}'
      : 'От щита до точек · выбери точку для правки. Препятствия не проверены.');
    return Material(color:Theme.of(context).colorScheme.surface, child: Padding(
      padding: const EdgeInsets.fromLTRB(10,4,10,6),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children:[
        Text(hint, maxLines:2, overflow:TextOverflow.ellipsis, style:Theme.of(context).textTheme.bodySmall),
        if (!typing) strip([
          if (!s.saved || c != null) ...[
            for (final top in [true,false])
              chip(top ? 'Потолок' : 'Пол',top ? 'auto-route-ceiling':'auto-route-floor',s.top == top,(){
                tab = null;
                s.setPlane(top);
              }),
            IconButton(key: const ValueKey('auto-route-options'), tooltip:'Высота и запас',
              onPressed:()=>change(()=>toggle('options')),icon:const Icon(Icons.tune)),
          ],
          if (c != null) ...[
            chip('Кабель','plan-spec',tab=='spec',()=>toggle('spec')),
            chip('Углы','plan-corners',s.corners,(){s.corners=!s.corners;tab=null;}),
            if (s.corners) ...[
              IconButton(tooltip:'Убрать угол',onPressed:(s.bends[s.focus]?.isNotEmpty ?? false)
                ? ()=>change(()=>s.redraw([...s.bends[s.focus]!]..removeLast())) : null,
                icon:const Icon(Icons.undo)),
              TextButton(onPressed:()=>change((){
                s.redraw(s.bends[s.focus] ?? [],horizontal:!s.xFirst);
              }),child:const Text('X ↔ Y')),
            ],
            if (s.bends.containsKey(s.focus) || (!s.saved && a.routes[s.focus]?.manual==true))
              TextButton(onPressed:()=>change(s.reset),child:const Text('Сбросить путь')),
            if (!s.saved)
              chip(enabled ? 'Включён' : 'Исключён','plan-include',enabled,(){
                if (enabled) {a.selected.remove(s.focus);} else {a.selected.add(s.focus!);}
                s.refresh();
              }),
            TextButton(onPressed:()=>change((){s.select(null);tab=null;}), child:const Text('Все')),
          ],
          chip(s.saved?'Кабели':'Группы','plan-groups',tab=='groups',()=>toggle('groups')),
          chip('Метраж','plan-meters',tab=='meters',()=>toggle('meters')),
        ]),
        if (tab == 'options')
          Row(children:[
            Expanded(child:TextFormField(initialValue:zText,key:const ValueKey('auto-route-z'),
              keyboardType:const TextInputType.numberWithOptions(signed:true,decimal:true),
              onChanged:(v)=>zText=v,decoration:const InputDecoration(labelText:'Отметка, мм'))),
            const SizedBox(width:8),
            Expanded(child:TextFormField(initialValue:reserveText,key:const ValueKey('auto-route-reserve'),
              keyboardType:const TextInputType.numberWithOptions(decimal:true),
              onChanged:(v)=>reserveText=v,decoration:const InputDecoration(labelText:'Запас, мм'))),
            IconButton(key:const ValueKey('auto-route-options-apply'),tooltip:'Применить',
              onPressed:()=>change(settings),icon:const Icon(Icons.check)),
          ]),
        if (tab == 'spec' && c != null) ...[
          const Text('Марка для эскиза · сечение требует проверки',style:TextStyle(fontSize:11)),
          strip([for (final spec in PlanCables.all)
            chip(spec,'spec-$spec',c.cableSpec==spec,(){s.setSpec(spec);tab=null;})]),
        ],
        if (tab == 'groups' && !s.saved)
          strip([
            chip(a.selected.length == a.targets.length ? 'Снять все' : 'Выбрать все',
              'auto-route-toggle-all',false,(){
                if (a.selected.length == a.targets.length) {a.selected.clear();}
                else {a.selected.addAll(a.targets.keys);}
                s.select(null);s.refresh();
              }),
            for (final line in a.design.lines.where((l)=>l.pointIds.any(a.targets.containsKey)))
              chip(a.names.line(line,a.design),'plan-line-${line.id}',line.pointIds.any(a.selected.contains),(){
                final ids=line.pointIds.where(a.targets.containsKey);
                if (ids.every(a.selected.contains)) {a.selected.removeAll(ids);}
                else {a.selected.addAll(ids);}
                s.select(null);s.refresh();
              }),
          ]),
        if (tab=='groups' && s.saved)
          strip([for (final row in journal.rows)
            chip('${row.toLabel} · ${row.geometricMm == null ? "—" : _m(row.geometricMm!)}',
              'journal-cable-${row.cable.id}',c==row.cable,()=>s.select(row.cable.id))]),
        if (tab=='meters')
          strip([for (final e in labels.entries) Chip(label:Text('${e.key} · ${_m(e.value)}'))]),
        if (!typing) Row(children:[
          Expanded(child:Text('${s.saved ? total.cableCount : a.selected.length} каб. · ${_m(length)}'
            '${reserve == null ? "" : "\nС запасом ${_m(reserve)}"}',style:const TextStyle(fontSize:13))),
          FilledButton(key:const ValueKey('auto-route-save'),onPressed:s.ready && tab!='options' ? widget.save:null,
            child:Text(s.saved?'Сохранить':'Применить')),
        ]),
      ])));
  }
}
