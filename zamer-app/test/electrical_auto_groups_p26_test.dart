import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/main_electrical_lab.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/models/electrical_design_draft.dart';
import 'package:zamer_app/services/electrical_auto_groups.dart';
import 'package:zamer_app/services/electrical_design_engine.dart';

void main() {
  test('P26 draft is independent and only counts power modules once', () {
    final f = electricalLabFixture();
    final before = f.toJson();
    final d = ElectricalAutoGroups(f);
    expect(d.totals.count, 10);
    expect(d.totals.power, '—');
    expect(d.totals.missing.length, 10);
    d.setEstimates(true);
    expect(d.totals.estimates, 10);
    expect(d.totals.installed, 4450);
    expect(d.totals.demand, 3250);
    expect(d.result.installedWatts, d.totals.installed);
    expect(d.result.demandWatts, d.totals.demand);
    expect(d.design.consumers['r3']!.installedWatts, 300);
    expect(d.design.consumers['r1']!.installedWatts, 3000);
    expect(d.result.lines.singleWhere((l) => l.pointIds.contains('r2')).pointIds, ['r2']);
    expect(d.result.lines.singleWhere((l) => l.pointIds.contains('r4')).pointIds, contains('r5'));
    expect(d.design.consumers['l1']!.roomId, isNull);
    expect(d.result.consumers['l1']!.roomId, isNotNull);
    expect(d.result.approvedForInstallation, isFalse);
    expect(f.toJson(), before);
    d.edit(const ElectricalConsumerDraft(pointId:'l1', kind: ElectricalConsumerKind.lighting,
        installedWatts:17, demandFactor:1));
    d.setEstimates(false);
    expect(d.totals.missing.length, 9);
    expect(d.totals.installed, 17);
    expect(d.totals.power, '17 Вт*');
    expect(d.result.installedWatts, isNull);
    d.setEstimates(true);
    expect(d.totals.estimates, 9);
    expect(d.totals.installed, 4417);
    expect(f.toJson(), before);
  });

  test('P26 locks, explicit data and unknown appliances survive roundtrip', () {
    final f = electricalLabFixture();
    f.electricalPoints.firstWhere((p) => p.id == 'l2').powerW = 77;
    f.electricalPoints.addAll([
      ElectricalPoint(id:'signal', type:ElectricalPointType.frame, xMm:1000, yMm:1300,
          modules:[ElectricalModuleType.tv, ElectricalModuleType.data]),
      ElectricalPoint(id:'a', type:ElectricalPointType.appliance, xMm:1200, yMm:900),
    ]);
    const locked = ElectricalConsumerDraft(pointId:'r4', lockedLineId:'Моя линия',
        kind:ElectricalConsumerKind.sockets, installedWatts:610, demandFactor:.5);
    f.electricalDesignDraft = ElectricalDesignDraft(consumers:{'r4':locked},
      lineOverrides:{'Моя линия':const ElectricalLineManualDraft(lineId:'Моя линия',
        phase:ElectricalPhase.l1, lockedFields:{'phase'},pointIdsSnapshot:['r4'])});
    final d = ElectricalAutoGroups(f)..setEstimates(true);
    expect(d.totals.missing, {'a','l2'});
    expect(d.result.consumers['l2']!.installedWatts, 77);
    expect(d.result.consumers.containsKey('signal'), isFalse);
    expect(d.result.lines.singleWhere((l) => l.id == 'Моя линия').pointIds, ['r4']);
    expect(d.design.consumers['r4']!.toJson(), locked.toJson());
    expect(d.design.lineOverrides['Моя линия']!.locked('phase'), isTrue);
    f.electricalDesignDraft = d.design;
    final next = FloorPlan.fromJson(f.toJson());
    expect(next.electricalDesignDraft!.consumers['l1']!.estimated, isTrue);
    expect(next.electricalDesignDraft!.consumers['r4']!.estimated, isFalse);
    final again = ElectricalAutoGroups(next)..setEstimates(true);
    expect(again.design.toJson(), d.design.toJson());
    expect(again.totals.installed, d.totals.installed);
  });

  test('P26 auto numbering never absorbs a manual group of the same name', () {
    final f = electricalLabFixture();
    final draft = ElectricalDesignDraft(consumers:{
      for (final id in ['r4','r5'])
        id:ElectricalConsumerDraft(pointId:id,roomId:'room',kind:ElectricalConsumerKind.sockets,
          lockedLineId:id=='r5'?'auto:sockets:room:1':null),
    });
    final result = ElectricalDesignEngine.calculate(f,draft);
    expect(result.lines.singleWhere((l) => l.id == 'auto:sockets:room:1').pointIds,['r5']);
    expect(result.lines.singleWhere((l) => l.id == 'auto:sockets:room:2').pointIds,['r4']);
  });

  Future<void> tap(WidgetTester t, String key) async {
    final target = find.byKey(ValueKey(key));
    if (target.hitTestable().evaluate().isEmpty) {
      await t.ensureVisible(target);
      await t.pumpAndSettle();
    }
    await t.tap(target);
    await t.pumpAndSettle();
  }

  testWidgets('P26 phone cancel, apply, actual board data and undo', (t) async {
    t.view.physicalSize = const Size(360,780);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final f = electricalLabFixture();
    var saves = 0;
    await t.pumpWidget(ElectricalLabApp(floor:f,onChanged:() async {saves++;}));
    await t.pumpAndSettle();
    await tap(t,'electrical-load-inventory');
    await tap(t,'electrical-auto-groups');
    await tap(t,'auto-incomplete');
    final list = find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first;
    final lamp = find.byKey(const ValueKey('auto-load-l1'));
    await t.scrollUntilVisible(lamp, 140, scrollable: list);
    await t.pumpAndSettle();
    expect(lamp, findsOneWidget);
    await t.scrollUntilVisible(find.byKey(const ValueKey('auto-estimates')), -160, scrollable: list);
    await t.pumpAndSettle();
    await tap(t,'auto-estimates');
    await t.scrollUntilVisible(find.text('4,45 кВт'), -150, scrollable: list);
    await t.pumpAndSettle();
    expect(find.text('4,45 кВт'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    expect(saves,0);
    expect(f.electricalDesignDraft,isNull);
    await tap(t,'electrical-auto-groups');
    await tap(t,'auto-estimates');
    await tap(t,'auto-apply');
    expect(saves,1);
    expect(f.electricalDesignDraft!.consumers.length,10);
    await tap(t,'electrical-view-board');
    expect(find.byKey(const ValueKey('electrical-board-workspace')), findsOneWidget);
    expect(find.text('Не удалось рассчитать нагрузки / щит'), findsNothing);
    await tap(t,'electrical-lab-back-plan');
    await t.tap(find.byTooltip('Назад'));
    await t.pumpAndSettle();
    expect(f.electricalDesignDraft,isNull);
    expect(saves,2);
    expect(t.takeException(),isNull);
  });
}
