import 'package:flutter/material.dart';
import '../services/putty_takeoff.dart';

class PuttySheet extends StatefulWidget {
  const PuttySheet(this.rooms, {super.key, this.initialRoom, this.onSaveTile, this.floorId, this.thresholds = 0});
  final double thresholds;
  final Future<void> Function(PuttyRoom, double)? onSaveTile;
  final String? floorId;
  final List<PuttyRoom> rooms;
  final PuttyRoom? initialRoom;

  @override
  State<PuttySheet> createState() => _PuttySheetState();
}

class _PuttySheetState extends State<PuttySheet> {
  late PuttyRoom? room = widget.initialRoom;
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
    final valid = (rate ?? 0) > 0 && (thickness ?? 0) > 0 && (bag ?? 0) >= .001 &&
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
          onChanged: (i) => setState(() => room = i == null || i < 0 ? null : widget.rooms[i]),
        ),
        Wrap(spacing: 6, children: [
          for (final (i, label) in ['Стены', 'Потолок', 'Вместе'].indexed)
            ChoiceChip(label: Text(label), selected: surface == i, showCheckmark: false,
              onSelected: (_) => setState(() => surface = i)),
        ]),
        const SizedBox(height: 12),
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
                } finally {
                  if (mounted) setState(() => saving = false);
                }
              }),
          ])),
        Row(children: [
          const Expanded(child: Text('Слоёв')),
          IconButton(onPressed: layers > 1 ? () => setState(() => layers--) : null, icon: const Icon(Icons.remove)),
          Text('$layers'),
          IconButton(onPressed: layers < 99 ? () => setState(() => layers++) : null, icon: const Icon(Icons.add)),
        ]),
        const SizedBox(height: 6),
        input('Расход, кг/м² на 1 мм', 'putty-rate', '1', (n) => rate = n),
        const SizedBox(height: 14),
        input('Толщина одного слоя, мм', 'putty-thickness', '1', (n) => thickness = n),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: input('Мешок, кг', 'putty-bag', '20', (n) => bag = n)),
          const SizedBox(width: 10),
          Expanded(child: input('Запас, %', 'putty-reserve', '0', (n) => reserve = n)),
        ]),
        const SizedBox(height: 12),
        const Text('Укажите расход с упаковки для своей толщины слоя. Откосы не включены.'),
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
