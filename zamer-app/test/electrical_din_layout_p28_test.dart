import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/main_electrical_lab.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/models/electrical_design_draft.dart';
import 'package:zamer_app/services/electrical_auto_groups.dart';
import 'package:zamer_app/services/electrical_din_layout.dart';
import 'package:zamer_app/widgets/electrical_din_view.dart';

void main() {
  FloorPlan floor() {
    final f = electricalLabFixture();
    f.electricalDesignDraft = (ElectricalAutoGroups(f)..setEstimates(true)).design;
    return f;
  }

  test('P28 stable rows, reserve, wide devices, no overlaps or row wrapping', () {
    final f = floor();
    final before = f.toJson();
    final d = ElectricalDinLayout(f);
    d.resize(rows: 0,columns: 6,reserved: 2);
    d.change(0,width: 3,model: 'Test A');
    d.change(1,width: 4,model: 'Test B');
    expect(d.complete,isTrue);
    expect(d.used,d.lines.length+5);
    expect(d.free+d.used+2,d.rows*6);
    expect(d.slots.first.take(2),[-1,-1]);
    for (final entry in d.places.entries) {
      final i = entry.key, p = entry.value;
      expect(p.slot+d.width(i),lessThanOrEqualTo(6));
      expect(d.slots[p.row].getRange(p.slot,p.slot+d.width(i)),everyElement(i));
    }
    expect(f.toJson(),before);
    f.electricalDesignDraft = d.apply();
    final next = ElectricalDinLayout(FloorPlan.fromJson(f.toJson()));
    expect(next.slots,d.slots);
    expect(next.getItem(0)!.model,'Test A');
    expect(next.design.consumers['r1']!.estimated,isTrue);
  });

  test('P28 fixed manual positions, rejected move is atomic and resize reports overflow', () {
    final f = floor();
    final key = ElectricalDinLayout(f).lines[2].id;
    final lock = ElectricalLineManualDraft(lineId:key,phase:ElectricalPhase.l1,
        moduleRow:0,moduleIndex:4,lockedFields:{'position','phase'});
    f.electricalDesignDraft!.lineOverrides[key] = lock;
    final d = ElectricalDinLayout(f);
    d.resize(rows:0,columns:6,reserved:1);
    expect(d.places[2],(row:0,slot:4));
    d.change(1,width:2,model:'Manual',pin:(row:0,slot:1));
    expect(() => d.move(0,0,1),throwsFormatException);
    expect(() => d.move(0,0,4),throwsFormatException);
    expect(() => d.move(0,0,0),throwsFormatException);
    expect(() => d.move(2,0,3),throwsFormatException);
    expect(() => d.move(1,0,5),throwsFormatException);
    expect(d.places[1],(row:0,slot:1));
    expect(d.apply().lineOverrides[key]!.toJson(),lock.toJson());
    d.resize(rows:1,columns:6,reserved:1);
    expect(d.issues,isNotEmpty);
    expect(d.complete,isFalse);
    expect(d.apply,throwsFormatException);
    d.resize(rows:0,columns:6,reserved:1);
    expect(d.complete,isTrue);
    expect(d.places[1],(row:0,slot:1));
  });

  test('P28 stale group does not inherit the previous model or pin', () {
    final f = floor();
    final d = ElectricalDinLayout(f);
    final i = d.lines.indexWhere((l) => l.pointIds.contains('r4'));
    d.change(i,width:2,model:'Old',pin:(row:0,slot:0));
    f.electricalDesignDraft = d.apply();
    f.electricalPoints.removeWhere((p) => p.id == 'r5');
    final next = ElectricalDinLayout(f);
    final j = next.lines.indexWhere((l) => l.pointIds.contains('r4'));
    expect(next.stale(j),isTrue);
    expect(next.places.containsKey(j),isFalse);
    expect(next.apply,throwsFormatException);
    next.reset(j);
    expect(next.complete,isTrue);
    f.electricalPoints.first.label = 'Changed';
    expect(next.apply,throwsFormatException);
  });

  test('P28 compatibility and validation of cabinet settings', () {
    final f = electricalLabFixture();
    final d = ElectricalDinLayout(f);
    expect(f.electricalDesignDraft,isNull);
    expect(ElectricalDesignDraft().toJson().containsKey('din'),isFalse);
    expect(() => d.resize(rows:0,columns:6,reserved:7),throwsFormatException);
    expect(d.cabinet.columns,12);
    expect(() => d.change(0,width:7,model:''),throwsFormatException);
    expect(d.getItem(0),isNull);
    expect(d.complete,isTrue);
  });

  Future<void> tap(WidgetTester t, String key) async {
    final finder = find.byKey(ValueKey(key));
    if (finder.hitTestable().evaluate().isEmpty) {
      await t.ensureVisible(finder);
      await t.pumpAndSettle();
    }
    await t.tap(finder);
    await t.pumpAndSettle();
  }

  Future<void> start(WidgetTester t, FloorPlan f, Future<void> Function() save) async {
    t.view.physicalSize = const Size(360,780);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(ElectricalLabApp(floor:f,onChanged:save));
    await t.pumpAndSettle();
    await tap(t,'electrical-view-board');
    await tap(t,'electrical-din-layout');
  }

  testWidgets('P28 phone no partial changes, configure, pin, commit and undo', (t) async {
    final f = electricalLabFixture();
    var saves = 0;
    await start(t,f,() async {saves++;});
    await tap(t,'din-size');
    await tap(t,'din-cols-6');
    await tap(t,'din-rows-1');
    await tap(t,'din-size-apply');
    expect(t.widget<FilledButton>(find.byKey(const ValueKey('din-save'))).onPressed,isNull);
    await t.pageBack();
    await t.pumpAndSettle();
    expect(saves,0);
    expect(f.electricalDesignDraft,isNull);
    await tap(t,'electrical-din-layout');
    await tap(t,'din-device-0');
    await tap(t,'din-width-2');
    await tap(t,'din-move');
    await tap(t,'din-slot-0-2');
    expect(f.electricalDesignDraft,isNull);
    await tap(t,'din-save');
    expect(saves,1);
    final saved = ElectricalDinLayout(f);
    expect(saved.width(0),2);
    expect(saved.places[0],(row:0,slot:2));
    expect(find.byType(ElectricalDinRails),findsOneWidget);
    await tap(t,'electrical-lab-back-plan');
    await t.tap(find.byTooltip('Назад'));
    await t.pumpAndSettle();
    expect(saves,2);
    expect(f.electricalDesignDraft,isNull);
    expect(t.takeException(),isNull);
  });

  testWidgets('P28 failed write restores previous grouping', (t) async {
    final f = floor();
    final before = f.toJson();
    await start(t,f,() async {throw StateError('write');});
    await tap(t,'din-save');
    expect(find.textContaining('Не удалось сохранить компоновку'),findsOneWidget);
    expect(f.toJson(),before);
    expect(t.takeException(),isNull);
  });
}
