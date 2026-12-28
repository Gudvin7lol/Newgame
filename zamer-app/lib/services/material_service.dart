import 'dart:math' as math;
import '../models/models.dart';
import 'geometry_service.dart';
import 'putty_takeoff.dart';
import 'engineering_service.dart';
import 'work_surface_service.dart';

class MaterialService {
  static MaterialEstimate underlay(RoomMaterialSettings s, double laminateArea) {
    final underlayNeed = laminateArea * 1.05;
    final sheet = s.underlayMode == 'sheet';
    final packArea = sheet
        ? s.underlaySheetWidthMm * s.underlaySheetHeightMm / 1000000
        : s.underlayRollM2;
    final hasArea = packArea.isFinite && packArea > 0;
    return MaterialEstimate(
        name: 'Подложка',
        quantity: underlayNeed,
        unit: 'м²',
        packages: hasArea ? (underlayNeed / packArea - 1e-9).ceil() : null,
        packageLabel: sheet ? 'лист.' : 'рул.',
        packageSize: hasArea ? packArea : null,
        note: 'Запас 5%',
      );
  }

  static List<MaterialEstimate> roomEstimates(
    FloorPlan floor,
    RoomFace face,
    RoomMeta meta, {
    Map<String,double> workVolumes=const {},
    double? laminateAreaM2,
    double? tileFloorAreaM2,
    double? paintWallAreaM2,
    double? puttyWallAreaM2,
    double? plasterWallAreaM2,
    double? tileWallAreaM2,
  }) {
    final s = meta.materials;
    final result = <MaterialEstimate>[];
    final floorArea = face.areaM2;
    final wallArea = GeometryService.roomNetWallAreaM2(floor, face);
    final skirting = GeometryService.roomSkirtingM(floor, face);
    // Explicit finish zones are computed by the same geometry services as
    // WorkGenerationService. Defaults preserve direct legacy callers.
    final laminateArea = workVolumes['floor_laminate'] ?? laminateAreaM2 ??
        ((s.floorMode == 'tile' || s.floorTile || s.floorMode == 'none')
            ? 0.0 : floorArea);
    final tileFloorArea = workVolumes['floor_tile'] ?? tileFloorAreaM2 ??
        ((s.floorMode == 'tile' || s.floorTile) ? floorArea : 0.0);
    // Legacy callers without a work board still know the retained area.
    // Unknown mixed tile overlap must not become a full-wall quantity.
    final legacyTakeoff = RoomWallTakeoff(
        wallArea, s.wallTile ? wallArea : 0.0, meta.retainedTileM2);
    final retained = meta.retainedTileM2 != 0;
    final legacyBase = retained
        ? (legacyTakeoff.plasterArea ?? double.nan) : wallArea;
    final legacyFinish = retained
        ? (legacyTakeoff.puttyArea ?? double.nan) : wallArea;
    final paintWallArea = s.underWallpaper ? 0.0 : paintWallAreaM2 ?? (s.wallPaint ? legacyFinish : 0.0);
    final puttyArea = puttyWallAreaM2 ?? (retained || s.underWallpaper ? legacyFinish : paintWallArea);
    final plasterArea = plasterWallAreaM2 ?? legacyBase;
    final tileWallArea = tileWallAreaM2 ??
        (s.wallTile ? (legacyTakeoff.reviewReason == null ? wallArea : double.nan) : 0.0);

    for (final layer in meta.floorLayers) {
      if (layer.thicknessMm > 0) {
        result.add(
          MaterialEstimate(
            name: 'Пирог пола: ${layer.name}',
            quantity: floorArea,
            unit: 'м²',
            note: 'Слой ${layer.thicknessMm.toStringAsFixed(0)} мм',
          ),
        );
      }
    }
    for (final layer in meta.wallLayers) {
      if (layer.thicknessMm > 0) {
        result.add(
          MaterialEstimate(
            name: 'Пирог стен: ${layer.name}',
            quantity: wallArea,
            unit: 'м²',
            note: 'Слой ${layer.thicknessMm.toStringAsFixed(0)} мм',
          ),
        );
      }
    }

    if (laminateArea > 0.0001) {
      final need = laminateArea * (1 + s.floorWastePct / 100);
      final packs = s.floorPackageM2 > 0
          ? (need / s.floorPackageM2).ceil()
          : null;
      result.add(
        MaterialEstimate(
          name: 'Ламинат / SPC',
          quantity: need,
          unit: 'м²',
          packages: packs,
          packageLabel: 'пач.',
          packageSize: s.floorPackageM2 > 0 ? s.floorPackageM2 : null,
          note: 'Запас ${s.floorWastePct.toStringAsFixed(0)}%',
        ),
      );
      result.add(underlay(s, workVolumes['floor_underlay']??laminateArea));
      result.add(
        MaterialEstimate(
          name: 'Плинтус',
          quantity: skirting * 1.05,
          unit: 'м',
          note: 'Запас 5%',
        ),
      );
    }

    if (tileFloorArea > 0.0001) {
      final need = tileFloorArea * (1 + s.floorTileWastePct / 100);
      result.add(
        MaterialEstimate(
          name: 'Плитка на пол',
          quantity: need,
          unit: 'м²',
          packages: s.floorTileBoxM2 > 0
              ? (need / s.floorTileBoxM2).ceil()
              : null,
          packageLabel: 'кор.',
          packageSize: s.floorTileBoxM2 > 0 ? s.floorTileBoxM2 : null,
          note: 'Запас ${s.floorTileWastePct.toStringAsFixed(0)}%',
        ),
      );
      final glueKg = tileFloorArea * s.tileGlueKgM2;
      result.add(
        MaterialEstimate(
          name: 'Плиточный клей (пол)',
          quantity: glueKg,
          unit: 'кг',
          packages: s.tileGlueBagKg > 0
              ? (glueKg / s.tileGlueBagKg).ceil()
              : null,
          packageLabel: 'меш.',
          packageSize: s.tileGlueBagKg > 0 ? s.tileGlueBagKg : null,
        ),
      );
    }

    if (s.wallPlaster && plasterArea.isFinite && plasterArea > .0001) {
      final kg = (workVolumes['wall_plaster']??plasterArea) * s.plasterThicknessMm * s.plasterKgM2Mm;
      result.add(
        MaterialEstimate(
          name: 'Штукатурка',
          quantity: kg,
          unit: 'кг',
          packages: s.plasterBagKg > 0 ? (kg / s.plasterBagKg).ceil() : null,
          packageLabel: 'меш.',
          packageSize: s.plasterBagKg > 0 ? s.plasterBagKg : null,
          note: 'Слой ${s.plasterThicknessMm.toStringAsFixed(0)} мм',
        ),
      );
    }

    if (s.wallPutty && puttyArea.isFinite && puttyArea > 0.0001) {
      final area = workVolumes['wall_putty'] ?? puttyArea;
      if (s.validPutty) {
        final mix = PuttyTakeoff([
          PuttyRoom(floor.id, face.key, meta.name, area, 0, 0),
        ], kgPerLayer: s.puttyKgM2Coat, layers: s.puttyCoats,
          bagKg: s.puttyBagKg, thicknessMm: s.puttyThicknessMm,
          reservePercent: s.puttyReservePct);
        result.add(MaterialEstimate(name: 'Шпаклёвка', quantity: mix.kg,
          unit: 'кг', packages: mix.bags, packageLabel: 'меш.',
          packageSize: s.puttyBagKg,
          note: '${s.underWallpaper ? "Под обои" : "Под покраску"} · '
              '${s.puttyCoats} × ${s.puttyThicknessMm} мм · запас ${s.puttyReservePct}%'));
      }
      if (s.glassFleece && s.validFleece) {
        final cloth = area * (1 + s.fleeceWastePct / 100);
        final glue = area * s.fleeceGlueKgM2;
        result.add(MaterialEstimate(name: 'Стеклохолст', quantity: cloth,
          unit: 'м²', packages: (cloth / s.fleeceRollM2 - 1e-10).ceil(),
          packageLabel: 'рул.', packageSize: s.fleeceRollM2,
          note: 'Запас ${s.fleeceWastePct}%'));
        result.add(MaterialEstimate(name: 'Клей для стеклохолста', quantity: glue,
          unit: 'кг', packages: (glue / s.fleeceGluePackKg - 1e-10).ceil(),
          packageLabel: 'вед.', packageSize: s.fleeceGluePackKg,
          note: '${s.fleeceGlueKgM2} кг/м² по чистой площади'));
      }
    }

    if (s.roomScreed && s.validScreed) {
      final kg = (workVolumes['screed'] ?? floorArea) * s.screedMm *
          s.screedKgM2Mm * (1 + s.screedWastePct / 100);
      result.add(MaterialEstimate(name: 'Сухая смесь для стяжки', quantity: kg,
        unit: 'кг', packages: (kg / s.screedBagKg - 1e-10).ceil(),
        packageLabel: 'меш.', packageSize: s.screedBagKg,
        note: '${s.screedMm} мм · ${s.screedKgM2Mm} кг/м²/мм · запас ${s.screedWastePct}%'));
    }

    if (paintWallArea > 0.0001) {
      final liters = s.paintCoverageM2L <= 0
          ? 0.0
          : (workVolumes['wall_paint']??paintWallArea) * s.paintCoats / s.paintCoverageM2L;
      result.add(
        MaterialEstimate(
          name: 'Краска для стен',
          quantity: liters,
          unit: 'л',
          packages: s.paintCanL > 0 ? (liters / s.paintCanL).ceil() : null,
          packageLabel: 'вед.',
          packageSize: s.paintCanL > 0 ? s.paintCanL : null,
          note: '${s.paintCoats} слоя',
        ),
      );
    }

    if (tileWallArea > 0.0001) {
      final need = (workVolumes['wall_tile']??tileWallArea) * (1 + s.wallTileWastePct / 100);
      result.add(
        MaterialEstimate(
          name: 'Плитка на стены',
          quantity: need,
          unit: 'м²',
          packages: s.wallTileBoxM2 > 0
              ? (need / s.wallTileBoxM2).ceil()
              : null,
          packageLabel: 'кор.',
          packageSize: s.wallTileBoxM2 > 0 ? s.wallTileBoxM2 : null,
          note: 'Запас ${s.wallTileWastePct.toStringAsFixed(0)}%',
        ),
      );
      final glueKg = (workVolumes['wall_tile']??tileWallArea) * s.tileGlueKgM2;
      result.add(
        MaterialEstimate(
          name: 'Плиточный клей (стены)',
          quantity: glueKg,
          unit: 'кг',
          packages: s.tileGlueBagKg > 0
              ? (glueKg / s.tileGlueBagKg).ceil()
              : null,
          packageLabel: 'меш.',
          packageSize: s.tileGlueBagKg > 0 ? s.tileGlueBagKg : null,
        ),
      );
    }

    final ceiling = meta.ceiling;
    if (ceiling.finish == 'stretch') {
      result.add(
        MaterialEstimate(
          name: 'Натяжной потолок',
          quantity: (workVolumes['ceiling_stretch']??floorArea) * 1.05,
          unit: 'м²',
          note: 'Запас 5%',
        ),
      );
      result.add(
        MaterialEstimate(
          name: 'Багет потолка',
          quantity: face.perimeterM * 1.05,
          unit: 'м',
          note: 'Запас 5%',
        ),
      );
    } else if (ceiling.finish == 'drywall') {
      result.add(
        MaterialEstimate(
          name: 'ГКЛ потолка',
          quantity: (workVolumes['ceiling_gkl']??floorArea) * 1.10,
          unit: 'м²',
          note: 'Запас 10%',
        ),
      );
      result.add(
        MaterialEstimate(
          name: 'Направляющий профиль потолка',
          quantity: face.perimeterM * 1.05,
          unit: 'м',
        ),
      );
    } else if (ceiling.finish == 'paint') {
      result.add(
        MaterialEstimate(
          name: 'Краска потолка',
          quantity: (workVolumes['ceiling_paint']??floorArea) * 2 / 10,
          unit: 'л',
          note: '2 слоя, 10 м²/л',
        ),
      );
    }
    final zoneArea = ceiling.zones.fold<double>(
      0,
      (sum, zone) => sum + EngineeringService.zoneAreaM2(face, zone),
    );
    if (zoneArea > 0) {
      result.add(
        MaterialEstimate(
          name: 'ГКЛ потолочных зон',
          quantity: zoneArea * 1.10,
          unit: 'м²',
          note: 'Зоны +10%',
        ),
      );
    }

    final heating = EngineeringService.warmFloor(face, meta.heating);
    if (heating.areaM2 > 0) {
      result.add(
        MaterialEstimate(
          name: 'Труба тёплого пола',
          quantity: heating.pipeM,
          unit: 'м',
          note:
              '${heating.circuits} контур(а) • шаг ${heating.spacingMm.round()} мм',
        ),
      );
      result.add(
        MaterialEstimate(
          name: 'Подложка тёплого пола',
          quantity: heating.areaM2 * 1.05,
          unit: 'м²',
        ),
      );
      result.add(
        MaterialEstimate(
          name: 'Контур коллектора',
          quantity: heating.circuits.toDouble(),
          unit: 'шт.',
        ),
      );
    }

    return result;
  }

