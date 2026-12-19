import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/main_electrical_lab.dart';
import 'package:zamer_app/widgets/electrical_plan_painter.dart';
import 'package:zamer_app/models/models.dart';

import 'package:zamer_app/services/electrical_light_control_service.dart';
import 'package:zamer_app/services/electrical_multiway_draft.dart';

void main() {
  final plan = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is ElectricalPlanPainter);
  ElectricalPlanPainter paint(WidgetTester t) =>
      t.widget<CustomPaint>(plan).painter! as ElectricalPlanPainter;

  Future<void> start(WidgetTester t, FloorPlan f, Future<void> Function() save) async {
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(ElectricalLabApp(floor: f, onChanged: save));
    await t.pumpAndSettle();
  }

  Future<void> tapPoint(WidgetTester t, FloorPlan f, String id) async {
    final p = f.electricalPoints.firstWhere((p) => p.id == id);
    await t.tapAt(t.getTopLeft(plan) + paint(t).marker(p));
    await t.pumpAndSettle();
  }

  Future<void> press(WidgetTester t, String key) async {
    await t.tap(find.byKey(ValueKey(key)));
    await t.pumpAndSettle();
  }

  ElectricalPoint point(FloorPlan f, String id) => f.electricalPoints.firstWhere((p) => p.id == id);
  FloorPlan setup() {
    final f = electricalLabFixture();
    point(f, 's1').deviceCatalogId = 'switch.twoWay';
    point(f, 's2').deviceCatalogId = 'switch.twoWay';
    point(f, 's3').deviceCatalogId = 'switch.intermediate';
    return f;
  }

  final map = find.byKey(const ValueKey('multiway-plan'));
  ElectricalPlanPainter overlay(WidgetTester t) =>
      t.widget<CustomPaint>(map).foregroundPainter! as ElectricalPlanPainter;

  Future<void> choose(WidgetTester t, FloorPlan f, String id) async {
    await t.tapAt(t.getTopLeft(map) + overlay(t).marker(point(f, id)));
    await t.pumpAndSettle();
  }

  testWidgets('P25 map, edit, independent checks at three places, undo', (t) async {
    final f = setup();
    var saves = 0;
    await start(t, f, () async { saves++; });
    await tapPoint(t, f, 's1');
    await press(t, 'light-connect-selected');
    expect(overlay(t).controllerBadges, {'s1':'1', 's2':'П', 's3':'К'});
    expect(t.widget<FilledButton>(find.byKey(const ValueKey('light-extra-confirm'))).onPressed, isNull);
    await choose(t, f, 's2');
    await press(t, 'light-extra-confirm');
    await tapPoint(t, f, 'l1');
    await press(t, 'light-change-places');
    await choose(t, f, 's3');
    expect(overlay(t).controllerPath, ['s1','s3','s2']);
    await press(t, 'light-extra-confirm');
    await press(t, 'light-pick-test');
    expect(paint(t).previewLightIds, {'l1'});
    for (final id in ['s1','s3','s2']) {
      await tapPoint(t, f, id);
      expect(paint(t).previewLightIds, id == 's3' ? {'l1'} : <String>{});
    }
    await tapPoint(t, f, 's1');
    expect(paint(t).checkedControllers, {'s1','s2','s3'});
    expect(find.textContaining('Проверено 3 из 3'), findsOneWidget);
    expect(saves, 0);
    expect(f.lightGroups, isEmpty);
    await press(t, 'light-group-save');
    expect(saves, 1);
    expect(FloorPlan.fromJson(f.toJson()).lightGroups.single.controllers.map((r) => r.pointId),
        ['s1','s3','s2']);
    await t.tap(find.byTooltip('Назад'));
    await t.pumpAndSettle();
    expect(f.lightGroups, isEmpty);
    expect(t.takeException(), isNull);
  });

  testWidgets('P25 quick type, missing pair and back leave no connection', (t) async {
    final f = electricalLabFixture();
    var saves = 0;
    await start(t, f, () async { saves++; });
    await tapPoint(t, f, 's1');
    await press(t, 'light-switch-type');
    await press(t, 'light-type-switch.twoWay');
    expect(ElectricalLightControlService.options(point(f, 's1')).single.kind, ElectricalLightControlKind.twoWay);
    await press(t, 'light-connect-selected');
    expect(find.textContaining('Нет свободной пары'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    expect(f.lightGroups, isEmpty);
    expect(saves, 1);
    expect(t.takeException(), isNull);
  });

  test('P25 exclude another key at start, respect busy channels and preserve lamps', () {
    final f = setup();
    for (final id in ['s1','s2']) {
      point(f,id).modules[0] = ElectricalModuleType.switch2;
      point(f,id).deviceCatalogId = 'switch.twoWayDouble';
    }
    final g = ElectricalLightGroup(id:'g', name:'Зал', pointId:'s1',
        mechanismId:'m1', channel:1, lightIds:['l1']);
    final same = g.withControllers([const ElectricalLightControlRef('s1','m1',2)]);
    expect(ElectricalLightControlService.problem(f, same), contains('разные точки'));
    f.lightGroups.add(ElectricalLightGroup(id:'other', name:'Кухня', pointId:'s1',
        mechanismId:'m1', channel:2, lightIds:['l2'],
        additionalControllers:[const ElectricalLightControlRef('s2','m1',1)]));
    final d = ElectricalMultiwayDraft(f,g);
    expect(d.options.containsKey('s1'), isFalse);
    final pair = d.options['s2']!;
    d.toggle(pair.first);
    expect(d.result, isNull);
    d.toggle(pair.last);
    expect(d.result!.controllers.last.channel, 2);
    expect(d.result!.lightIds, ['l1']);
    expect(ElectricalLightControlService.problem(f,d.result!), isNull);
    d.toggle(pair.last);
    expect(d.result, isNull);
  });
}
