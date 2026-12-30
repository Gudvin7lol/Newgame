import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/services/plan_direct_interaction.dart';
import 'package:zamer_app/services/layout_service.dart';

void main() {
  test('saving and restoring keeps the picked start and staggered rows', () {
    final settings = RoomMaterialSettings(
      floorDirectionDeg: 0,
      laminateOffsetMode: 'half',
      laminatePlankWidthMm: 193,
      tilePattern: 'third',
      tileHeightMm: 600,
      underlayMode: 'sheet',
      underlaySheetHeightMm: 1000,
      underlayOffsetYMm: 1015,
    );
    final room = RoomMeta(id: 'r', faceKey: 'face', name: 'Пол', materials: settings);
    LayoutService.setPatternStart(settings, const math.Point<double>(-20, 1380),
        const math.Point<double>(1500, 750));
    final saved = RoomMeta.fromJson(room.toJson()).materials;
    expect(saved.floorLayoutStartXMm, -20);
    expect(saved.floorLayoutStartYMm, 1380);
    expect(saved.laminateOffsetXMm, -1520);
    expect(saved.laminateOffsetYMm, 630);
    expect(saved.tileOffsetYMm, 630);
    expect(saved.underlayOffsetYMm, 1015);
    settings.floorLayoutStartXMm = settings.floorLayoutStartYMm = null;
    final unanchored = RoomMeta.fromJson(room.toJson()).materials;
    expect(unanchored.laminateOffsetYMm, 244);
    expect(unanchored.tileOffsetYMm, 630);
  });

  test('diagonal tile and wood share the picked point after drag and rotation', () {
    const anchor = math.Point<double>(1200, -400);
    final settings = RoomMaterialSettings(
      floorMode: 'tile', floorTile: true, tilePattern: 'diagonal',
      floorDirectionDeg: 0, laminatePattern: 'herringbone',
    );
    LayoutService.setPatternStart(settings, const math.Point<double>(1500, -100), anchor);
    PlanDirectInteraction.shiftFloorLayout(settings,
        worldDxMm: 1500, worldDyMm: -300, anchor: anchor);
    expect(settings.floorLayoutStartXMm, 3000);
    expect(settings.floorLayoutStartYMm, -400);
    expect(settings.laminateOffsetXMm, 1800);
    expect(settings.laminateOffsetYMm, 0);
    expect(settings.tileOffsetXMm, closeTo(1800 / math.sqrt2, .001));
    expect(settings.tileOffsetYMm, closeTo(-1800 / math.sqrt2, .001));
    settings.floorDirectionDeg = 90;
    LayoutService.setPatternStart(settings, const math.Point<double>(3000, -400), anchor);
    expect(settings.laminateOffsetXMm, closeTo(0, .001));
    expect(settings.laminateOffsetYMm, closeTo(-1800, .001));
    expect(settings.tileOffsetXMm, closeTo(-1800 / math.sqrt2, .001));
    expect(settings.tileOffsetYMm, closeTo(-1800 / math.sqrt2, .001));
    final other = RoomMaterialSettings();
    LayoutService.copyFloorPattern(settings, other);
    expect(other.floorLayoutStartXMm, 3000);
    expect(other.floorLayoutStartYMm, -400);
  });

  test('direct object drag moves and snaps furniture in plan space', () {
    final object = PlanObject(
      id: 'chair-1',
      type: PlanObjectType.furniture,
      xMm: 1000,
      yMm: 2000,
    );

    PlanDirectInteraction.moveObjectByMm(
      object,
      dxMm: 126,
      dyMm: -84,
    );

    expect(object.xMm, 1130);
    expect(object.yMm, 1920);
  });

  test('laminate layout drag changes physical offsets', () {
    final settings = RoomMaterialSettings(
      floorMode: 'laminate',
      floorDirectionDeg: 0,
      laminatePlankLengthMm: 1380,
      laminatePlankWidthMm: 193,
    );

    PlanDirectInteraction.shiftFloorLayout(
      settings,
      worldDxMm: 140,
      worldDyMm: 50,
    );

    expect(settings.laminateOffsetXMm, 140);
    expect(settings.laminateOffsetYMm, 50);
  });

  test('tile layout drag follows the selected direction', () {
    final settings = RoomMaterialSettings(
      floorMode: 'tile',
      floorTile: true,
      floorDirectionDeg: 90,
      tileWidthMm: 600,
      tileHeightMm: 600,
    );

    PlanDirectInteraction.shiftFloorLayout(
      settings,
      worldDxMm: 100,
      worldDyMm: 0,
    );

    expect(settings.tileOffsetXMm.abs(), lessThan(0.001));
    expect(settings.tileOffsetYMm, closeTo(500, 0.001));
  });
  test('herringbone drag wraps by its real run and pitch', () {
    final settings = RoomMaterialSettings(
      floorMode: 'laminate',
      laminatePattern: 'herringbone',
      floorDirectionDeg: 0,
      laminatePlankLengthMm: 1380,
      laminatePlankWidthMm: 193,
    );

    final run = settings.laminatePlankLengthMm / math.sqrt2;
    final pitch = settings.laminatePlankWidthMm * math.sqrt2;
    PlanDirectInteraction.shiftFloorLayout(
      settings,
      worldDxMm: run + 40,
      worldDyMm: pitch + 30,
    );

    expect(settings.laminateOffsetXMm, closeTo(40, 0.001));
    expect(settings.laminateOffsetYMm, closeTo(30, 0.001));

    settings.laminateOffsetXMm = run + 12;
    settings.laminateOffsetYMm = pitch + 18;
    settings.normalizeFormats();
    expect(settings.laminateOffsetXMm, closeTo(12, 0.001));
    expect(settings.laminateOffsetYMm, closeTo(18, 0.001));
  });

}
