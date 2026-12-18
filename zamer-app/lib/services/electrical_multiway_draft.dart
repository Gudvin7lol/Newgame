import '../models/models.dart';
import 'electrical_light_control_service.dart';

/// Local selection only. An endpoint can be replaced without losing the
/// selected intermediate switches or the lamps from the previous step.
class ElectricalMultiwayDraft {
  ElectricalMultiwayDraft(FloorPlan floor, this.initial) {
    for (final p in floor.electricalPoints) {
      if (p.id == initial.pointId) continue;
      for (final o in ElectricalLightControlService.options(p)) {
        if (o.kind != ElectricalLightControlKind.twoWay &&
            o.kind != ElectricalLightControlKind.intermediate) continue;
        options.putIfAbsent(p.id, () => []).add(o);
        if (floor.lightGroups.any((g) => g.id != initial.id && o.matches(g))) {
          _busy.add(o);
        }
      }
    }
    for (final ref in initial.additionalControllers) {
      final match = options[ref.pointId]?.where((o) => o.ref.same(ref)).firstOrNull;
      if (match != null && !selected(match)) toggle(match);
    }
  }

  final ElectricalLightGroup initial;
  final options = <String, List<ElectricalLightControlOption>>{};
  final _busy = <ElectricalLightControlOption>{};
  final _middle = <ElectricalLightControlOption>[];
  ElectricalLightControlOption? _end;

  bool busy(ElectricalLightControlOption o) => _busy.contains(o);
  bool selected(ElectricalLightControlOption o) => o == _end || _middle.contains(o);
  bool get hasPartner => options.values.expand((v) => v).any((o) =>
      o.kind == ElectricalLightControlKind.twoWay && !busy(o));

  void toggle(ElectricalLightControlOption o) {
    if (busy(o) || !(options[o.pointId]?.contains(o) ?? false)) return;
    final remove = selected(o);
    _middle.removeWhere((other) => other.pointId == o.pointId);
    if (_end?.pointId == o.pointId) _end = null;
    if (remove) return;
    if (o.kind == ElectricalLightControlKind.twoWay) {
      _end = o;
    } else {
      _middle.add(o);
    }
  }

  List<ElectricalLightControlRef> get _extra => [
    for (final o in _middle) o.ref,
    if (_end != null) _end!.ref,
  ];
  List<String> get path => [initial.pointId, for (final r in _extra) r.pointId];
  ElectricalLightGroup? get result => _end == null ? null : initial.withControllers(_extra);

  Map<String, String> get badges {
    final ids = path;
    return {
      for (final entry in options.entries)
        entry.key: entry.value.every(busy) ? '–' :
            entry.value.any((o) => !busy(o) && o.kind == ElectricalLightControlKind.twoWay)
                ? 'П' : 'К',
      for (var i = 0; i < ids.length; i++) ids[i]: '${i + 1}',
    };
  }
}
