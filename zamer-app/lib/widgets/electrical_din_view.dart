import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../design_system/zamer_tokens.dart';
import '../models/electrical_design_draft.dart';
import '../models/electrical_din_draft.dart';
import '../services/electrical_auto_groups.dart';
import '../services/electrical_din_layout.dart';
import '../services/electrical_panel_catalog.dart';

const _tones = [
  Color(0xFFA8C5C6), Color(0xFFB6BE8A), Color(0xFFE0BE8B),
  Color(0xFFD59C80), Color(0xFFBBA695), Color(0xFFDEC879),
];
Color _tone(int i) => _tones[i % _tones.length];

class ElectricalDinRails extends StatelessWidget {
  const ElectricalDinRails({super.key, required this.layout, required this.open,
      this.moving, this.place, this.summary = false, this.openHead});
  final ValueChanged<int>? openHead;
  final ElectricalDinLayout layout;
  final ValueChanged<int> open;
  final int? moving;
  final void Function(int, int)? place;
  final bool summary;

  String _tag(int index) {
    final line=layout.lines[index], item=layout.design.lineOverrides[line.id];
    final ids=item?.pointIdsSnapshot;
    if(ids!=null && (ids.length!=line.pointIds.length || !ids.toSet().containsAll(line.pointIds))) return '?';
    if(item?.breakerAmps==null) return layout.phase(index);
    return '${item!.curve ?? ""}${item.breakerAmps!.toString().replaceFirst(RegExp(r"\.0$"),"")} А';
  }

  Widget slot(int row, int col, double pitch) {
    final index = layout.slots[row][col] ?? -2;
    final reserved = index == ElectricalDinLayout.reserve;
    final device = index >= 0;
    final head = index <= -3 ? layout.heads[-3-index] : null;
    final occupied = device || head!=null;
    if (moving==null && ((device && layout.places[index]!.slot!=col) ||
        (head!=null && layout.headPlaces[-3-index]!.slot!=col))) { return const SizedBox.shrink(); }
    final size = occupied && moving==null ? head?.width ?? layout.width(index) : 1;
    final canMove = moving!=null && !reserved && head==null &&
        (!device || !layout.pinned(index) || index==moving);
    final label = reserved ? 'Резерв' : device ? 'C${index + 1} · ${layout.title(index)}' : head?.name??'Свободно';
    final tone = device ? _tone(index) : head==null ? const Color(0xFF62584E) : const Color(0xFFDC9356);
    final product=occupied ? railProduct(layout,index) : null;
    final test=head!=null ? head.line!=null : device && layout.device(index)?.protection==ElectricalProtection.rcbo;
    Widget screw()=>Row(mainAxisAlignment:MainAxisAlignment.spaceAround,children:[
      for(var i=0;i<size;i++) const DecoratedBox(decoration:BoxDecoration(
        shape:BoxShape.circle,color:Color(0xFF797875)),child:Icon(Icons.add,size:10,color:Color(0xFFDFDCD5))),
    ]);
    Widget printLabel(String text,double height)=>SizedBox(height:height,child:FittedBox(
      child:Text(text,style:const TextStyle(fontWeight:FontWeight.w800,color:Color(0xFF312920)))));
    return SizedBox(width: pitch * size, child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 1),
      child: Semantics(label: 'Ряд ${row+1}, место ${col+1}. $label',
        child: Material(
          color: occupied && moving == null ? const Color(0xFFEEEAE2) :
              canMove ? const Color(0xFF465747) : const Color(0xFF302C29),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4),
            side: BorderSide(color: canMove ? const Color(0xFFACD7AA) :
                occupied ? tone : const Color(0xFF554B42))),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: device && moving == null
                ? ValueKey(summary ? 'cashmere-board-group-$index' : 'din-device-$index')
                : ValueKey('din-slot-$row-$col'),
            onTap: moving != null ? (canMove ? () => place!(row,col) : null)
                : device ? () => open(index) : head!=null && openHead!=null ? ()=>openHead!(head.line??-1) : null,
            child: occupied && moving == null ? Padding(padding:const EdgeInsets.symmetric(horizontal:2,vertical:4),
              child:Column(mainAxisAlignment:MainAxisAlignment.spaceBetween,children:[
                screw(),
                Container(height:4,color:product?.brand=='Schneider'?const Color(0xff32966e):
                  product==null?tone:const Color(0xffffb833)),
                printLabel(product?.brand??(test?'Δ':'—'),11),
                printLabel(product?.mark??(head==null?_tag(index):'${head.amps?.toInt()??"—"} А'),15),
                Row(children:[
                  Expanded(child:Container(height:20,margin:const EdgeInsets.symmetric(horizontal:2),
                    decoration:BoxDecoration(borderRadius:BorderRadius.circular(3),
                      gradient:const LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,
                        colors:[Color(0xff77716b),Color(0xff242223),Color(0xff484542)])),
                    alignment:Alignment.center,child:device && layout.pinned(index)?
                      const Icon(Icons.lock,size:11,color:Color(0xffffcf98)):
                      Container(height:2,width:11,color:Colors.white38))),
                  if(test && size>1) Container(width:15,height:15,color:const Color(0xffedb547),child:printLabel('T',12)),
                ]),
                Container(color:tone,alignment:Alignment.center,child:printLabel(head?.name??'C${index+1}',14)),
                screw(),
              ])) : Center(child: FittedBox(child: Text(reserved ? 'Р' : '${col+1}',
              style: TextStyle(fontSize: 12, color: canMove ? Colors.white :
                reserved ? ZamerColors.accent : const Color(0xFFB2A89D))))),
          ),
        ),
      )));
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
    final cols = layout.cabinet.columns;
    final pitch = math.max(moving == null ? 36.0 : 42.0, box.maxWidth / cols);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (pitch * cols > box.maxWidth + .01)
        const Text('Прокрути рейку вбок  ↔', style: ZamerTypography.caption),
      for (var r = 0; r < layout.rows; r++) ...[
        Padding(padding: const EdgeInsets.only(top: 10, bottom: 6),
          child: Text('Рейка ${r+1}     ·     свободно ${layout.slots[r].where((e) => e == null).length} из $cols',
              style: ZamerTypography.caption)),
        SingleChildScrollView(scrollDirection: Axis.horizontal,
          child: SizedBox(height: moving==null?108:76, width: pitch * cols + .01,
            child: Stack(children: [
              Positioned(left: 0, right: 0, top: 21, height: 34, child: DecoratedBox(
                decoration: BoxDecoration(color: const Color(0xFF746F67),
                  border: Border.symmetric(horizontal: BorderSide(
                    color: Colors.white.withValues(alpha:.28), width: 4))))),
              Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var col = 0; col < cols; col++) slot(r, col, pitch),
              ]),
            ]))),
      ],
    ]);
  });
}

