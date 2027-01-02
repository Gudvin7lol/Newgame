import '../models/models.dart';
import 'electrical_cable_journal_service.dart';

/// Only known, uniquely identified physical cables are purchased.
/// Old drawings remain visible for reconciliation, never added twice.
class CableTakeoff {
  CableTakeoff._(this.journal, this.unmapped, this.meters, this.pending);
  final ElectricalCableJournal journal;
  final int unmapped, pending;
  final Map<String,double> meters;
  bool get hasNetwork => journal.rows.isNotEmpty;
  bool get review => pending > 0 || unmapped > 0;
  String get caption => [
    if (hasNetwork) 'Кабелей: ${journal.rows.length}',
    if (hasNetwork) 'Измерено: ${(journal.totals.knownGeometricMm/1000).toStringAsFixed(2)} м',
    if (meters.isNotEmpty) 'К закупке с запасом: ${meters.values.fold<double>(0,(a,b)=>a+b).toStringAsFixed(2)} м',
    if (pending > 0) 'Уточните марку, цепь, трассу или запас: $pending',
    if (unmapped > 0) 'Линии 2D вне закупки: $unmapped',
  ].join(' · ');

  factory CableTakeoff.of(FloorPlan floor) {
    final journal = ElectricalCableJournalService.create(floor);
    final linked = <String>{};
    final counts = <String,int>{};
    final circuits = <String,int>{};
    final meters = <String,double>{};
    for (final c in floor.electricalNetwork?.circuits ?? const []) {
      circuits[c.id] = (circuits[c.id] ?? 0) + 1;
    }
    for (final row in journal.rows) {
      final cable = row.cable;
      counts[cable.id] = (counts[cable.id] ?? 0) + 1;
      if (cable.routeRunId != null) linked.add(cable.routeRunId!);
    }
    var pending = 0;
    for (final row in journal.rows) {
      final c = row.cable;
      final spec = c.cableSpec?.trim() ?? '';
      final mm = row.withReserveMm;
      if (spec.isEmpty || c.id.isEmpty || counts[c.id] != 1 ||
          circuits[c.circuitId] != 1 || mm == null || !mm.isFinite || mm <= 0) {
        pending++;
        continue;
      }
      meters[spec] = (meters[spec] ?? 0) + mm / 1000;
    }
    return CableTakeoff._(journal,
      floor.electricalRuns.where((r) => !linked.contains(r.id)).length,
      Map.unmodifiable(meters), pending);
  }
}
