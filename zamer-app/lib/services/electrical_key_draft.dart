import '../models/models.dart';
import 'electrical_light_control_service.dart';

/// Temporary assignments for the channels of one ordinary physical mechanism.
class ElectricalKeyDraft {
  ElectricalKeyDraft._(this.groups, this.index)
      : slots = [for (final g in groups) g.lightIds.toSet()];

  final List<ElectricalLightGroup> groups;
  final List<Set<String>> slots;
  int index;
  final lit = <int>{};

  ElectricalLightGroup get current => groups[index];
  bool owns(String id) => groups.any((g) => g.id == id);
  Set<String> get otherLamps => {
    for (var i = 0; i < slots.length; i++) if (i != index) ...slots[i],
  };
  Map<String, int> get channels => {
    for (var i = 0; i < slots.length; i++)
      for (final lamp in slots[i]) lamp: groups[i].channel,
  };
  Set<String> get glowing => {for (final i in lit) ...slots[i]};
  bool get hasLamps => slots.any((s) => s.isNotEmpty);
  List<int> get detached => [
    for (var i = 0; i < groups.length; i++)
      if (groups[i].lightIds.isNotEmpty && slots[i].isEmpty) groups[i].channel,
  ];

  static ElectricalKeyDraft? open(FloorPlan floor, ElectricalLightGroup initial) {
    final point = floor.electricalPoints.where((p) => p.id == initial.pointId).firstOrNull;
    if (point == null) return null;
    final options = ElectricalLightControlService.options(point).where((o) =>
        o.mechanismId == initial.mechanismId &&
        o.kind == ElectricalLightControlKind.direct).toList();
    final index = options.indexWhere((o) => o.channel == initial.channel);
    if (index < 0 || options.length < 2 || options.length > 3) return null;
    final groups = <ElectricalLightGroup>[];
    for (final option in options) {
      final linked = floor.lightGroups.where(option.matches).toList();
      if (linked.length > 1) return null;
      final existing = linked.firstOrNull;
      if (existing != null && (existing.controllers.length != 1 ||
          floor.lightGroups.where((g) => g.id == existing.id).length != 1 ||
          ElectricalLightControlService.problem(floor, existing) != null)) return null;
      final id = option.channel == initial.channel ? initial.id :
          '${initial.id}-key-${option.channel}';
      if (existing == null && floor.lightGroups.any((g) => g.id == id)) return null;
      groups.add(existing ?? ElectricalLightGroup(
        id: id, name: option.name, pointId: option.pointId,
        mechanismId: option.mechanismId, channel: option.channel, lightIds: const [],
      ));
    }
    return ElectricalKeyDraft._(groups, index);
  }

  /// All channels are validated on a detached floor. A move can empty a channel.
  FloorPlan propose(FloorPlan floor) {
    final before = floor.lightGroups;
    var copy = FloorPlan.fromJson(floor.toJson());
    for (final g in groups) {
      final matching = before.where((old) => old.id == g.id).toList();
      if (matching.length > 1 || (matching.isNotEmpty &&
          (!matching.single.controllers.first.same(g.controllers.first) ||
          matching.single.controllers.length != 1))) {
        throw const FormatException('Проверь назначение клавиш.');
      }
    }
    copy.lightGroups.removeWhere((g) => owns(g.id));
    for (var i = 0; i < groups.length; i++) {
      if (slots[i].isEmpty) continue;
      copy = ElectricalLightControlService.put(copy, groups[i].withLights(slots[i]));
    }
    // Preserve the order of existing groups, appending only new keys.
    final updated = {for (final g in copy.lightGroups.where((g) => owns(g.id))) g.id: g};
    final originalIds = before.map((g) => g.id).toSet();
    final ordered = <ElectricalLightGroup>[
      for (final g in before)
        if (!owns(g.id)) ElectricalLightGroup.fromJson(g.toJson())
        else if (updated.containsKey(g.id)) updated[g.id]!,
      for (final g in updated.values) if (!originalIds.contains(g.id)) g,
    ];
    copy.lightGroups..clear()..addAll(ordered);
    return copy;
  }
}
