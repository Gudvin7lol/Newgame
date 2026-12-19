import '../models/models.dart';
import 'electrical_light_control_service.dart';

/// Snapshot of one floor. Even broken links reserve the referenced addresses.
class ElectricalLightReview {
  ElectricalLightReview._(this.lamps, this.freeKeys, this.groups, this.issues,
      this.hasSwitch, this.lampCount);

  final List<ElectricalPoint> lamps;
  final List<ElectricalLightControlOption> freeKeys;
  final List<ElectricalLightGroup> groups;
  final List<({ElectricalLightGroup group, String reason})> issues;
  final bool hasSwitch;
  final int lampCount;

  int get pending => lamps.length + freeKeys.length + issues.length;

  factory ElectricalLightReview.inspect(FloorPlan floor) {
    final usedLamps = <String>{};
    final usedKeys = <(String, String, int)>{};
    final counts = <String, int>{};
    for (final g in floor.lightGroups) {
      counts[g.id] = (counts[g.id] ?? 0) + 1;
      usedLamps.addAll(g.lightIds);
      for (final r in g.controllers) {
        usedKeys.add((r.pointId, r.mechanismId, r.channel));
      }
    }
    final groups = <ElectricalLightGroup>[];
    final issues = <({ElectricalLightGroup group, String reason})>[];
    for (final g in floor.lightGroups) {
      final reason = counts[g.id] != 1
          ? 'Повторяющийся идентификатор группы'
          : ElectricalLightControlService.problem(floor, g);
      if (reason == null) {
        groups.add(g);
      } else {
        issues.add((group: g, reason: reason));
      }
    }
    final lamps = <ElectricalPoint>[];
    final keys = <ElectricalLightControlOption>[];
    var hasSwitch = false;
    var lampCount = 0;
    for (final p in floor.electricalPoints) {
      if (ElectricalLightControlService.isLight(p)) {
        lampCount++;
        if (!usedLamps.contains(p.id)) lamps.add(p);
        continue;
      }
      if(floor.electricalDesignDraft?.masters.containsKey(p.id)==true)continue;
      for (final o in ElectricalLightControlService.options(p)) {
        hasSwitch = true;
        if (!usedKeys.contains((o.pointId, o.mechanismId, o.channel))) keys.add(o);
      }
    }
    return ElectricalLightReview._(lamps, keys, groups, issues, hasSwitch, lampCount);
  }
}