  static PartitionTakeoff partitionTakeoff(
    FloorPlan floor, {
    double studSpacingMm = 600,
  }) {
    var lengthM = 0.0;
    var oneSideNetM2 = 0.0;
    var studs = 0;

    for (final wall in floor.walls.where((w) => w.type == WallType.partition)) {
      final lenMm = floor.wallLengthMm(wall);
      final hMm = wall.heightOverrideMm ?? floor.defaultHeightMm;
      lengthM += lenMm / 1000.0;
      var openingArea = 0.0;
      for (final o in wall.openings) {
        openingArea += o.widthMm * o.heightMm / 1000000.0;
      }
      oneSideNetM2 += math.max(0.0, lenMm * hMm / 1000000.0 - openingArea);
      studs += math.max(2, (lenMm / studSpacingMm).ceil() + 1);
    }

    final boardArea = oneSideNetM2 * 2 * 1.10;
    return PartitionTakeoff(
      wallLengthM: lengthM,
      netOneSideAreaM2: oneSideNetM2,
      boardAreaM2: boardArea,
      boardSheets: (boardArea / 3.0).ceil(),
      studs: studs,
      trackM: lengthM * 2 * 1.05,
      insulationM2: oneSideNetM2 * 1.05,
    );
  }

  static Map<String, double> wallConstructionVolumes(FloorPlan floor) {
    final result = <String, double>{};
    for (final wall in floor.walls) {
      final lengthMm = floor.wallLengthMm(wall);
      final heightMm = wall.heightOverrideMm ?? floor.defaultHeightMm;
      var volume = lengthMm * heightMm * wall.thicknessMm / 1000000000.0;
      for (final o in wall.openings) {
        volume -= o.widthMm * o.heightMm * wall.thicknessMm / 1000000000.0;
      }
      final key = wall.material.label;
      result[key] = (result[key] ?? 0) + math.max(0.0, volume);
    }
    return result;
  }
}
