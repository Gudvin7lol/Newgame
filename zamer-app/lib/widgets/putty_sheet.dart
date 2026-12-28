import 'package:flutter/material.dart';
import '../services/putty_takeoff.dart';
import '../models/models.dart';

class PuttySheet extends StatefulWidget {
  const PuttySheet(this.rooms, {super.key, this.initialRoom, this.onSaveTile, this.onApply, this.floorId, this.thresholds = 0});
  final Future<void> Function(PuttyRoom, RoomMaterialSettings, double)? onApply;
  final double thresholds;
  final Future<void> Function(PuttyRoom, double)? onSaveTile;
  final String? floorId;
  final List<PuttyRoom> rooms;
  final PuttyRoom? initialRoom;

  @override
  State<PuttySheet> createState() => _PuttySheetState();
}

class _PuttySheetState extends State<PuttySheet> {
  PuttyRoom? room;
  bool wallpaper = false, glass = false;
  double? roll, waste, glue, bucket;
  int revision = 0;
  @override
  void initState() {
    super.initState();
    select(widget.initialRoom);
  }

  void select(PuttyRoom? target) {
    room = target;
    surface = target == null && widget.onApply != null ? 3 : 0;
    // Standalone calculator has no project write path. Keep its unit-rate trial.
    final s = widget.onApply == null ? null : target?.settings;
    revision++;
    layers = s?.puttyCoats ?? 1;
    rate = s?.puttyKgM2Coat ?? 1;
    thickness = s?.puttyThicknessMm ?? 1;
    bag = s?.puttyBagKg ?? 20;
    reserve = s?.puttyReservePct ?? 0;
    wallpaper = s?.underWallpaper ?? false;
    glass = s?.glassFleece ?? false;
    roll = s?.fleeceRollM2 ?? 50;
    waste = s?.fleeceWastePct ?? 10;
    glue = s?.fleeceGlueKgM2 ?? 0;
    bucket = s?.fleeceGluePackKg ?? 0;
  }
  int surface = 0, layers = 1;
  double? rate = 1, bag = 20, reserve = 0, thickness = 1;
  final edited = <PuttyRoom,double?>{};
  bool saving = false;
  double? tileOf(PuttyRoom r) => edited.containsKey(r) ? edited[r] : r.tile;

