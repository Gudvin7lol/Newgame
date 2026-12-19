import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/main_electrical_lab.dart';
import 'package:zamer_app/widgets/electrical_plan_painter.dart';
import 'package:zamer_app/models/models.dart';

import 'package:zamer_app/services/electrical_light_review.dart';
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

  test('P24.2 unused channels account for individual keys and broken references', () {
    final f = twoKeys();
    f.lightGroups.removeLast();
    final before = f.toJson();
    final review = ElectricalLightReview.inspect(f);
    expect(review.lampCount, 5);
    expect(review.lamps.length, 4);
    expect(review.freeKeys.where((o) => o.pointId == 's1').single.channel, 2);
    expect(review.groups.single.id, 'g1');
    expect(review.issues, isEmpty);
    expect(f.toJson(), before);
    f.electricalPoints.removeWhere((p) => p.id == 'l1');
    final broken = ElectricalLightReview.inspect(f);
    expect(broken.issues.single.group.id, 'g1');
    expect(broken.groups, isEmpty);
    expect(broken.freeKeys.where((o) => o.pointId == 's1').single.channel, 2);
  });

  test('P24.2 duplicate group IDs never appear as testable or unassigned', () {
    final f = twoKeys();
    f.lightGroups.add(ElectricalLightGroup.fromJson(f.lightGroups.first.toJson()));
    final review = ElectricalLightReview.inspect(f);
    expect(review.groups.single.id, 'g2');
    expect(review.issues, hasLength(2));
    expect(review.lamps.any((p) => p.id == 'l1'), isFalse);
    expect(review.freeKeys.any((o) => o.pointId == 's1'), isFalse);
  });

  testWidgets('P24.2 check all, isolate a group, cancel setup and reset without saving', (t) async {
    final f = twoKeys();
    final before = f.toJson();
    var saves = 0;
    await start(t, f, () async { saves++; });
    await press(t, 'electrical-light-preview');
    expect(paint(t).previewUnlinkedIds, containsAll(['s2', 's3', 'l3', 'l4', 'l5']));
    expect(paint(t).previewUnlinkedIds, isNot(contains('s1')));
    await press(t, 'light-preview-all');
    expect(paint(t).previewLightIds, {'l1','l2'});
    await press(t, 'light-review-open');
    await press(t, 'review-tab-groups');
    await press(t, 'review-group-g2');
    expect(paint(t).previewFocus.single.id, 'g2');
    expect(paint(t).previewLightIds, {'l2'});
    await press(t, 'light-review-open');
    await press(t, 'review-lamp-l3');
    expect(paint(t).lightPreview, isFalse);
    await press(t, 'lamp-cancel');
    expect(paint(t).previewLightIds, {'l2'});
    await press(t, 'light-preview-reset');
    expect(paint(t).previewLightIds, isEmpty);
    await press(t, 'light-preview-close');
    expect(f.toJson(), before);
    expect(saves, 0);
    expect(t.takeException(), isNull);
  });

  testWidgets('P24.2 free key routes to its own draft and returns to a working preview', (t) async {
    final f = twoKeys();
    f.lightGroups.removeLast();
    var saves = 0;
    await start(t, f, () async { saves++; });
    await press(t, 'electrical-light-preview');
    await tapPoint(t, f, 's1');
    expect(paint(t).previewLightIds, isEmpty);
    expect(find.byKey(const ValueKey('light-preview-free-s1-m1-2')), findsOneWidget);
    await press(t, 'light-review-open');
    await press(t, 'review-tab-keys');
    expect(find.byKey(const ValueKey('review-key-s1-m1-1')), findsNothing);
    await press(t, 'review-key-s1-m1-2');
    expect(paint(t).logicalLightGroup!.channel, 2);
    await tapPoint(t, f, 'l2');
    await press(t, 'light-group-save');
    expect(saves, 1);
    expect(paint(t).lightPreview, isTrue);
    expect(paint(t).previewLightIds, {'l2'});
    expect(paint(t).previewUnlinkedIds, isNot(contains('s1')));
    expect(paint(t).previewUnlinkedIds, isNot(contains('l2')));
    expect(f.lightGroups.first.lightIds, ['l1']);
    expect(t.takeException(), isNull);
  });

  testWidgets('P24.2 lamp setup preserves previous lights and the original selection', (t) async {
    final f = twoKeys();
    var saves = 0;
    await start(t, f, () async { saves++; });
    await tapPoint(t, f, 'l1');
    await press(t, 'lamp-test');
    await press(t, 'light-review-open');
    await press(t, 'review-lamp-l3');
    await tapPoint(t, f, 's2');
    await press(t, 'lamp-save');
    expect(paint(t).previewLightIds, {'l1','l3'});
    expect(paint(t).previewFocus.single.pointId, 's2');
    await press(t, 'light-preview-close');
    expect(paint(t).selectedPointId, 'l1');
    expect(saves, 1);
    expect(t.takeException(), isNull);
  });
}
