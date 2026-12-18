import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/main_electrical_lab.dart';
import 'package:zamer_app/widgets/electrical_plan_painter.dart';
import 'package:zamer_app/models/models.dart';

import 'package:zamer_app/services/electrical_light_control_service.dart';
import 'electrical_light_preview_p22_test.dart' show twoKeys;
import 'electrical_light_impulse_p22_test.dart' as impulse;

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

  ElectricalLightGroup fresh(String id, String point, {int key = 1}) =>
      ElectricalLightGroup(id: id, name: 'Свет', pointId: point, mechanismId: 'm1',
          channel: key, lightIds: const []);

  test('P24.1 keep remaining lights, add to existing key, reject invalid moves', () {
    final initial = twoKeys();
    final a = initial.lightGroups.first;
    final b = initial.lightGroups.last;
    final f = ElectricalLightControlService.put(initial, a.withLights(['l1', 'l3']));
    final before = f.toJson();
    final moved = ElectricalLightControlService.assignLamp(f, 'l1', b);
    expect(moved.lightGroups.first.lightIds, ['l3']);
    expect(moved.lightGroups.last.lightIds, ['l2', 'l1']);
    expect(moved.electricalNetwork, isNull);
    expect(FloorPlan.fromJson(moved.toJson()).toJson(), moved.toJson());
    expect(ElectricalLightControlService.assignLamp(moved, 'l3', null).lightGroups.single.id, b.id);
    expect(() => ElectricalLightControlService.assignLamp(f, 'l1', fresh('x','s1',key:9)),
        throwsFormatException);
    expect(() => ElectricalLightControlService.assignLamp(f, 'r2', b), throwsFormatException);
    expect(f.toJson(), before);
  });

  test('P24.1 adding a lamp preserves the relay and extra buttons', () {
    final f = impulse.buttonFloor();
    final current = ElectricalLightControlService.put(f, impulse.group(f));
    final g = current.lightGroups.single;
    final next = ElectricalLightControlService.assignLamp(current, 'l2', g);
    expect(next.lightGroups.single.toJson(), g.withLights(['l1','l2']).toJson());
    expect(ElectricalLightControlService.validGroups(next), hasLength(1));
  });

  testWidgets('P24.1 select lamp on plan, attach, undo and redo as a single edit', (t) async {
    final f = electricalLabFixture();
    var saves = 0;
    await start(t, f, () async { saves++; });
    await tapPoint(t, f, 'l1');
    await press(t, 'lamp-select-switch');
    expect(paint(t).lightModePointIds, contains('s1'));
    expect(paint(t).lightModePointIds, isNot(contains('l2')));
    await tapPoint(t, f, 's1');
    expect(paint(t).previewFocus.single.pointId, 's1');
    expect(f.lightGroups, isEmpty);
    await press(t, 'lamp-save');
    expect(f.lightGroups.single.lightIds, ['l1']);
    expect(saves, 1);
    expect(paint(t).selectedPointId, 'l1');
    await t.tap(find.byTooltip('Назад'));
    await t.pumpAndSettle();
    expect(f.lightGroups, isEmpty);
    await t.tap(find.byTooltip('Вперёд'));
    await t.pumpAndSettle();
    expect(f.lightGroups.single.pointId, 's1');
    expect(saves, 3);
    expect(t.takeException(), isNull);
  });

  testWidgets('P24.1 lamp test isolates the right key, move between keys, cancel and unlink', (t) async {
    final f = twoKeys();
    final original = f.toJson();
    var saves = 0;
    await start(t, f, () async { saves++; });
    await tapPoint(t, f, 'l2');
    await press(t, 'lamp-test');
    expect(paint(t).previewFocus.single.id, 'g2');
    expect(paint(t).previewLightIds, {'l2'});
    await press(t, 'light-preview-close');
    await press(t, 'lamp-select-switch');
    await tapPoint(t, f, 's1');
    await press(t, 'lamp-key-s1-m1-1');
    expect(paint(t).previewFocus.single.id, 'g1');
    await press(t, 'lamp-cancel');
    expect(f.toJson(), original);
    expect(saves, 0);
    await press(t, 'lamp-select-switch');
    await tapPoint(t, f, 's1');
    await press(t, 'lamp-key-s1-m1-1');
    await press(t, 'lamp-save');
    expect(f.lightGroups.single.lightIds, ['l1','l2']);
    await press(t, 'lamp-select-switch');
    await press(t, 'lamp-unlink');
    expect(f.lightGroups.single.lightIds, ['l1','l2']);
    await press(t, 'lamp-save');
    expect(f.lightGroups.single.lightIds, ['l1']);
    expect(f.electricalPoints.any((p) => p.id == 'l2'), isTrue);
    expect(saves, 2);
    expect(t.takeException(), isNull);
  });

  testWidgets('P24.1 unlinked lamp in preview leads to setup, failed save rolls back', (t) async {
    final f = electricalLabFixture();
    final before = f.toJson();
    var tries = 0;
    await start(t, f, () async {
      if (++tries == 1) throw StateError('storage unavailable');
    });
    await press(t, 'electrical-light-preview');
    await tapPoint(t, f, 'l1');
    await press(t, 'light-preview-connect');
    await tapPoint(t, f, 's1');
    await press(t, 'lamp-save');
    expect(f.toJson(), before);
    expect(find.textContaining('Не удалось сохранить'), findsOneWidget);
    await press(t, 'lamp-save');
    expect(f.lightGroups.single.lightIds, ['l1']);
    expect(tries, 2);
    expect(t.takeException(), isNull);
  });
}
