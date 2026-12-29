import '../models/models.dart';
import 'equipment_placement_service.dart';
import 'electrical_mechanism_edit.dart';
import 'geometry_service.dart';

class DemoProjectFactory {
  static const buildTag = '1.5.6+77';
  static const projectId = '__zamer_demo_1_5_6_77__';
  static const demoPrefix = '__zamer_demo_';

  static MeasureProject create() {
    final floor = FloorPlan(
      id: 'demo-floor',
      name: 'Этаж 1',
      defaultHeightMm: 2700,
      nodes: [
        PlanNode(id: 'n1', xMm: 0, yMm: 0),
        PlanNode(id: 'n2', xMm: 3000, yMm: 0),
        PlanNode(id: 'n3', xMm: 6100, yMm: 0),
        PlanNode(id: 'n4', xMm: 6100, yMm: 4700),
        PlanNode(id: 'n5', xMm: 6100, yMm: 6500),
        PlanNode(id: 'n6', xMm: 6100, yMm: 9350),
        PlanNode(id: 'n7', xMm: 3000, yMm: 9350),
        PlanNode(id: 'n8', xMm: 3000, yMm: 6500),
        PlanNode(id: 'n9', xMm: 0, yMm: 6500),
        PlanNode(id: 'n10', xMm: 0, yMm: 3500),
        PlanNode(id: 'n11', xMm: 3000, yMm: 3500),
        PlanNode(id: 'n12', xMm: 3000, yMm: 4700),
        PlanNode(id: 'n13', xMm: 4300, yMm: 4700),
        PlanNode(id: 'n14', xMm: 4300, yMm: 6500),
      ],
      walls: [
        _outer('w1', 'n1', 'n2', openings: [
          _window('win-bed-top', 1200, 1050),
        ]),
        _outer('w2', 'n2', 'n3', openings: [
          _window('win-living-top', 1400, 850),
        ]),
        _outer('w3', 'n3', 'n4', openings: [
          _window('win-living-right', 1400, 1900),
        ]),
        _outer('w4', 'n4', 'n5', openings: [
          _window('win-bath', 800, 500),
        ]),
        _outer('w5', 'n5', 'n6'),
        _outer('w6', 'n6', 'n7', openings: [
          WallOpening(
            id: 'entry-door',
            type: OpeningType.door,
            widthMm: 950,
            heightMm: 2100,
            offsetFromStartMm: 900,
            doorSwing: DoorSwing.rightIn,
          ),
        ]),
        _outer('w7', 'n7', 'n8'),
        _outer('w8', 'n8', 'n9'),
        _outer('w9', 'n9', 'n10', openings: [
          _window('win-kitchen-left', 1500, 700),
        ]),
        _outer('w10', 'n10', 'n1'),

        _partition('w11', 'n2', 'n11'),
        _partition('w12', 'n11', 'n12'),
        _partition('w13', 'n12', 'n8', openings: [
          _door('door-kitchen', 900, 650),
        ]),
        _partition('w14', 'n10', 'n11', openings: [
          _door('door-bedroom', 900, 1850),
        ]),
        _partition('w15', 'n12', 'n13', openings: [
          _door('door-living', 1000, 120),
        ]),
        _partition('w16', 'n13', 'n4'),
        _partition('w17', 'n13', 'n14', openings: [
          _door('door-bath', 800, 450),
        ]),
        _partition('w18', 'n8', 'n14', openings: [
          _door('door-entry', 900, 180),
        ]),
        _partition('w19', 'n14', 'n5'),
      ],
      planObjects: [
        PlanObject(
          id: 'bed',
          type: PlanObjectType.furniture,
          catalogId: 'bed-160',
          xMm: 1550,
          yMm: 1240,
          widthMm: 1800,
          depthMm: 2185,
          heightMm: 1055,
          label: 'Двуспальная кровать',
        ),
        PlanObject(
          id: 'bed-wardrobe',
          type: PlanObjectType.furniture,
          catalogId: 'wardrobe-2',
          xMm: 780,
          yMm: 3100,
          widthMm: 1200,
          depthMm: 640,
          heightMm: 2400,
          rotationDeg: 180,
          label: 'Шкаф',
        ),
        PlanObject(
          id: 'sofa',
          type: PlanObjectType.furniture,
          catalogId: 'sofa-3',
          xMm: 5510,
          yMm: 2350,
          widthMm: 2280,
          depthMm: 920,
          heightMm: 864,
          rotationDeg: 90,
          label: 'Диван',
        ),
        PlanObject(
          id: 'living-table',
          type: PlanObjectType.furniture,
          catalogId: 'zm_l12',
          xMm: 4350,
          yMm: 2450,
          widthMm: 1100,
          depthMm: 650,
          heightMm: 420,
          rotationDeg: 90,
          label: 'Журнальный стол',
        ),
        PlanObject(
          id: 'living-tv',
          type: PlanObjectType.furniture,
          catalogId: 'tv',
          xMm: 3095,
          yMm: 2350,
          widthMm: 1453,
          depthMm: 67,
          heightMm: 827,
          rotationDeg: 270,
          elevationMm: 950,
          label: 'TV',
        ),
        PlanObject(
          id: 'kitchen-sink',
          type: PlanObjectType.furniture,
          catalogId: 'kitchen-sink',
          xMm: 420,
          yMm: 4290,
          widthMm: 800,
          depthMm: 622,
          heightMm: 1265,
          rotationDeg: 270,
          label: 'Мойка',
        ),
        PlanObject(
          id: 'demo-upper', type: PlanObjectType.furniture, catalogId: 'kitchen-upper',
          xMm: 298, yMm: 4290, widthMm: 800, depthMm: 374, heightMm: 720,
          elevationMm: 1510, rotationDeg: 270, label: 'Навесной шкаф',
        ),
        PlanObject(
          id: 'kitchen-oven',
          type: PlanObjectType.furniture,
          catalogId: 'kitchen-oven',
          xMm: 420,
          yMm: 4990,
          widthMm: 600,
          depthMm: 631,
          heightMm: 906,
          rotationDeg: 270,
          label: 'Плита',
        ),
        PlanObject(
          id: 'fridge',
          type: PlanObjectType.furniture,
          catalogId: 'fridge',
          xMm: 430,
          yMm: 5620,
          widthMm: 600,
          depthMm: 653,
          heightMm: 2000,
          rotationDeg: 270,
          label: 'Холодильник',
        ),
        PlanObject(
          id: 'dining-table',
          type: PlanObjectType.furniture,
          catalogId: 'table-rect',
          xMm: 1850,
          yMm: 5200,
          widthMm: 1100,
          depthMm: 1100,
          heightMm: 750,
          label: 'Стол',
        ),
        ..._chairs(),
        for (final spot in const [
          ('bed', 1520.0, 1700.0),
          ('living', 4490.0, 2350.0),
          ('kitchen', 1580.0, 4950.0),
          ('bath', 5190.0, 5530.0),
          ('hall', 4500.0, 7900.0),
          ('corridor', 3600.0, 5620.0),
        ])
          PlanObject(
            id: 'demo-spot-${spot.$1}',
            type: PlanObjectType.lighting,
            catalogId: 'zm_lt03',
            xMm: spot.$2,
            yMm: spot.$3,
            widthMm: 113,
            depthMm: 98,
            heightMm: 150,
            elevationMm: 2550,
            label: 'Спот',
          ),
        PlanObject(
          id: 'toilet',
          type: PlanObjectType.sanitary,
          catalogId: 'toilet',
          xMm: 5680,
          yMm: 5150,
          widthMm: 366,
          depthMm: 648,
          heightMm: 833,
          rotationDeg: 90,
          label: 'Унитаз',
        ),
        PlanObject(
          id: 'sink',
          type: PlanObjectType.sanitary,
          catalogId: 'sink',
          xMm: 4690,
          yMm: 4985,
          widthMm: 600,
          depthMm: 450,
          heightMm: 298,
          elevationMm: 655,
          label: 'Раковина',
        ),
        PlanObject(
          id: 'shower',
          type: PlanObjectType.sanitary,
          catalogId: 'shower',
          xMm: 5535,
          yMm: 5960,
          widthMm: 900,
          depthMm: 925,
          heightMm: 2175,
          label: 'Душ',
        ),
        PlanObject(
          id: 'entry-wardrobe',
          type: PlanObjectType.furniture,
          catalogId: 'wardrobe-3',
          xMm: 5670,
          yMm: 7850,
          widthMm: 1200,
          depthMm: 640,
          heightMm: 2400,
          rotationDeg: 90,
          label: 'Шкаф',
        ),
        PlanObject(
          id: 'entry-console',
          type: PlanObjectType.furniture,
          catalogId: 'zm_l24',
          xMm: 3260,
          yMm: 8080,
          widthMm: 1120,
          depthMm: 340,
          heightMm: 840,
          rotationDeg: 270,
          label: 'Консоль',
        ),
      ],
    );

    // Resolve the ceiling mount and create the linked points before the
    // initial save. Opening the planner must leave stored projects untouched.
    for (final object in floor.planObjects) {
      if (object.type == PlanObjectType.lighting) {
        EquipmentPlacementService.moveBy(object, floor: floor);
      }
    }
    // Station measured from each wall's first node. The switches and lamps
    // are ordinary editable points, including the two keys in the corridor.
    void switchAt(String wallId, double mm, int side, List<String> loads) {
      final wall = floor.wallById(wallId)!;
      final a = floor.nodeById(wall.startNodeId)!;
      final b = floor.nodeById(wall.endNodeId)!;
      final t = mm / floor.wallLengthMm(wall);
      final point = ElectricalPoint(
        id: 'demo-switch-${loads.first}',
        type: ElectricalPointType.switchPoint,
        xMm: a.xMm + (b.xMm - a.xMm) * t,
        yMm: a.yMm + (b.yMm - a.yMm) * t,
        heightMm: 950, wallId: wallId, wallOffsetMm: mm, wallSide: side,
        label: 'Выключатель', circuit: 'Освещение',
        modules: [loads.length == 1 ? ElectricalModuleType.switch1 : ElectricalModuleType.switch2],
      );
      ElectricalMechanismEdit.initialize(point);
      floor.electricalPoints.add(point);
      const names = {'bed':'Спальня','living':'Гостиная','kitchen':'Кухня',
        'corridor':'Коридор','bath':'Ванная','hall':'Прихожая'};
      for (var i = 0; i < loads.length; i++) {
        final room = loads[i];
        floor.lightGroups.add(ElectricalLightGroup(
          id: 'demo-light-$room', name: names[room]!, pointId: point.id,
          mechanismId: point.mechanismRecords.single.id, channel: i + 1,
          lightIds: ['fixture:demo-spot-$room'],
        ));
      }
    }
    switchAt('w14', 1610, -1, ['bed']);
    switchAt('w16', 340, -1, ['living']);
    switchAt('w13', 390, 1, ['kitchen']);
    switchAt('w17', 255, 1, ['corridor','bath']);
    switchAt('w19', 300, 1, ['hall']);
    GeometryService.syncRoomMetadata(floor);
    final faces = GeometryService.roomFaces(floor);
    for (final face in faces) {
      final meta = floor.roomMetas.firstWhere((m) => m.faceKey == face.key);
      final c = face.centroid;
      meta.ceilingHeightMm = 2700;
      meta.materials.wallMaterialId = 'paint-warm-white';
      meta.materials.wallPaint = true;
      meta.materials.floorMode = 'laminate';
      meta.materials.floorMaterialId = 'oak-natural';
      meta.materials.laminatePlankLengthMm = 1380;
      meta.materials.laminatePlankWidthMm = 193;
      meta.materials.laminateOffsetMode = 'half';

      if (c.x < 3000 && c.y < 3500) {
        meta.name = 'Спальня';
        meta.materials.floorMaterialId = 'oak-light';
      } else if (c.x < 3000 && c.y >= 3500) {
        meta.name = 'Кухня';
        meta.materials.floorMode = 'tile';
        meta.materials.floorMaterialId = 'tile-light-stone';
      } else if (c.x >= 3000 && c.y < 4700) {
        meta.name = 'Гостиная';
        meta.materials.floorMaterialId = 'oak-natural';
      } else if (c.x >= 4300 && c.y >= 4700 && c.y < 6500) {
        meta.name = 'С/У';
        meta.materials.floorMode = 'tile';
        meta.materials.floorMaterialId = 'tile-dark';
        meta.materials.wallTile = true;
        meta.materials.wallTileMaterialId = 'tile-light-stone';
      } else if (c.y >= 6500) {
        meta.name = 'Прихожая';
        meta.materials.floorMaterialId = 'oak-honey';
      } else {
        meta.name = 'Коридор';
        meta.materials.floorMaterialId = 'oak-natural';
      }
    }

    return MeasureProject(
      id: projectId,
      name: 'Квартира, Калининград',
      address: '',
      floors: [floor],
    );
  }