class ElectricalDinView extends StatefulWidget {
  const ElectricalDinView({super.key, required this.layout});
  final ElectricalDinLayout layout;
  @override
  State<ElectricalDinView> createState() => _DinState();
}

class _DinState extends State<ElectricalDinView> {
  ElectricalDinLayout get data => widget.layout;
  final scroll = ScrollController();
  int? moving;
  String? message;

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void update(void Function() fn) {
    setState(() {
      message = null;
      try {
        fn();
      } on FormatException catch (e) {
        message = e.message;
      }
    });
  }

  Future<void> sizeSheet() async {
    var count = data.cabinet.rows;
    var cols = data.cabinet.columns;
    var reserved = data.cabinet.reserved;
    final done = await showModalBottomSheet<bool>(
      context: context, showDragHandle: true, isScrollControlled: true, useSafeArea: true,
      builder: (sheet) => StatefulBuilder(builder: (_, refresh) => SafeArea(
        top: false, child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(18,0,18,16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Размер щита', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            const Text('Модулей на рейке'),
            Wrap(spacing: 6, children: [
              for (final n in ElectricalDinDraft.sizes)
                ChoiceChip(key: ValueKey('din-cols-$n'), label: Text('$n'), selected: cols == n,
                  onSelected: (_) => refresh(() {
                    cols = n;
                    reserved = math.min(reserved, n);
                  })),
            ]),
            const SizedBox(height: 10),
            const Text('Количество реек'),
            Wrap(spacing: 6, children: [
              for (var n = 0; n <= ElectricalDinDraft.maxRows; n++)
                ChoiceChip(key: ValueKey('din-rows-$n'), label: Text(n == 0 ? 'Авто' : '$n'),
                  selected: count == n, onSelected: (_) => refresh(() => count = n)),
            ]),
            const SizedBox(height: 8),
            Text('Резерв в начале первой рейки · $reserved мод.'),
            Slider(key: const ValueKey('din-reserve'), value: reserved.toDouble(),
              divisions: cols, max: cols.toDouble(), label: '$reserved',
              onChanged: (v) => refresh(() => reserved = v.round())),
            FilledButton(key: const ValueKey('din-size-apply'), onPressed: () => Navigator.pop(sheet,true),
              child: const Text('Переразместить')),
          ])))));
    if (mounted && done == true) {
      update(() => data.resize(rows: count, columns: cols, reserved: reserved));
    }
  }

  Future<void> edit(int i) async {
    final old = data.getItem(i);
    final line = data.lines[i];
    final position = data.places[i];
    var width = data.width(i);
    var model = old?.model ?? '';
    final action = await showModalBottomSheet<String>(
      context: context, showDragHandle: true, useSafeArea: true, isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(builder: (_, refresh) => SafeArea(
        top: false, child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(18,0,18,16 + MediaQuery.viewInsetsOf(sheet).bottom),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('C${i+1} · ${data.title(i)}', style: Theme.of(sheet).textTheme.titleLarge),
            Text('${data.phase(i)}   ·   ${electricalWatts(line.demandWatts)}   ·   ${line.pointIds.map(data.names.point).join(', ')}',
              style: ZamerTypography.caption),
            if (data.issues[i] != null) Padding(padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(data.issues[i]!, style: TextStyle(color: Theme.of(sheet).colorScheme.error))),
            if (!data.stale(i)) ...[
              const SizedBox(height: 14),
              TextFormField(key: const ValueKey('din-model'), initialValue: model, maxLength: 48,
                decoration: const InputDecoration(labelText: 'Аппарат или модель', hintText: 'Можно оставить пустым'),
                onChanged: (value) => model = value),
              const Text('Ширина в модулях'),
              Wrap(spacing: 6, children: [
                for (var n = 1; n <= 6; n++)
                  ChoiceChip(key: ValueKey('din-width-$n'), label: Text('$n'),
                    selected: width == n, onSelected: (_) => refresh(() => width = n)),
              ]),
              const SizedBox(height: 8),
              if (data.fixed(i)) const Text('Место закреплено в параметрах линии.')
              else ...[
                OutlinedButton.icon(key: const ValueKey('din-move'), icon: const Icon(Icons.open_with),
                  label: const Text('Выбрать место на рейке'), onPressed: () => Navigator.pop(sheet, 'move')),
                if (position != null && !data.pinned(i))
                  TextButton(key: const ValueKey('din-pin'), onPressed: () => Navigator.pop(sheet,'pin'),
                    child: const Text('Закрепить здесь')),
                if (data.pinned(i))
                  TextButton(key: const ValueKey('din-unpin'), onPressed: () => Navigator.pop(sheet,'unpin'),
                    child: const Text('Вернуть автоматическое размещение')),
              ],
              FilledButton(key: const ValueKey('din-device-apply'),
                onPressed: () => Navigator.pop(sheet, 'apply'), child: const Text('Применить')),
            ] else
              FilledButton(key: const ValueKey('din-reset'), onPressed: () => Navigator.pop(sheet,'reset'),
                child: const Text('Сбросить старую привязку')),
          ])))));
    if (!mounted || action == null) return;
    update(() {
      if (action == 'reset') {
        data.reset(i);
        return;
      }
      final previous = old?.pinned == true ? (row: old!.row!, slot: old.slot!) : null;
      data.change(i, width: width, model: model,
        pin: action == 'pin' ? position : action == 'unpin' ? null : previous);
      if (action == 'move') moving = i;
    });
    if (moving != null && scroll.hasClients) scroll.jumpTo(0);
  }

  void save() {
    try {
      Navigator.pop<ElectricalDesignDraft>(context, data.apply());
    } on FormatException catch (e) {
      setState(() => message = e.message);
    }
  }

  Widget lineRow(int i) {
    final item = data.getItem(i);
    final p = data.places[i];
    final label = [
      if (p != null) 'Ряд ${p.row+1} · место ${p.slot+1}',
      if (item != null && item.model.isNotEmpty && !data.stale(i)) item.model,
      '${data.width(i)} мод.',
      data.phase(i),
      if (data.pinned(i)) 'Закреплено',
    ].join('   ');
    return ListTile(key: ValueKey('din-line-$i'), contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(radius: 18, backgroundColor: _tone(i).withValues(alpha: .13),
        child: FittedBox(child: Text('C${i+1}', style: TextStyle(color: _tone(i), fontSize: 13)))),
      title: Text(data.title(i)), subtitle: Text(data.issues[i] ?? label, style:
        data.issues[i] == null ? null : TextStyle(color: Theme.of(context).colorScheme.error)),
      trailing: const Icon(Icons.chevron_right), onTap: () => edit(i));
  }

  @override
  Widget build(BuildContext context) {
    final cab = data.cabinet;
    return Scaffold(
      appBar: AppBar(title: const Text('DIN-рейки', style: TextStyle(fontSize: 18)),
        actions: [
          if (moving == null) TextButton.icon(key: const ValueKey('din-size'),
            onPressed: sizeSheet, icon: const Icon(Icons.tune, size: 19),
            label: Text('${cab.rows == 0 ? "Авто" : cab.rows} × ${cab.columns}')),
        ]),
      body: SafeArea(child: Column(children: [
        Expanded(child: ListView(controller: scroll, padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
          children: [
            if (data.lines.isEmpty) const ListTile(title: Text('Нет групп для размещения'),
              subtitle: Text('Добавь точки на план и проверь нагрузки.'))
            else ...[
              Text('Занято ${data.used}   ·   Резерв ${cab.reserved}   ·   Свободно ${data.free}',
                style: const TextStyle(fontWeight: FontWeight.w600, color: ZamerColors.accent)),
              const SizedBox(height: 6),
              Text(moving == null ? 'Нажми аппарат, чтобы задать ширину или закрепить его на рейке.'
                  : 'C${moving!+1} · выбери первое место. Незакреплённые группы сдвинутся.',
                style: ZamerTypography.caption),
              ElectricalDinRails(layout: data, open: edit, moving: moving, place: (r, c) => update(() {
                data.move(moving!, r, c);
                moving = null;
              })),
              if (moving == null) ...[
                const SizedBox(height: 16),
                if (data.floor.electricalDesignDraft == null)
                  const Text('Использованы предложения из «Нагрузок». При сохранении они появятся в щите.'),
                if (data.missing > 0) Text('Без типа нагрузки · ${data.missing}. Эти точки пропущены.'),
                if (data.inactive.isNotEmpty) Text('Сохранённых настроек для отсутствующих групп · ${data.inactive.length}'),
                if (data.result.hasErrors) const Text('Есть замечания во вкладке «Проверки».', style: ZamerTypography.caption),
                const SizedBox(height: 10),
                Text('Группы · ${data.lines.length}', style: ZamerTypography.h3),
                for (final i in data.issues.keys) lineRow(i),
                for (var i = 0; i < data.lines.length; i++) if (!data.issues.containsKey(i)) lineRow(i),
              ],
            ],
          ])),
        Padding(padding: const EdgeInsets.fromLTRB(14,6,14,10), child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (message != null) Text(message!, style: TextStyle(color: Theme.of(context).colorScheme.error))
            else if (data.issues.isNotEmpty) Text('Проверь размещение · ${data.issues.length}',
                style: TextStyle(color: Theme.of(context).colorScheme.error))
            else if(data.headIssues.isNotEmpty) Text(data.headIssues.first)
            else if(!data.enoughSpare) Text('Нужен резерв ${data.cabinet.reservePercent}%. Добавь рейку.')
            else const Text('Эскиз · ширину аппаратов без модели проверь по паспорту.',
              style: ZamerTypography.caption),
            const SizedBox(height: 5),
            if (moving != null)
              OutlinedButton(onPressed: () => update(() => moving = null), child: const Text('Отмена перемещения'))
            else
              FilledButton(key: const ValueKey('din-save'), onPressed: data.complete ? save : null,
                child: const Text('Сохранить компоновку')),
          ])),
      ])),
    );
  }
}
