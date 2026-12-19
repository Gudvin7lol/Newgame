import 'dart:convert';
import 'package:flutter/material.dart';

import '../design_system/zamer_tokens.dart';
import '../models/electrical_design_draft.dart';
import '../models/models.dart';
import '../services/electrical_auto_groups.dart';
import '../services/electrical_design_engine.dart';
import 'electrical_consumer_draft_editor.dart';

class ElectricalPowerSummary extends StatelessWidget {
  const ElectricalPowerSummary({super.key, required this.totals, required this.lines});
  final ElectricalGroupTotals totals;
  final int lines;

  @override
  Widget build(BuildContext context) {
    Widget value(String label, String watts) => Expanded(child: Column(
      crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: Theme.of(context).textTheme.labelSmall),
        const SizedBox(height: 4),
        FittedBox(fit: BoxFit.scaleDown, child: Text(watts, style: const TextStyle(
            fontSize: 22, fontWeight: FontWeight.w600, color: ZamerColors.accent))),
      ]));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Групп · $lines     Точек · ${totals.count}'),
      const SizedBox(height: 12),
      Row(children: [value('Установленная', totals.power), const SizedBox(width: 8),
        value('Расчётная', totals.calculated)]),
      const SizedBox(height: 8),
      if (totals.missing.isNotEmpty)
        Text('Не хватает данных · ${totals.missing.length}. * Сумма по заполненным точкам.',
          style: Theme.of(context).textTheme.bodySmall),
      if (totals.estimates > 0)
        Text('С оценкой из справочника · ${totals.estimates}', style: Theme.of(context).textTheme.bodySmall),
    ]);
  }
}

class ElectricalAutoGroupsView extends StatefulWidget {
  const ElectricalAutoGroupsView({super.key, required this.floor});
  final FloorPlan floor;
  @override
  State<ElectricalAutoGroupsView> createState() => _AutoGroupsState();
}

class _AutoGroupsState extends State<ElectricalAutoGroupsView> {
  late final data = ElectricalAutoGroups(widget.floor);
  bool onlyMissing = false;

  Future<void> edit(String id) async {
    final next = await showModalBottomSheet<ElectricalConsumerDraft>(
      context: context, isScrollControlled: true, useSafeArea: true,
      builder: (_) => ElectricalConsumerDraftEditor(
        point: data.names.points[id]!, initial: data.initial(id)),
    );
    if (!mounted || next == null) return;
    setState(() {
      data.edit(next);
      if (data.totals.missing.isEmpty) onlyMissing = false;
    });
  }

  Widget row(String id) {
    final c = data.result.consumers[id];
    final p = data.names.points[id]!;
    final outlets = p.modules.where((m) => m == ElectricalModuleType.socket220).length;
    final text = <String>[
      if (c == null) 'Укажи тип прибора'
      else ...[
        if (c.kind == ElectricalConsumerKind.sockets && outlets > 1) 'Розеток · $outlets',
        if (c.estimated) 'Оценка',
        c.installedWatts == null ? 'Нужна мощность' : electricalWatts(c.installedWatts),
        c.demandFactor == null ? 'Нужен К спроса' :
            '× ${c.demandFactor.toString().replaceAll('.', ',')}',
        if (c.calculatedWatts != null) '= ${electricalWatts(c.calculatedWatts)}',
      ],
    ];
    return ListTile(key: ValueKey('auto-load-$id'),
      title: Text(data.names.point(id)),
      subtitle: Text(text.join('  ')),
      trailing: const Icon(Icons.edit_outlined, size: 18), onTap: () => edit(id));
  }

