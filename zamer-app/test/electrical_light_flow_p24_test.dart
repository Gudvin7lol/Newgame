import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/main_electrical_lab.dart';
import 'package:zamer_app/widgets/electrical_plan_painter.dart';
import 'package:zamer_app/models/models.dart';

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

  testWidgets('P24 switch card connects multiple lights, previews and resets without saving again', (t) async {
    final f = electricalLabFixture();
    var saves = 0;
    await start(t, f, () async { saves++; });
    await tapPoint(t, f, 's1');
    await press(t, 'light-connect-selected');
    expect(paint(t).lightModePointIds, isNot(contains('r1')));
    await tapPoint(t, f, 'l1');
    await tapPoint(t, f, 'l2');
    await tapPoint(t, f, 'l2');
    expect(paint(t).logicalLightGroup!.lightIds, ['l1']);
    await tapPoint(t, f, 'l2');
    expect(f.lightGroups, isEmpty);
    await press(t, 'light-group-save');
    expect(f.lightGroups.single.lightIds, ['l1','l2']);
    final saved = f.toJson();
    await press(t, 'light-test-selected');
    expect(paint(t).previewLightIds, {'l1','l2'});
    await tapPoint(t, f, 's1');
    expect(paint(t).previewLightIds, isEmpty);
    await tapPoint(t, f, 'l2');
    expect(paint(t).previewFocus.single.pointId, 's1');
    expect(paint(t).previewLightIds, isEmpty);
    await press(t, 'light-preview-close');
    expect(paint(t).selectedPointId, 's1');
    expect(f.toJson(), saved);
    expect(saves, 1);
    expect(t.takeException(), isNull);
  });

  testWidgets('P24 empty preview provides setup and guards a lamp already linked elsewhere', (t) async {
    final f = electricalLabFixture();
    var saves = 0;
    await start(t, f, () async { saves++; });
    await press(t, 'electrical-light-preview');
    await tapPoint(t, f, 's1');
    await press(t, 'light-preview-connect');
    await tapPoint(t, f, 'l1');
    await press(t, 'light-group-save');
    expect(paint(t).lightPreview, isTrue);
    expect(paint(t).previewLightIds, {'l1'});
    await tapPoint(t, f, 's2');
    await press(t, 'light-preview-connect');
    await tapPoint(t, f, 'l1');
    expect(paint(t).busyLightIds, {'l1'});
    expect(paint(t).logicalLightGroup!.lightIds, isEmpty);
    expect(find.textContaining('Уже подключено'), findsOneWidget);
    await t.tap(find.text('Отмена'));
    await t.pumpAndSettle();
    expect(f.lightGroups.single.pointId, 's1');
    expect(saves, 1);
    expect(t.takeException(), isNull);
  });

  testWidgets('P24 selected switch offers only its own keys', (t) async {
    final f = electricalLabFixture();
    f.electricalPoints.firstWhere((p) => p.id == 's1').modules[0] = ElectricalModuleType.switch2;
    await start(t, f, () async {});
    await tapPoint(t, f, 's1');
    await press(t, 'light-connect-selected');
    expect(find.text('Клавиша 1'), findsOneWidget);
    expect(find.text('Клавиша 2'), findsOneWidget);
    expect(find.byKey(const ValueKey('light-controller-s2-m1-1')), findsNothing);
    await press(t, 'light-controller-s1-m1-2');
    await tapPoint(t, f, 'l1');
    await press(t, 'light-group-save');
    expect(f.lightGroups.single.channel, 2);
    expect(t.takeException(), isNull);
  });
}
