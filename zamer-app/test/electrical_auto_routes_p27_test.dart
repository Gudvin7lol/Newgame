import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/main_electrical_lab.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/models/electrical_network.dart';
import 'package:zamer_app/models/electrical_route_3d.dart';
import 'package:zamer_app/services/electrical_auto_groups.dart';
import 'package:zamer_app/services/electrical_auto_routes.dart';
import 'package:zamer_app/services/electrical_cable_journal_service.dart';
import 'package:zamer_app/services/electrical_route_service.dart';

void main() {
  test('P27 physical distances include both verticals, reserve and explicit method', () {
    final f = electricalLabFixture();
    final before = f.toJson();
    final d = ElectricalAutoRoutes(f);
    expect(d.selected.length, 10);
    expect(d.targets.containsKey('s1'), isFalse);
    d.selected..clear()..add('r2');
    // (8300,3500,1500) to (3500,500,300)
    expect(d.vertical, 3600);
    expect(d.length, 11400);
    expect(d.withReserve, isNull);
    expect(d.routes['r2']!.path.methods, contains(ElectricalInstallationMethod.aboveCeiling));
    d.ceiling = false;
    d.floorLevel = -50;
    d.reserveMm = 250;
    d.rebuild();
    expect(d.vertical, 1900);
    expect(d.length, 9700);
    expect(d.withReserve, 9950);
    final net = d.apply();
    expect(f.toJson(), before);
    expect(net.cables.single.cores, isEmpty);
    expect(net.routes3d.single.methods, contains(ElectricalInstallationMethod.inFloor));
    f.electricalNetwork = net;
    final journal = ElectricalCableJournalService.create(FloorPlan.fromJson(f.toJson()));
    expect(journal.totals.knownWithReserveMm, 9950);
    expect(journal.totals.complete, isTrue);
    expect(d.apply, throwsFormatException);
  });

  test('P27 partial additions preserve existing cables and do not duplicate groups', () {
    final f = electricalLabFixture();
    f.electricalDesignDraft = (ElectricalAutoGroups(f)..setEstimates(true)).design;
    final d = ElectricalAutoRoutes(f);
    d.selected..clear()..add('r4');
    f.electricalNetwork = d.apply();
    final old = f.electricalNetwork!.cables.single.toJson();
    final next = ElectricalAutoRoutes(f);
    expect(next.skipped, 1);
    expect(next.routes.containsKey('r4'), isFalse);
    f.electricalNetwork = next.apply();
    final n = f.electricalNetwork!;
    expect(n.cables.first.toJson(), old);
    expect(n.cables.length, 10);
    expect(n.routes3d.length, 10);
    expect(n.circuits.map((e) => e.id).toSet().length, n.circuits.length);
    expect(n.cables.singleWhere((c) => c.toPointId == 'r5').circuitId, n.cables.first.circuitId);
    expect(ElectricalAutoRoutes(f).ready, isFalse);
    expect(ElectricalCableJournalService.create(f).totals.unknownReserveCount, 10);
  });

  test('P27 manual detour survives layer change and reset restores the batch geometry', () {
    final f = electricalLabFixture();
    final d = ElectricalAutoRoutes(f);
    final r = d.routes['r2']!;
    final custom = ElectricalRouteService.planeCandidate(f, r.cable,
      planeZMm: d.z, planeMethod: d.method, routeId: r.path.id, xFirst: false,
      waypoints: [const ElectricalRouteVertex(xMm: 8800, yMm: 1000, zMm: 2700)]);
    d.edit('r2', custom, 0);
    d.ceiling = false;
    d.reserveMm = 500;
    d.rebuild();
    expect(d.routes['r2']!.path.toJson(), custom.toJson());
    expect(d.routes['r2']!.measurement.reserveMm, 0);
    expect(d.routes['r2']!.measurement.geometricMm, 12400);
    d.reset('r2');
    expect(d.routes['r2']!.measurement.geometricMm, 9600);
    expect(d.routes['r2']!.measurement.reserveMm, 500);
  });

  test('P27 missing and ambiguous panels require a source, existing network stays intact', () {
    final f = electricalLabFixture();
    final panel = f.electricalPoints.firstWhere((p) => p.id == 'panel');
    f.electricalPoints.remove(panel);
    expect(ElectricalAutoRoutes(f).ready, isFalse);
    f.electricalPoints.addAll([panel, ElectricalPoint(id:'other',
      type:ElectricalPointType.panel,xMm:2000,yMm:0)]);
    f.electricalNetwork = ElectricalNetwork(cables:[
      ElectricalCableRecord(id:'c27-r1',circuitId:'manual',fromPointId:'other',toPointId:'r2')]);
    final d = ElectricalAutoRoutes(f);
    expect(d.ready, isFalse);
    d.changePanel('panel');
    expect(d.ready, isTrue);
    final n = d.apply();
    expect(n.cables.first.toJson(), f.electricalNetwork!.cables.first.toJson());
    expect(n.cables.map((c) => c.id).toSet().length, n.cables.length);
    expect(n.cables.where((c) => c.toPointId == 'r2').length,1);
    f.electricalPoints.last.heightMm++;
    expect(d.apply, throwsFormatException);
  });

  Future<void> start(WidgetTester t, FloorPlan f, Future<void> Function() save) async {
    t.view.physicalSize = const Size(360,780);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(ElectricalLabApp(floor:f,onChanged:save));
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, String key) async {
    final finder = find.byKey(ValueKey(key));
    await t.tap(finder);
    await t.pumpAndSettle();
  }

  testWidgets('P27 phone preview, cancel, add all to journal, undo', (t) async {
    final f = electricalLabFixture();
    var saves = 0;
    await start(t,f,() async {saves++;});
    await tap(t,'electrical-load-inventory');
    await tap(t,'electrical-auto-routes');
    expect(find.byKey(const ValueKey('auto-route-map')),findsOneWidget);
    await tap(t,'auto-route-floor');
    await t.pageBack();
    await t.pumpAndSettle();
    expect(f.electricalNetwork,isNull);
    expect(saves,0);
    await tap(t,'electrical-auto-routes');
    await tap(t,'auto-route-floor');
    await tap(t,'auto-route-options');
    await t.enterText(find.byKey(const ValueKey('auto-route-reserve')),'200');
    await t.pumpAndSettle();
    await tap(t,'auto-route-options-apply');
    await tap(t,'auto-route-save');
    expect(saves,1);
    final totals = ElectricalCableJournalService.create(f).totals;
    expect(totals.routedCount,10);
    expect(totals.knownWithReserveMm - totals.knownGeometricMm,2000);
    expect(find.byKey(const ValueKey('electrical-direct-route')),findsOneWidget);
    await t.tap(find.byTooltip('Назад'));
    await t.pumpAndSettle();
    expect(f.electricalNetwork,isNull);
    expect(saves,2);
    expect(t.takeException(),isNull);
  });

  testWidgets('P27 via plan, write failure keeps original network', (t) async {
    final f = electricalLabFixture();
    await start(t,f,() async {throw StateError('write');});
    await tap(t,'electrical-direct-route');
    await tap(t,'plan-auto-routes');
    await tap(t,'auto-route-save');
    expect(f.electricalNetwork,isNull);
    expect(find.textContaining('Не удалось сохранить трассы'),findsOneWidget);
    expect(t.takeException(),isNull);
  });
}
