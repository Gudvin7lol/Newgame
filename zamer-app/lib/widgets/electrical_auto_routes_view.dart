import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../models/electrical_network.dart';
import '../models/electrical_route_3d.dart';
import '../services/electrical_auto_routes.dart';
import '../services/plan_visibility_service.dart';
import 'cad_plan_painter.dart';
import 'electrical_route_editor.dart';

String _m(double mm) => '${(mm / 1000).toStringAsFixed(2).replaceAll('.', ',')} м';

class ElectricalAutoRoutesView extends StatefulWidget {
  const ElectricalAutoRoutesView({super.key, required this.draft, required this.fit});
  final ElectricalAutoRoutes draft;
  final ({double scale, Offset origin}) Function(Size) fit;
  @override
  State<ElectricalAutoRoutesView> createState() => _RoutesState();
}

class _RoutesState extends State<ElectricalAutoRoutesView> {
  ElectricalAutoRoutes get data => widget.draft;
  final camera = TransformationController();
  String? focus;
  String? warning;

  @override
  void dispose() {
    camera.dispose();
    super.dispose();
  }

  void rebuild(void Function() change) => setState(() {
    change();
    data.rebuild();
    warning = null;
  });

  Future<void> settings() async {
    var zText = data.z.toStringAsFixed(2);
    var reserveText = data.reserveMm?.toString() ?? '';
    var xFirst = data.xFirst;
    final result = await showDialog<(double, double?, bool)>(
      context: context, builder: (dialog) => StatefulBuilder(builder: (_, update) {
        double? parse(String s) => double.tryParse(s.trim().replaceAll(',', '.'));
        final z = parse(zText), extra = parse(reserveText);
        final valid = z != null && z.isFinite && z.abs() <= 10000000 &&
            (data.ceiling ? z > 0 : z <= 0) && (reserveText.trim().isEmpty ||
            (extra != null && extra.isFinite && extra >= 0 && extra <= 10000000));
        return AlertDialog(scrollable: true, title: const Text('Параметры трасс'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextFormField(key: const ValueKey('auto-route-z'), initialValue: zText,
              keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
              decoration: InputDecoration(labelText: 'Отметка от чистого пола', suffixText: 'мм',
                helperText: data.ceiling ? 'Потолок выше 0 мм' : 'Пол · 0 мм или ниже'),
              onChanged: (v) => update(() => zText = v)),
            const SizedBox(height: 12),
            TextFormField(key: const ValueKey('auto-route-reserve'), initialValue: reserveText,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Запас на каждый кабель', suffixText: 'мм',
                helperText: 'Пусто — без расчёта запаса'),
              onChanged: (v) => update(() => reserveText = v)),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(xFirst ? 'Сначала по X' : 'Сначала по Y'),
              value: xFirst, onChanged: (v) => update(() => xFirst = v)),
            if (data.hasManual) const Text('Ручные трассы сохранят свои параметры.'),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Отмена')),
            FilledButton(key: const ValueKey('auto-route-options-apply'),
              onPressed: !valid ? null : () => Navigator.pop(dialog, (z, extra, xFirst)),
              child: const Text('Применить')),
          ]);
      }));
    if (!mounted || result == null) return;
    rebuild(() {
      if (data.ceiling) {
        data.height = result.$1;
      } else {
        data.floorLevel = result.$1;
      }
      data.reserveMm = result.$2;
      data.xFirst = result.$3;
    });
  }

  Future<void> edit(String id) async {
    final r = data.routes[id];
    if (r == null) return;
    final result = await Navigator.of(context).push<ElectricalRouteEditResult>(MaterialPageRoute(
      builder: (_) => ElectricalRouteEditor(floor: data.floor, cable: r.cable,
        initial: r.path, plane: r.manual ? null : (z: data.z, method: data.method, xFirst: data.xFirst))));
    if (!mounted || result == null) return;
    try {
      setState(() {
        data.edit(id, result.path, result.reserveMm);
        focus = id;
      });
    } on FormatException catch (e) {
      setState(() => warning = e.message);
    }
  }

  Future<void> changePanel(String? id) async {
    if (id == null || id == data.panelId) return;
    if (data.hasManual) {
      final ok = await showDialog<bool>(context: context, builder: (dialog) => AlertDialog(
        title: const Text('Сменить щит?'),
        content: const Text('Ручные изменения в этом черновике сбросятся.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Сменить')),
        ]));
      if (!mounted || ok != true) return;
    }
    setState(() => data.changePanel(id));
  }

  Widget map(BuildContext context, BoxConstraints box) {
    final t = widget.fit(box.biggest);
    final paths = data.included.toList();
    Offset at(ElectricalRouteVertex v) => t.origin + Offset(v.xMm, v.yMm) * t.scale;
    return InteractiveViewer(transformationController: camera, maxScale: 6,
      child: GestureDetector(behavior: HitTestBehavior.opaque,
        onTapUp: (details) {
          String? id;
          var best = 22.0;
          for (final r in paths) {
            final distance = (at(r.path.vertices.last) - details.localPosition).distance;
            if (distance < best) {
              id = r.cable.toPointId;
              best = distance;
            }
          }
          setState(() => focus = id == focus ? null : id);
        },
        child: CustomPaint(key: const ValueKey('auto-route-map'),
          painter: CadPlanPainter(floor: data.floor, mmToPx: t.scale, origin: t.origin,
            showGrid: true, showDimensions: false, visibleCategories: <PlanDisplayLayer>{
              PlanDisplayLayer.floorFinishes, PlanDisplayLayer.walls,
              PlanDisplayLayer.openings, PlanDisplayLayer.structures,
            }),
          foregroundPainter: _Paths(paths, at, focus), child: const SizedBox.expand()),
      ),
    );
  }

  Widget group(List<String> ids) {
    final line = data.targets[ids.first]!;
    final selected = ids.where(data.selected.contains).length;
    final length = ids.where(data.selected.contains).fold<double>(0,
        (v, id) => v + (data.routes[id]?.measurement.geometricMm ?? 0));
    return Card(child: ExpansionTile(
      key: PageStorageKey('auto-route-group-${line.id}'),
      tilePadding: const EdgeInsets.only(right: 12),
      leading: Checkbox(tristate: true, value: selected == 0 ? false : selected == ids.length ? true : null,
        onChanged: (_) => setState(() {
          if (selected == ids.length) {
            data.selected.removeAll(ids);
          } else {
            data.selected.addAll(ids);
          }
          focus = null;
        })),
      title: Text(data.names.line(line, data.design)),
      subtitle: Text('Выбрано $selected из ${ids.length} · ${_m(length)}'),
      children: [
        for (final id in ids) pointRow(id),
      ]));
  }

  Widget pointRow(String id) {
    final r = data.routes[id];
    return ListTile(contentPadding: const EdgeInsets.only(right: 6),
      leading: Checkbox(key: ValueKey('route-check-$id'), value: data.selected.contains(id),
        onChanged: (v) => setState(() {
          if (v == true) {
            data.selected.add(id);
          } else {
            data.selected.remove(id);
          }
          focus = null;
        })),
      title: Text(data.names.point(id)),
      subtitle: Text(r == null ? data.errors[id] ?? 'Выбери щит' :
          '${_m(r.measurement.geometricMm)}${r.manual ? " · вручную" : ""}'),
      onTap: r == null ? null : () => edit(id),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (r?.manual == true)
          IconButton(tooltip: 'Сбросить правку', icon: const Icon(Icons.restart_alt),
            onPressed: () => setState(() => data.reset(id))),
        IconButton(key: ValueKey('route-edit-$id'), tooltip: 'Изменить трассу',
          onPressed: r == null ? null : () => edit(id), icon: const Icon(Icons.edit_outlined)),
      ]));
  }

  void save() {
    try {
      final network = data.apply();
      Navigator.pop<ElectricalNetwork>(context, network);
    } on FormatException catch (e) {
      setState(() => warning = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final panels = data.panels;
    final unknown = data.design.issues.where((i) => i.code == 'MISSING_CONSUMER_CLASS').length;
    final active = data.routes[focus];
    final groups = <String, List<String>>{};
    for (final e in data.targets.entries) {
      groups.putIfAbsent(e.value.id, () => []).add(e.key);
    }
    final empty = panels.isEmpty || data.targets.isEmpty;
    final meter = data.withReserve;
    return Scaffold(
      appBar: AppBar(title: const Text('Автотрассы', style: TextStyle(fontSize: 18)), actions: [
        IconButton(tooltip: 'Весь план', onPressed: () {
          camera.value = Matrix4.identity();
          setState(() => focus = null);
        }, icon: const Icon(Icons.fit_screen)),
      ]),
      body: SafeArea(child: LayoutBuilder(builder: (context, box) => Column(children: [
        if (box.maxHeight > 360 && !empty)
          SizedBox(height: math.min(270.0, box.maxHeight * .33), child: LayoutBuilder(builder: map)),
        Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(12, 4, 12, 12), children: [
          if (panels.isEmpty) const ListTile(title: Text('На плане нет щита'),
            subtitle: Text('Добавь щит на план, затем вернись к трассам.')),
          if (data.targets.isEmpty) const ListTile(title: Text('Нет новых точек для прокладки'),
            subtitle: Text('Готовые кабели можно изменить в кабельном журнале.')),
          if (data.skipped > 0) Text('Уже есть кабель · ${data.skipped}. Пропущены.'),
          if (unknown > 0) Text('Без типа нагрузки · $unknown. Уточни в «Нагрузках».'),
          if (!empty) ...[
            if (panels.length > 1)
              DropdownButton<String>(value: data.panelId, isExpanded: true,
                hint: const Text('От какого щита'),
                items: [for (final p in panels) DropdownMenuItem(value: p.id,
                  child: Text('${data.names.point(p.id)} · ${panels.indexOf(p) + 1}'))],
                onChanged: changePanel),
            if (active != null)
              ListTile(title: Text(data.names.point(active.cable.toPointId)),
                subtitle: Text('${_m(active.measurement.geometricMm)} · изменить путь'),
                trailing: const Icon(Icons.edit_outlined),
                onTap: () => edit(active.cable.toPointId)),
            Row(children: [
              for (final top in [true, false])
                Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: ChoiceChip(key: ValueKey(top ? 'auto-route-ceiling' : 'auto-route-floor'),
                    label: Text(top ? 'Потолок' : 'Пол'), selected: data.ceiling == top,
                    onSelected: (_) => rebuild(() => data.ceiling = top)))),
              IconButton(key: const ValueKey('auto-route-options'), tooltip: 'Высота и запас',
                icon: const Icon(Icons.tune), onPressed: settings),
            ]),
            TextButton(onPressed: settings, child: Text(
              'Высота ${data.z} мм · запас ${data.reserveMm == null ? "не задан" : "${data.reserveMm} мм"}')),
            Text('От щита до каждой точки идёт отдельный кабель. Нажми точку на плане или раскрой группу для правки. '
              'Проходы через стены и препятствия не проверены.',
              style: Theme.of(context).textTheme.bodySmall),
            if (data.hasManual) const Text('Ручные маршруты сохраняют свой слой и запас.'),
            Align(alignment: Alignment.centerLeft, child: TextButton(
              key: const ValueKey('auto-route-toggle-all'),
              onPressed: () => setState(() {
                if (data.selected.length == data.targets.length) {
                  data.selected.clear();
                } else {
                  data.selected.addAll(data.targets.keys);
                }
                focus = null;
              }), child: Text(data.selected.length == data.targets.length ? 'Снять выбор' : 'Выбрать все'))),
            for (final ids in groups.values) group(ids),
          ],
        ])),
        if (!empty) Padding(padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (warning != null) Text(warning!)
            else if (data.panelId == null) const Text('Выбери щит')
            else if (data.selected.any(data.errors.containsKey)) const Text('Проверь точки с ошибками')
            else ...[
              Text('По плану ${_m(data.length - data.vertical)} · по высоте ${_m(data.vertical)}',
                style: Theme.of(context).textTheme.bodySmall),
              if (meter != null && data.ready) Text('С запасом · ${_m(meter)}'),
            ],
            const SizedBox(height: 5),
            FilledButton(key: const ValueKey('auto-route-save'), onPressed: data.ready ? save : null,
              child: Text('Добавить в журнал · ${data.selected.length} · ${_m(data.length)}')),
          ])),
      ]))),
    );
  }
}

