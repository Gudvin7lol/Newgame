import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/main_electrical_lab.dart';
import 'package:zamer_app/widgets/electrical_plan_painter.dart';
import 'package:zamer_app/models/models.dart';

import 'package:zamer_app/services/electrical_light_rooms.dart';
import 'package:zamer_app/services/electrical_light_control_service.dart';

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

  FloorPlan sharedWall() {
    final f = electricalLabFixture();
    for (final side in [1, -1]) {
      f.electricalPoints.add(ElectricalPoint(
        id: side == 1 ? 'west' : 'east',
        type: ElectricalPointType.wallLight, wallId: 'bk',
        xMm: 3500, yMm: 1500, wallOffsetMm: 1500, wallSide: side,
      ));
    }
    return f;
  }

  Future<void> roomTap(WidgetTester t, double x, double y) async {
    await t.tapAt(t.getTopLeft(plan) + paint(t).p(x,y));
    await t.pumpAndSettle();
  }

  test('P24.3 room membership respects both sides of the same wall and excludes unknown sides', () {
    final f = sharedWall();
    f.electricalPoints.add(ElectricalPoint(id: 'missing', type: ElectricalPointType.wallLight,
        wallId: 'bk', xMm: 3500, yMm: 1750, wallSide: 0));
    f.electricalPoints.add(ElectricalPoint(id: 'outside', type: ElectricalPointType.ceilingLight,
        xMm: -200, yMm: -300));
    final before = f.toJson();
    final index = ElectricalLightRooms.inspect(f, 'new');
    final kitchen = index.at(const Offset(1200, 1300))!;
    final lounge = index.at(const Offset(6300, 1500))!;
    expect(kitchen.available, {'l1','west'});
    expect(lounge.available, {'l2','east'});
    expect(index.unplaced, {'missing','outside'});
    expect(index.at(const Offset(3500, 1500)), isNull);
    expect(index.at(const Offset(-200, -300)), isNull);
    expect(kitchen.toggle({'l1','l2'}), {'l1','l2','west'});
    expect(kitchen.toggle({'l1','l2','west'}), {'l2'});
    expect(f.toJson(), before);
  });

  test('P24.3 existing groups keep their lamps, only the edited group can reselect them', () {
    final f = ElectricalLightControlService.put(sharedWall(), ElectricalLightGroup(
      id: 'existing', name: 'Бра', pointId: 's2', mechanismId: 'm1',
      channel: 1, lightIds: ['west']));
    final before = f.toJson();
    const at = Offset(1000, 1200);
    final room = ElectricalLightRooms.inspect(f, 'new').at(at)!;
    expect(room.busyCount, 1);
    expect(room.toggle({}), {'l1'});
    expect(ElectricalLightRooms.inspect(f, 'existing').at(at)!.available, {'west','l1'});
    expect(f.toJson(), before);
  });

  testWidgets('P24.3 partial selection, room undo, live draft switch and one save', (t) async {
    final f = sharedWall();
    final before = f.toJson();
    var saves = 0;
    await start(t, f, () async { saves++; });
    await tapPoint(t, f, 's1');
    await press(t, 'light-connect-selected');
    await tapPoint(t, f, 'l1');
    await press(t, 'light-pick-rooms');
    expect(paint(t).lightRooms, isNotNull);
    await roomTap(t, 1250, 1250);
    expect(paint(t).logicalLightGroup!.lightIds.toSet(), {'l1','west'});
    await press(t, 'light-pick-undo');
    expect(paint(t).logicalLightGroup!.lightIds, ['l1']);
    await roomTap(t, 1250, 1250);
    await roomTap(t, 6500, 2000);
    await roomTap(t, 6500, 2000);
    await press(t, 'light-pick-test');
    expect(paint(t).lightRooms, isNull);
    expect(paint(t).lightPreview, isTrue);
    expect(paint(t).previewLightIds, {'l1','west'});
    await tapPoint(t, f, 's1');
    expect(paint(t).previewLightIds, isEmpty);
    await press(t, 'light-draft-toggle');
    await tapPoint(t, f, 'l2');
    expect(paint(t).previewLightIds, {'l1','west'});
    expect(f.toJson(), before);
    expect(saves, 0);
    await press(t, 'light-group-save');
    expect(f.lightGroups.single.lightIds.toSet(), {'l1','west'});
    expect(paint(t).lightPreview, isFalse);
    expect(saves, 1);
    expect(t.takeException(), isNull);
  });

  testWidgets('P24.3 skip busy lamps and cancel draft without any writes', (t) async {
    final f = ElectricalLightControlService.put(sharedWall(), ElectricalLightGroup(
      id: 'existing', name: 'Бра', pointId: 's2', mechanismId: 'm1',
      channel: 1, lightIds: ['west']));
    final before = f.toJson();
    var saves = 0;
    await start(t, f, () async { saves++; });
    await tapPoint(t, f, 's1');
    await press(t, 'light-connect-selected');
    await press(t, 'light-pick-rooms');
    await roomTap(t, 1400, 1200);
    expect(paint(t).logicalLightGroup!.lightIds, ['l1']);
    expect(find.textContaining('занято 1'), findsOneWidget);
    await press(t, 'light-pick-single');
    await tapPoint(t, f, 'l2');
    await press(t, 'light-pick-test');
    expect(paint(t).previewLightIds, {'l1','l2'});
    await t.tap(find.text('Отмена'));
    await t.pumpAndSettle();
    expect(paint(t).lightPreview, isFalse);
    expect(paint(t).logicalLightGroup, isNull);
    expect(f.toJson(), before);
    expect(saves, 0);
    expect(t.takeException(), isNull);
  });
}
