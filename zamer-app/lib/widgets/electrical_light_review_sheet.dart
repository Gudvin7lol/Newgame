import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/electrical_light_control_service.dart';
import '../services/electrical_light_review.dart';

enum _Page { lamps, keys, groups }

class ElectricalLightReviewSheet extends StatefulWidget {
  const ElectricalLightReviewSheet({super.key, required this.review,
    required this.floor, required this.controllerLabel, required this.active});

  final ElectricalLightReview review;
  final FloorPlan floor;
  final String Function(ElectricalLightGroup group) controllerLabel;
  final Set<String> active;

  @override
  State<ElectricalLightReviewSheet> createState() => _ReviewState();
}

class _ReviewState extends State<ElectricalLightReviewSheet> {
  late _Page page;
  late final Map<String, ElectricalPoint> points;

  @override
  void initState() {
    super.initState();
    final r = widget.review;
    page = r.issues.isNotEmpty ? _Page.groups :
        r.lamps.isNotEmpty ? _Page.lamps :
        r.freeKeys.isNotEmpty ? _Page.keys : _Page.groups;
    points = {for (final p in widget.floor.electricalPoints) p.id: p};
  }

  String name(ElectricalPoint p) => p.label.trim().isEmpty ? p.type.label : p.label.trim();

  Widget tab(_Page value, String title) {
    final selected = value == page;
    final colors = Theme.of(context).colorScheme;
    return Expanded(child: Semantics(selected: selected, child: TextButton(
      key: ValueKey('review-tab-${value.name}'),
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        foregroundColor: selected ? colors.onPrimary : colors.onSurface,
        backgroundColor: selected ? colors.primary : Colors.transparent,
      ),
      onPressed: () => setState(() => page = value),
      child: FittedBox(child: Text(title, maxLines: 1)),
    )));
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.review;
    final note = switch (page) {
      _Page.lamps => r.lamps.isEmpty ? 'Ламп без связи нет' :
          !r.hasSwitch ? 'Добавь выключатель на план' : 'Выбери лампу, затем нажми на выключатель на плане',
      _Page.keys => r.freeKeys.isEmpty ? 'Свободных клавиш нет' :
          r.lampCount == 0 ? 'Добавь светильник на план' : 'Выбери свободную клавишу и отметь лампы на плане',
      _Page.groups => r.groups.isEmpty ? 'Нет групп для проверки' :
          'Нажми на группу, чтобы включить только её',
    };
    return SafeArea(top: false, child: SizedBox(
      height: MediaQuery.sizeOf(context).height * .68,
      child: Column(children: [
        Padding(padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            Expanded(child: Text('Связи освещения', style: Theme.of(context).textTheme.titleMedium)),
            IconButton(tooltip: 'Закрыть список', onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close)),
          ])),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Row(children: [
          tab(_Page.lamps, 'Лампы · ${r.lamps.length}'),
          tab(_Page.keys, 'Клавиши · ${r.freeKeys.length}'),
          tab(_Page.groups, 'Группы · ${r.groups.length + r.issues.length}'),
        ])),
        Padding(padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
          child: Align(alignment: Alignment.centerLeft,
            child: Text(note, style: Theme.of(context).textTheme.bodySmall))),
        Expanded(child: ListView(key: ValueKey(page), padding: const EdgeInsets.only(bottom: 12),
          children: [
            if (page == _Page.lamps)
              for (final p in r.lamps)
                ListTile(key: ValueKey('review-lamp-${p.id}'),
                  leading: const Icon(Icons.lightbulb_outline),
                  title: Text(name(p)), subtitle: Text(p.type.label),
                  enabled: r.hasSwitch,
                  trailing: const Icon(Icons.add_link),
                  onTap: () => Navigator.pop(context, p)),
            if (page == _Page.keys)
              for (final o in r.freeKeys)
                ListTile(key: ValueKey('review-key-${o.pointId}-${o.mechanismId}-${o.channel}'),
                  leading: const Icon(Icons.touch_app_outlined),
                  title: Text(name(points[o.pointId]!)),
                  subtitle: Text(o.kind == ElectricalLightControlKind.intermediate
                      ? 'Добавляется к паре проходных выключателей'
                      : points[o.pointId]!.modules.length > 1
                          ? o.name : 'Клавиша ${o.channel}'),
                  enabled: r.lampCount > 0 && o.kind != ElectricalLightControlKind.intermediate,
                  trailing: o.kind == ElectricalLightControlKind.intermediate
                      ? null : const Icon(Icons.add_link),
                  onTap: () => Navigator.pop(context, o)),
            if (page == _Page.groups) ...[
              for (final issue in r.issues)
                ListTile(leading: const Icon(Icons.warning_amber_rounded, color: Colors.amber),
                  title: Text(issue.group.name), subtitle: Text(issue.reason),
                  trailing: const Icon(Icons.settings_outlined),
                  onTap: () => Navigator.pop(context, issue.group)),
              for (final g in r.groups)
                ListTile(key: ValueKey('review-group-${g.id}'),
                  leading: Icon(widget.active.contains(g.id) ? Icons.lightbulb : Icons.lightbulb_outline,
                      color: widget.active.contains(g.id) ? Colors.amber : null),
                  title: Text(widget.controllerLabel(g)),
                  subtitle: Text(g.lightIds.map((id) => name(points[id]!)).join(', '),
                      maxLines: 2, overflow: TextOverflow.ellipsis),
                  trailing: const Icon(Icons.play_circle_outline),
                  onTap: () => Navigator.pop(context, g)),
            ],
          ])),
      ]),
    ));
  }
}
