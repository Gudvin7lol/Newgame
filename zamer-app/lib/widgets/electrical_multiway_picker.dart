import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/electrical_light_control_service.dart';
import '../services/electrical_multiway_draft.dart';
import '../services/plan_visibility_service.dart';
import 'cad_plan_painter.dart';
import 'electrical_icon_assets.dart';
import 'electrical_plan_painter.dart';

class ElectricalMultiwayPicker extends StatefulWidget {
  const ElectricalMultiwayPicker({super.key, required this.floor,
    required this.initial, required this.fit, required this.assets,
    required this.furniture, required this.nextLabel});

  final FloorPlan floor;
  final ElectricalLightGroup initial;
  final ({double scale, Offset origin}) Function(Size) fit;
  final ElectricalIconAssets assets;
  final bool furniture;
  final String nextLabel;

  @override
  State<ElectricalMultiwayPicker> createState() => _PickerState();
}

class _PickerState extends State<ElectricalMultiwayPicker> {
  late final draft = ElectricalMultiwayDraft(widget.floor, widget.initial);
  final camera = TransformationController();
  String? notice;

  @override
  void dispose() {
    camera.dispose();
    super.dispose();
  }

  Future<void> choose(List<ElectricalLightControlOption> choices) async {
    if (choices.isEmpty) return;
    if (choices.every(draft.busy)) {
      setState(() => notice = 'Здесь все клавиши заняты другой группой');
      return;
    }
    final choice = choices.length == 1 ? choices.single :
        await showModalBottomSheet<ElectricalLightControlOption>(
          context: context, showDragHandle: true, useSafeArea: true,
          builder: (sheet) => SafeArea(top: false, child: ListView(
            shrinkWrap: true, children: [
              const ListTile(title: Text('Выбери клавишу')),
              for (final o in choices)
                ListTile(
                  key: ValueKey('light-extra-${o.pointId}-${o.mechanismId}-${o.channel}'),
                  title: Text(o.name),
                  subtitle: Text(draft.busy(o) ? 'Уже занята' :
                      o.kind == ElectricalLightControlKind.twoWay ? 'Проходной' : 'Перекрёстный'),
                  trailing: draft.selected(o) ? const Icon(Icons.check_circle) : null,
                  enabled: !draft.busy(o),
                  onTap: draft.busy(o) ? null : () => Navigator.pop(sheet, o),
                ),
            ],
          )),
        );
    if (!mounted || choice == null) return;
    setState(() {
      draft.toggle(choice);
      notice = null;
    });
  }

  void hit(Offset at, ElectricalPlanPainter painter) {
    var distance = 25.0;
    String? id;
    for (final p in widget.floor.electricalPoints) {
      if (!painter.controllerBadges.containsKey(p.id)) continue;
      final d = (painter.marker(p) - at).distance;
      if (d < distance) {
        distance = d;
        id = p.id;
      }
    }
    if (id == null || id == widget.initial.pointId) {
      setState(() => notice = id == null ? null : 'Это первый проходной. Выбери второй на плане');
      return;
    }
    choose(draft.options[id]!);
  }

  Widget plan(BuildContext context, BoxConstraints box) {
    final t = widget.fit(box.biggest);
    final badges = draft.badges;
    final painter = ElectricalPlanPainter(floor: widget.floor, scale: t.scale,
      origin: t.origin, faceMarkers: true, overlayOnly: true, darkMode: true,
      iconAssets: widget.assets, showPointLabels: false, showLegacyLines: false,
      controllerBadges: badges, lightModePointIds: badges.keys.toSet(),
      batchSelectedIds: draft.path.toSet(), controllerPath: draft.path);
    return InteractiveViewer(
      transformationController: camera, maxScale: 6,
      child: GestureDetector(behavior: HitTestBehavior.opaque,
        onTapUp: (d) => hit(d.localPosition, painter),
        child: CustomPaint(key: const ValueKey('multiway-plan'),
          painter: CadPlanPainter(floor: widget.floor, mmToPx: t.scale, origin: t.origin,
            showGrid: true, showDimensions: false,
            visibleCategories: <PlanDisplayLayer>{
              PlanDisplayLayer.floorFinishes, PlanDisplayLayer.walls,
              PlanDisplayLayer.openings, PlanDisplayLayer.structures,
              if (widget.furniture) ...[PlanDisplayLayer.furniture, PlanDisplayLayer.sanitary],
            }),
          foregroundPainter: painter, child: const SizedBox.expand()),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final result = draft.result;
    final hint = !draft.hasPartner
        ? 'Нет свободной пары. Вернись на план и задай другому выключателю тип «Проходной».'
        : notice ?? (result == null ? 'Нажми второй проходной на плане'
        : 'Добавь перекрёстные по желанию. Повторный тап уберёт точку.');
    return Scaffold(
      appBar: AppBar(title: const Text('Выключатели', style: TextStyle(fontSize: 18)),
        actions: [
          if (draft.options.isNotEmpty)
            IconButton(tooltip: 'Выбрать из списка', icon: const Icon(Icons.list_rounded),
              onPressed: () => choose(draft.options.values.expand((v) => v).toList())),
          IconButton(tooltip: 'Весь план', icon: const Icon(Icons.fit_screen_outlined),
            onPressed: () => camera.value = Matrix4.identity()),
        ]),
      body: SafeArea(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: LayoutBuilder(builder: plan)),
        ConstrainedBox(constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .42),
          child: SingleChildScrollView(padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('П · проходной    К · перекрёстный    – · занят',
                  style: Theme.of(context).textTheme.labelSmall),
              const SizedBox(height: 8),
              Text(hint, style: Theme.of(context).textTheme.bodyMedium),
              const SizedBox(height: 12),
              if (!draft.hasPartner)
                FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Вернуться на план'))
              else
                FilledButton(key: const ValueKey('light-extra-confirm'),
                  onPressed: result == null ? null : () => Navigator.pop(context, result),
                  child: Text(result == null ? widget.nextLabel :
                      '${widget.nextLabel} · ${draft.path.length}')),
            ]))),
      ])),
    );
  }
}