class _Paths extends CustomPainter {
  _Paths(this.paths, this.at, this.focus);
  final List<CableProposal> paths;
  final Offset Function(ElectricalRouteVertex) at;
  final String? focus;

  @override
  void paint(Canvas canvas, Size size) {
    if (paths.isEmpty) return;
    final dim = Paint()..color = const Color(0x60000000);
    canvas.drawRect(Offset.zero & size, dim);
    final ordered = [...paths.where((r) => r.cable.toPointId != focus),
                     ...paths.where((r) => r.cable.toPointId == focus)];
    for (final item in ordered) {
      final path = item.path;
      final selected = item.cable.toPointId == focus;
      final color = path.methods.contains(ElectricalInstallationMethod.inFloor)
          ? const Color(0xFF61D8FB) : const Color(0xFFFFBD73);
      final stroke = Paint()..color = color.withValues(alpha: selected || focus == null ? 1 : .25)
        ..strokeCap = StrokeCap.round..strokeWidth = selected ? 4 : 2;
      for (var i = 1; i < path.vertices.length; i++) {
        final a = at(path.vertices[i-1]), b = at(path.vertices[i]);
        if ((a-b).distance > .01) canvas.drawLine(a,b,stroke);
      }
    }
    for (final item in ordered) {
      final pos = at(item.path.vertices.last);
      canvas.drawCircle(pos, 7, Paint()..color = const Color(0xFF28221D));
      canvas.drawCircle(pos, 5, Paint()..color = item.cable.toPointId == focus
          ? Colors.white : const Color(0xFFFFD89E));
    }
    final panel = at(paths.first.path.vertices.first);
    canvas.drawRect(Rect.fromCenter(center: panel, width: 18, height: 18),
        Paint()..color = const Color(0xFF181817));
    canvas.drawRect(Rect.fromCenter(center: panel, width: 12, height: 12),
        Paint()..color = const Color(0xFF93EAC4));
  }

  @override
  bool shouldRepaint(_Paths oldDelegate) => true;
}
