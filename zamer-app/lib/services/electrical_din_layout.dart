import 'dart:convert';

import '../models/electrical_design_draft.dart';
import '../models/electrical_din_draft.dart';
import '../models/models.dart';
import 'electrical_auto_groups.dart';
import 'electrical_design_engine.dart';

typedef DinPlace = ({int row, int slot});

/// All mutations are private to the editor until the screen commits the draft.
class ElectricalDinLayout {
  ElectricalDinLayout(this.floor)
      : before = jsonEncode(floor.toJson()),
        names = ElectricalGroupNames(floor),
        design = ElectricalDesignDraft.fromJson(
            (floor.electricalDesignDraft ?? ElectricalDesignDraft()).toJson()) {
    result = ElectricalDesignEngine.calculate(floor, design);
    design.din ??= ElectricalDinDraft();
    pack();
  }

  final FloorPlan floor;
  final String before;
  final ElectricalGroupNames names;
  final ElectricalDesignDraft design;
  late final ElectricalDesignResult result;
  ElectricalDinDraft get cabinet => design.din!;
  List<ElectricalLineProposal> get lines => result.lines;
  final places = <int, DinPlace>{};
  final issues = <int, String>{};
  final slots = <List<int?>>[];
  final inactive = <String>{};
  static const reserve = -1;

  int get rows => slots.length;
  int get capacity => rows * cabinet.columns;
  int get free => slots.expand((r) => r).where((v) => v == null).length;
  int get used => capacity - free - cabinet.reserved;
  int get missing => result.issues.where((i) => i.code == 'MISSING_CONSUMER_CLASS').length;
  bool get complete => lines.isNotEmpty && issues.isEmpty &&
      places.length == lines.length && !result.issues.any((i) => i.code == 'ERR_DUPLICATE_POINT');

  String title(int i) => names.line(lines[i], result);
  String phase(int i) => switch (lines[i].phase) {
    ElectricalPhase.threePhase => '3Ф',
    ElectricalPhase.unassigned => '—',
    final p => p.name.toUpperCase(),
  };
  DinAllocation? getItem(int i) => cabinet.items[lines[i].id];
  bool stale(int i) => getItem(i)?.matches(lines[i].pointIds) == false;
  int width(int i) => stale(i) ? 1 : getItem(i)?.width ?? 1;
  bool fixed(int i) => design.lineOverrides[lines[i].id]?.locked('position') == true;
  bool pinned(int i) => fixed(i) || getItem(i)?.pinned == true;

  void resize({required int rows, required int columns, required int reserved}) {
    final next = ElectricalDinDraft(rows: rows, columns: columns,
        reserved: reserved, items: cabinet.items);
    next.validate();
    design.din = next;
    pack();
  }

  void change(int i, {required int width, required String model, DinPlace? pin}) {
    if (stale(i)) throw const FormatException('Состав группы изменился. Сбрось старую привязку.');
    if (fixed(i) && pin != null) {
      throw const FormatException('Место задано в параметрах линии.');
    }
    final value = DinAllocation(points: lines[i].pointIds, width: width,
        model: model.trim(), row: pin?.row, slot: pin?.slot);
    value.validate();
    cabinet.items[lines[i].id] = value;
    pack();
  }

  void move(int i, int row, int slot) {
    final old = getItem(i);
    if (row < 0 || slot < 0 || row >= rows || slot + width(i) > cabinet.columns) {
      throw const FormatException('Аппарат выходит за край рейки.');
    }
    for (final other in slots[row].getRange(slot, slot + width(i))) {
      if (other != null && other != i && (other == reserve || pinned(other))) {
        throw const FormatException('Место уже закреплено или зарезервировано.');
      }
    }
    change(i, width: width(i), model: old?.model ?? '', pin: (row: row, slot: slot));
    if (issues.containsKey(i)) {
      final message = issues[i]!;
      if (old == null) {
        cabinet.items.remove(lines[i].id);
      } else {
        cabinet.items[lines[i].id] = old;
      }
      pack();
      throw FormatException(message);
    }
  }

  void reset(int i) {
    cabinet.items.remove(lines[i].id);
    pack();
  }

  void pack() {
    cabinet.validate();
    issues.clear();
    places.clear();
    slots.clear();
    inactive..clear()..addAll(cabinet.items.keys)..removeAll(lines.map((e) => e.id));
    final cols = cabinet.columns;
    final limit = cabinet.rows == 0 ? ElectricalDinDraft.maxRows : cabinet.rows;
    for (var r = 0; r < limit; r++) {
      slots.add(List<int?>.filled(cols, null));
    }
    slots.first.fillRange(0, cabinet.reserved, reserve);

    void occupy(int i, int row, int start) {
      slots[row].fillRange(start, start + width(i), i);
      places[i] = (row: row, slot: start);
    }

    final flexible = <int>[];
    final order = List.generate(lines.length, (i) => i)
      ..sort((a,b) => fixed(a) == fixed(b) ? a.compareTo(b) : fixed(a) ? -1 : 1);
    for (final i in order) {
      final item = getItem(i);
      if (stale(i)) {
        issues[i] = 'Состав группы изменился. Сбрось старую привязку.';
        continue;
      }
      if (!pinned(i)) {
        flexible.add(i);
        continue;
      }
      final manual = design.lineOverrides[lines[i].id];
      final snapshot = manual?.pointIdsSnapshot;
      if (fixed(i) && snapshot != null && (snapshot.length != lines[i].pointIds.length ||
          !snapshot.toSet().containsAll(lines[i].pointIds))) {
        issues[i] = 'Изменился состав закреплённой линии.';
        continue;
      }
      final row = fixed(i) ? manual?.moduleRow : item?.row;
      final col = fixed(i) ? manual?.moduleIndex : item?.slot;
      if (row == null || col == null || row >= limit || col + width(i) > cols) {
        issues[i] = 'Аппарат выходит за край рейки. Измени место или размер щита.';
      } else if (slots[row].getRange(col, col + width(i)).any((v) => v != null)) {
        issues[i] = 'Место занято резервом или закреплённым аппаратом.';
      } else {
        occupy(i, row, col);
      }
    }

    // Larger devices first, preserving the original circuit numbers.
    flexible.sort((a,b) {
      final byWidth = width(b).compareTo(width(a));
      return byWidth != 0 ? byWidth : a.compareTo(b);
    });
    for (final i in flexible) {
      final size = width(i);
      for (var row = 0; row < limit && !places.containsKey(i); row++) {
        var count = 0;
        for (var col = 0; col < cols; col++) {
          count = slots[row][col] == null ? count + 1 : 0;
          if (count == size) {
            occupy(i, row, col - size + 1);
            break;
          }
        }
      }
      if (!places.containsKey(i)) issues[i] = 'Нет места подряд · $size мод. Добавь рейку.';
    }
    if (cabinet.rows == 0) {
      while (slots.length > 1 && slots.last.every((v) => v == null)) {
        slots.removeLast();
      }
    }
  }

  ElectricalDesignDraft apply() {
    if (jsonEncode(floor.toJson()) != before) {
      throw const FormatException('План изменился. Открой компоновку заново.');
    }
    pack();
    if (!complete) throw const FormatException('Проверь размещение всех групп.');
    return ElectricalDesignDraft.fromJson(design.toJson());
  }
}