  static PlanWall _outer(
    String id,
    String a,
    String b, {
    List<WallOpening> openings = const [],
  }) =>
      PlanWall(
        id: id,
        startNodeId: a,
        endNodeId: b,
        type: WallType.exterior,
        thicknessMm: 180,
        material: WallMaterial.brick,
        openings: openings,
      );

  static PlanWall _partition(
    String id,
    String a,
    String b, {
    List<WallOpening> openings = const [],
  }) =>
      PlanWall(
        id: id,
        startNodeId: a,
        endNodeId: b,
        type: WallType.partition,
        thicknessMm: 120,
        material: WallMaterial.drywall,
        openings: openings,
      );

  static WallOpening _window(String id, double width, double offset) =>
      WallOpening(
        id: id,
        type: OpeningType.window,
        widthMm: width,
        heightMm: 1500,
        offsetFromStartMm: offset,
        sillHeightMm: 900,
      );

  static WallOpening _door(String id, double width, double offset) =>
      WallOpening(
        id: id,
        type: OpeningType.door,
        widthMm: width,
        heightMm: 2100,
        offsetFromStartMm: offset,
        doorSwing: DoorSwing.leftIn,
      );

  static List<PlanObject> _chairs() => [
        PlanObject(
          id: 'chair-1',
          type: PlanObjectType.furniture,
          catalogId: 'chair',
          xMm: 1150,
          yMm: 5200,
          widthMm: 488,
          depthMm: 466,
          heightMm: 840,
          rotationDeg: 270,
        ),
        PlanObject(
          id: 'chair-2',
          type: PlanObjectType.furniture,
          catalogId: 'chair',
          xMm: 2550,
          yMm: 5200,
          widthMm: 488,
          depthMm: 466,
          heightMm: 840,
          rotationDeg: 90,
        ),
        PlanObject(
          id: 'chair-3',
          type: PlanObjectType.furniture,
          catalogId: 'chair',
          xMm: 1850,
          yMm: 4500,
          widthMm: 488,
          depthMm: 466,
          heightMm: 840,
        ),
        PlanObject(
          id: 'chair-4',
          type: PlanObjectType.furniture,
          catalogId: 'chair',
          xMm: 1850,
          yMm: 5900,
          widthMm: 488,
          depthMm: 466,
          heightMm: 840,
          rotationDeg: 180,
        ),
      ];
}