  Widget group(ElectricalLineProposal line) {
    final totals = ElectricalGroupTotals(data.result, line);
    final locked = data.result.consumers[line.pointIds.first]?.lockedLineId != null;
    final errors = data.result.issues.where((i) =>
        i.subjectId == line.id && i.severity == ElectricalIssueSeverity.error);
    return Card(clipBehavior: Clip.antiAlias, child: ExpansionTile(
      key: PageStorageKey('auto-line-${line.id}'),
      tilePadding: const EdgeInsets.symmetric(horizontal: 12),
      title: Text(data.names.line(line, data.result), style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text([
        if (locked) 'Вручную',
        'Точек · ${line.pointIds.length}',
        'Уст. ${totals.power}',
        'Расч. ${totals.calculated}',
        if (totals.estimates > 0) 'Оценка',
        if (totals.missing.isNotEmpty) 'Заполнить · ${totals.missing.length}',
        if (errors.isNotEmpty) 'Проверь группу',
      ].join('   ')),
      children: [
        for (final issue in errors) ListTile(title: Text(issue.message)),
        for (final id in line.pointIds) row(id),
      ],
    ));
  }

  @override
  Widget build(BuildContext context) {
    final result = data.result;
    final totals = data.totals;
    final blockers = result.issues.where((i) => const {
      'ERR_DUPLICATE_POINT', 'ERR_MIXED_LINE', 'ERR_DEDICATED_MERGED',
      'ERR_STALE_LINE_OVERRIDE', 'ERR_THREE_PHASE_LINE',
    }.contains(i.code));
    final blocked = blockers.isNotEmpty;
    final changed = jsonEncode(widget.floor.electricalDesignDraft?.toJson()) != jsonEncode(data.design.toJson());
    return Scaffold(
      appBar: AppBar(title: const Text('Автогруппировка', style: TextStyle(fontSize: 18))),
      body: SafeArea(child: Column(children: [
        Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(12, 4, 12, 20), children: [
          Padding(padding: const EdgeInsets.all(10),
            child: ElectricalPowerSummary(totals: totals, lines: result.lines.length)),
          if (data.suggestions.isNotEmpty)
            Card(child: SwitchListTile.adaptive(
              key: const ValueKey('auto-estimates'),
              title: const Text('Подставить оценки'),
              subtitle: Text('Только пустые точки · ${data.suggestions.length}. Сверь значения с приборами.'),
              value: data.useEstimates, onChanged: (v) => setState(() {
                data.setEstimates(v);
                if (data.totals.missing.isEmpty) onlyMissing = false;
              }))),
          if (totals.count == 0) const ListTile(title: Text('Добавь розетку, светильник или прибор на план')),
          if (totals.count > 0) Padding(padding: const EdgeInsets.all(8), child: Text(
            'Группы по комнатам и типу нагрузки. Названия точек и групп на плане сохранятся. '
            'Открой группу и нажми на прибор, чтобы изменить данные.',
            style: Theme.of(context).textTheme.bodySmall)),
          if (totals.missing.isNotEmpty)
            Align(alignment: Alignment.centerLeft, child: FilterChip(
              key: const ValueKey('auto-incomplete'),
              label: Text('Заполнить · ${totals.missing.length}'), selected: onlyMissing,
              onSelected: (v) => setState(() => onlyMissing = v))),
          if (onlyMissing)
            for (final id in totals.missing) row(id)
          else ...[
            for (final i in result.issues)
              if (i.code == 'MISSING_CONSUMER_CLASS') row(i.subjectId!),
            for (final line in result.lines) group(line),
          ],
          if (blocked)
            for (final i in blockers)
              ListTile(leading: const Icon(Icons.error_outline), title: Text(i.message)),
        ])),
        Padding(padding: const EdgeInsets.fromLTRB(12, 6, 12, 10), child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(blocked ? 'Исправь ошибки перед применением' :
              result.hasErrors ? 'Есть замечания в «Щит → Проверки». Сохранится черновик.' :
              'Предварительный расчёт. Провода и защита не меняются.',
              textAlign: TextAlign.center, style: Theme.of(context).textTheme.labelSmall),
            const SizedBox(height: 6),
            FilledButton(key: const ValueKey('auto-apply'),
              onPressed: !changed ? () => Navigator.pop(context) :
                  blocked || result.lines.isEmpty ? null : () => Navigator.pop(context, data.design),
              child: Text(!changed ? 'Готово' : 'Применить группы')),
          ])),
      ])),
    );
  }
}
