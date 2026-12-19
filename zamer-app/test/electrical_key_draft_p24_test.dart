import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/main_electrical_lab.dart';
import 'package:zamer_app/widgets/electrical_plan_painter.dart';
import 'package:zamer_app/models/models.dart';

import 'package:zamer_app/services/electrical_key_draft.dart';
import 'package:zamer_app/services/electrical_light_control_service.dart';
import 'electrical_light_preview_p22_test.dart' show twoKeys;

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

  FloorPlan fresh({bool three = false}) {
    final f = electricalLabFixture();
    final p = f.electricalPoints.firstWhere((p) => p.id == 's1');
    if (three) {
      p.deviceCatalogId = 'switch.three';
    } else {
      p.modules[0] = ElectricalModuleType.switch2;
    }
    return f;
  }

  test('P24.4 swapping channels preserves IDs and names, invalid edits never leak', () {
    final f = twoKeys();
    final before = f.toJson();
    final keys = ElectricalKeyDraft.open(f, f.lightGroups.first)!;
    keys.slots[0]..clear()..add('l2');
    keys.slots[1]..clear()..add('l1');
    final swapped = keys.propose(f);
    expect(swapped.lightGroups.first.toJson(), f.lightGroups.first.withLights(['l2']).toJson());
    expect(swapped.lightGroups.last.toJson(), f.lightGroups.last.withLights(['l1']).toJson());
    expect(ElectricalLightControlService.validGroups(swapped).length, 2);
    keys.slots[1].add('l2');
    expect(() => keys.propose(f), throwsFormatException);
    expect(f.toJson(), before);
  });

  testWidgets('P24.4 assign, toggle separately or together, save once, undo both keys', (t) async {
    final f = fresh();
    final before = f.toJson();
    var saves = 0;
    await start(t, f, () async { saves++; });
    await tapPoint(t, f, 's1');
    await press(t, 'light-connect-selected');
    await tapPoint(t, f, 'l1');
    await press(t, 'light-controller-s1-m1-2');
    await tapPoint(t, f, 'l2');
    expect(paint(t).draftChannels, {'l1':1,'l2':2});
    await press(t, 'light-pick-test');
    expect(paint(t).previewLightIds, {'l2'});
    await press(t, 'light-controller-s1-m1-1');
    expect(paint(t).previewLightIds, {'l1','l2'});
    await press(t, 'light-controller-s1-m1-2');
    expect(paint(t).previewLightIds, {'l1'});
    expect(f.toJson(), before);
    expect(saves, 0);
    await press(t, 'light-group-save');
    expect(f.lightGroups.map((g) => g.channel), [1,2]);
    expect(f.lightGroups.map((g) => g.lightIds.single), ['l1','l2']);
    expect(saves, 1);
    await t.tap(find.byTooltip('Назад'));
    await t.pumpAndSettle();
    expect(f.toJson(), before);
    expect(t.takeException(), isNull);
  });

  testWidgets('P24.4 lamp transfer is reversible, emptying an existing key requires confirmation', (t) async {
    final f = twoKeys();
    final before = f.toJson();
    var saves = 0;
    await start(t, f, () async { saves++; });
    await tapPoint(t, f, 's1');
    await press(t, 'light-connect-selected');
    await tapPoint(t, f, 'l2');
    expect(paint(t).draftChannels, {'l1':1,'l2':1});
    await press(t, 'light-pick-undo');
    expect(paint(t).draftChannels, {'l1':1,'l2':2});
    await tapPoint(t, f, 'l2');
    await press(t, 'light-group-save');
    await t.tap(find.text('Вернуться'));
    await t.pumpAndSettle();
    expect(f.toJson(), before);
    expect(saves, 0);
    await press(t, 'light-group-save');
    await press(t, 'confirm-empty-keys');
    expect(f.lightGroups.single.id, 'g1');
    expect(f.lightGroups.single.lightIds, ['l1','l2']);
    expect(saves, 1);
    expect(t.takeException(), isNull);
  });

  testWidgets('P24.4 room selection reserves unsaved lamps from other channels', (t) async {
    final f = fresh();
    final before = f.toJson();
    await start(t, f, () async { fail('unexpected write'); });
    await tapPoint(t, f, 's1');
    await press(t, 'light-connect-selected');
    await tapPoint(t, f, 'l1');
    await press(t, 'light-pick-rooms');
    await press(t, 'light-controller-s1-m1-2');
    await tapPoint(t, f, 'l1');
    expect(paint(t).draftChannels, {'l1':1});
    await tapPoint(t, f, 'l2');
    expect(paint(t).draftChannels, {'l1':1,'l2':2});
    await t.tap(find.text('Отмена'));
    await t.pumpAndSettle();
    expect(f.toJson(), before);
    expect(t.takeException(), isNull);
  });

  testWidgets('P24.4 three keys and storage failure roll back together', (t) async {
    final f = fresh(three: true);
    final before = f.toJson();
    var saves = 0;
    await start(t, f, () async {
      if (++saves == 1) throw StateError('storage unavailable');
    });
    await tapPoint(t, f, 's1');
    await press(t, 'light-connect-selected');
    for (var i = 1; i <= 3; i++) {
      await press(t, 'light-controller-s1-m1-$i');
      await tapPoint(t, f, 'l$i');
    }
    await press(t, 'light-group-save');
    expect(f.toJson(), before);
    expect(paint(t).draftChannels, {'l1':1,'l2':2,'l3':3});
    await press(t, 'light-group-save');
    expect(ElectricalLightControlService.validGroups(f).length, 3);
    expect(saves, 2);
    expect(t.takeException(), isNull);
  });
}