  Widget input(String label, String key, String initial, void Function(double?) save) {
    return TextFormField(
      key: ValueKey(key), initialValue: initial,
      decoration: InputDecoration(labelText: label, isDense: true),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      onChanged: (v) => setState(() {
        final n = double.tryParse(v.trim().replaceAll(',', '.'));
        save(n == null || !n.isFinite || n > 10000 || n < 0 ? null : n);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.rooms.isEmpty) {
      return const Padding(padding: EdgeInsets.all(28),
        child: Text('Замкните контур комнаты для расчёта шпаклёвки.'));
    }
    final selection = room == null ? widget.rooms : [room!];
    final invalid = selection.where((r) =>
      tileOf(r) == null || r.reviewReasonFor(tileOf(r)!) != null).firstOrNull;
    final order = surface == 3 ? ApartmentPuttyOrder(selection) : null;
    final valid = surface != 3 && (rate ?? 0) > 0 && (thickness ?? 0) > 0 && (bag ?? 0) >= .001 &&
      reserve != null && (surface == 1 || invalid == null);
    final result = valid ? PuttyTakeoff(
      selection.map((r) => PuttyRoom(r.floorId,r.faceKey,r.name,r.walls,r.openings,
        r.ceiling,tileOf(r) ?? 0,r.newTile)),
      kgPerLayer: rate!, layers: layers, thicknessMm: thickness!,
      bagKg: bag!, reservePercent: reserve!, walls: surface != 1, ceiling: surface != 0,
    ) : null;
    String number(double value) => value.toStringAsFixed(2).replaceAll('.', ',');
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(18, 0, 18, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Шпаклёвка', style: Theme.of(context).textTheme.titleLarge),
        DropdownButton<int>(
          isExpanded: true,
          value: room == null ? -1 : widget.rooms.indexOf(room!),
          items: [
            const DropdownMenuItem(value: -1, child: Text('Вся квартира')),
            for (final (i, r) in widget.rooms.indexed)
              DropdownMenuItem(value: i, child: Text(r.name, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (i) => setState(() => select(i == null || i < 0 ? null : widget.rooms[i])),
        ),
        Wrap(spacing: 6, children: [
          if (room == null && widget.onApply != null)
            ChoiceChip(label: const Text('По комнатам'), selected: surface == 3,
              showCheckmark: false, onSelected: (_) => setState(() => surface = 3)),
          for (final (i, label) in ['Стены', 'Потолок', 'Вместе'].indexed)
            ChoiceChip(label: Text(label), selected: surface == i, showCheckmark: false,
              onSelected: (_) => setState(() => surface = i)),
        ]),
        const SizedBox(height: 12),
        if (order != null) ...[
          if (order.issues.isNotEmpty) ...[
            const Text('Расчёт неполный'),
            for (final issue in order.issues) Text(issue),
          ] else if (order.rows.isEmpty)
            const Text('Нет стен с назначенной шпаклёвкой')
          else ...[
            Text('${number(order.totalKg)} кг · ${number(order.totalM2)} м²',
              style: Theme.of(context).textTheme.headlineSmall),
            for (final e in order.bags.entries)
              Text('${e.value} меш. × ${number(e.key)} кг'),
            ExpansionTile(tilePadding: EdgeInsets.zero,
              title: Text('Стены · помещений ${order.rows.length}'),
              children: [
                for (final (r, mix) in order.rows)
                  ListTile(contentPadding: EdgeInsets.zero,
                    title: Text(r.name),
                    subtitle: Text('${number(mix.area)} м² · ${number(mix.kg)} кг'
                      '${r.manualPuttyM2 == null ? "" : " · объём задан вручную"}'),
                    onTap: () => setState(() => select(r))),
              ]),
          ],
        ] else ...[
        if (room == null && surface == 0) const Text('Пробный расчёт по одной норме для всех стен'),
        if (room?.manualPuttyM2 != null && surface == 0)
          Text('В смете ручной объём ${number(room!.manualPuttyM2!)} м². Здесь показана геометрия.'),
        if (result != null) ...[
          Text('${number(result.kg)} кг  ·  ${result.bags} меш.', style: Theme.of(context).textTheme.headlineSmall),
          if (surface != 1) ...[
            Text('До вычетов ${number(result.area + result.deducted + result.tile)} м²'),
            Text('Проёмы −${number(result.deducted)} → ${number(result.area + result.tile)} м²'),
            if(selection.any((r) => r.newTile > 0))
              Text('Новая плитка −${number(selection.fold<double>(0,(n,r)=>n+r.newTile))} м²'),
            Text('Оставляемая плитка −${number(selection.fold<double>(0,(n,r)=>n+(tileOf(r)??0)))} → ${number(result.area)} м²'),
          ] else Text('Потолок ${number(result.area)} м²'),
        ] else Text(invalid != null ? '${invalid.name} · ${invalid.reviewReasonFor(tileOf(invalid) ?? -1)}' :
          'Проверьте расход, толщину, вес мешка и запас.'),
        if (surface != 1 && room != null && room!.floorId == widget.floorId && widget.onSaveTile != null)
          Padding(padding: const EdgeInsets.only(top: 14), child: Row(children: [
            Expanded(child: input('Оставляем плитку, м²', 'tile-${room!.faceKey}',
                (tileOf(room!) ?? 0).toString(), (v) => edited[room!] = v)),
            IconButton(tooltip: 'Сохранить площадь в комнате', icon: const Icon(Icons.save_outlined),
              onPressed: saving || invalid != null ? null : () async {
                final selected = room!;
                setState(() => saving = true);
                try {
                  await widget.onSaveTile!(selected, tileOf(selected)!);
                  if (mounted) Navigator.of(context).pop();
                } finally {
                  if (mounted) setState(() => saving = false);
                }
              }),
          ])),
        KeyedSubtree(key: ValueKey(revision), child: Column(children: [
        Row(children: [
          const Expanded(child: Text('Слоёв')),
          IconButton(onPressed: layers > 1 ? () => setState(() => layers--) : null, icon: const Icon(Icons.remove)),
          Text('$layers'),
          IconButton(onPressed: layers < 99 ? () => setState(() => layers++) : null, icon: const Icon(Icons.add)),
        ]),
        const SizedBox(height: 6),
        input('Расход, кг/м² на 1 мм', 'putty-rate', rate?.toString() ?? '', (n) => rate = n),
        const SizedBox(height: 14),
        input('Толщина одного слоя, мм', 'putty-thickness', thickness?.toString() ?? '', (n) => thickness = n),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: input('Мешок, кг', 'putty-bag', bag?.toString() ?? '', (n) => bag = n)),
          const SizedBox(width: 10),
          Expanded(child: input('Запас, %', 'putty-reserve', reserve?.toString() ?? '', (n) => reserve = n)),
        ]),
        const SizedBox(height: 12),
        if (surface == 0 && room != null && widget.onApply != null &&
            room!.floorId == widget.floorId) ...[
          Wrap(spacing: 8, children: [
            for (final option in [false, true])
              ChoiceChip(label: Text(option ? 'Под обои' : 'Под покраску'),
                showCheckmark: false, selected: wallpaper == option,
                onSelected: saving ? null : (_) => setState(() => wallpaper = option)),
          ]),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Стеклохолст'),
            value: glass, onChanged: saving ? null : (v) => setState(() => glass = v)),
          if (glass) ...[
            input('Рулон, м²', 'roll', roll?.toString() ?? '', (v) => roll = v),
            const SizedBox(height: 12),
            input('Запас полотна, %', 'waste', waste?.toString() ?? '', (v) => waste = v),
            const SizedBox(height: 12),
            input('Клей, кг/м²', 'glue', glue?.toString() ?? '', (v) => glue = v),
            const SizedBox(height: 12),
            input('Ведро клея, кг', 'bucket', bucket?.toString() ?? '', (v) => bucket = v),
            if (result != null && (glue ?? 0) > 0 && waste != null)
              Text('Полотно ${number(result.area * (1 + waste! / 100))} м² · клей ${number(result.area * glue!)} кг')
            else const Text('Проверьте нормы на упаковке'),
          ],
          const SizedBox(height: 8),
          Text(wallpaper ? 'Включит шпаклёвку и уберёт окраску из расчёта. Обои отдельно.'
              : 'Включит шпаклёвку и окраску стен в расчёт.'),
          FilledButton.icon(icon: const Icon(Icons.done), label: const Text('Применить к комнате'),
            onPressed: saving || result == null || result.area <= 0 ||
                (glass && (waste == null || [roll, glue, bucket].any((n) => (n ?? 0) < .001)))
                ? null : () async {
              final chosen = room!;
              final s = RoomMaterialSettings.fromJson(
                  (chosen.settings ?? RoomMaterialSettings()).toJson())
                ..wallPutty = true ..wallPaint = !wallpaper ..underWallpaper = wallpaper
                ..puttyCoats = layers ..puttyThicknessMm = thickness!
                ..puttyKgM2Coat = rate! ..puttyBagKg = bag! ..puttyReservePct = reserve!
                ..glassFleece = glass;
              if (glass) {
                s..fleeceRollM2 = roll! ..fleeceWastePct = waste!
                 ..fleeceGlueKgM2 = glue! ..fleeceGluePackKg = bucket!;
              }
              setState(() => saving = true);
              try {
                await widget.onApply!(chosen, s, tileOf(chosen)!);
                if (mounted) Navigator.of(context).pop();
              } finally {
                if (mounted) setState(() => saving = false);
              }
            }),
        ] else const Text('Предварительный расчёт. Для сметы выберите комнату и стены.'),
        ])),
        ],
        const Divider(),
        Text('Плинтус без дверей · ${number(selection.fold<double>(0, (n,r) => n + r.skirting))} м'),
        Text('Откосы с этой стороны · 2 боковины и верх'),
        Text('Окна ${number(selection.fold<double>(0, (n,r) => n + r.windowReveals))} м · '
          'двери ${number(selection.fold<double>(0, (n,r) => n + r.doorReveals))} м'),
        if (selection.any((r) => r.reviewOpenings > 0))
          const Text('Арки и неполные проёмы исключены из откосов. Проверьте вручную.'),
        const Text('Откосы считаются отдельно от стен.'),

        if (room == null && widget.thresholds > 0) ...[
          const Divider(),
          Text('Пол · ${number(selection.fold<double>(0,(sum,r)=>sum+r.ceiling))} м²'
            ' + ${widget.thresholds.toStringAsFixed(3).replaceAll(".",",")} м² в дверях'),
          Text('Всего с порогами ${(selection.fold<double>(0,(sum,r)=>sum+r.ceiling)+widget.thresholds).toStringAsFixed(3).replaceAll(".",",")} м²'),
        ],
      ]),
    );
  }
}
