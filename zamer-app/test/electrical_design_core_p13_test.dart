import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/models/electrical_design_draft.dart';
import 'package:zamer_app/services/electrical_design_engine.dart';
import 'package:zamer_app/services/electrical_room_geometry.dart';
import 'package:zamer_app/services/geometry_service.dart';

FloorPlan example() {
  final floor = FloorPlan(id: 'f', name: 'Этаж');
  void point(String id, ElectricalPointType type) =>
      floor.electricalPoints.add(ElectricalPoint(
          id: id, type: type, xMm: 0, yMm: 0));
  point('hob', ElectricalPointType.appliance);
  point('oven', ElectricalPointType.appliance);
  point('dish', ElectricalPointType.appliance);
  point('s1', ElectricalPointType.socket);
  point('s2', ElectricalPointType.socket);
  point('s3', ElectricalPointType.socket);
  point('s4', ElectricalPointType.socket);
  return floor;
}

ElectricalConsumerDraft consumer(
    String id, ElectricalConsumerKind kind, double power, {
    String? room = 'kitchen',
    double factor = 1,
    bool dedicated = false,
    bool wet = false,
    bool threePhase = false,
    String? lockedLine,
    String? catalog,
}) => ElectricalConsumerDraft(
    pointId: id, kind: kind, roomId: room,
    installedWatts: power, demandFactor: factor,
    isDedicated: dedicated, isWetZone: wet,
    threePhase: threePhase, lockedLineId: lockedLine,
    catalogId: catalog);

void main() {
  test('P11 plan compatibility and P13 JSON/undo preserve manual locks', () {
    final floor = example();
    final legacy = FloorPlan.fromJson(floor.toJson());
    expect(legacy.electricalDesignDraft, isNull);
    floor.electricalDesignDraft = ElectricalDesignDraft(
      settings: const ElectricalSupplyDraft(phasesCount: 3,
          inputBreakerAmps: 25),
      consumers: {'hob': consumer('hob', ElectricalConsumerKind.dedicated,
          7000, dedicated: true)},
      lineOverrides: {
        'point:hob': const ElectricalLineManualDraft(
          lineId: 'point:hob', phase: ElectricalPhase.l1,
          cableSectionMm2: 6, breakerAmps: 32,
          lockedFields: {'phase', 'breaker', 'cable'},
        ),
      },
    );
    final copy = FloorPlan.fromJson(floor.toJson());
    expect(copy.electricalDesignDraft!.settings.phasesCount, 3);
    expect(copy.electricalDesignDraft!.lineOverrides['point:hob']!
        .lockedFields.contains('breaker'), isTrue);
    floor.restoreFrom(legacy);
    expect(floor.electricalDesignDraft, isNull);
    floor.restoreFrom(copy);
    expect(floor.electricalDesignDraft!.lineOverrides['point:hob']!.phase,
        ElectricalPhase.l1);
  });

  test('separate kitchen dedicated loads from backsplash sockets', () {
    final floor = example();
    final design = ElectricalDesignDraft(consumers: {
      'hob': consumer('hob', ElectricalConsumerKind.dedicated,
          7000, factor: .8, dedicated: true),
      'oven': consumer('oven', ElectricalConsumerKind.dedicated,
          3500, factor: .8, dedicated: true),
      'dish': consumer('dish', ElectricalConsumerKind.dedicated,
          2000, factor: .8, dedicated: true, wet: true),
      for (var i = 1; i <= 4; i++)
        's$i': consumer('s$i', ElectricalConsumerKind.sockets,
            700, factor: .7, catalog: 'socket_kitchen', wet: true),
    });
    final result = ElectricalDesignEngine.calculate(floor, design);
    expect(result.lines, hasLength(4));
    expect(result.lines.where((l) => l.id.startsWith('point:')),
        hasLength(3));
    final socketLine = result.lines.singleWhere(
        (l) => l.kind == ElectricalConsumerKind.sockets);
    expect(socketLine.pointIds, hasLength(4));
    expect(socketLine.demandWatts, closeTo(1960, .001));
    expect(result.installedWatts, closeTo(15300, .001));
    expect(result.approvedForInstallation, isFalse);
    // The engine never hallucinates cable sizes or automatically accepted MCBs.
    expect(result.issues.map((e) => e.code),
        contains('UNVERIFIED_INSTALLATION'));
  });

  test('phase locks persist and unfixed lines balance around them', () {
    final floor = FloorPlan(id: '3ph', name: 'Три фазы');
    for (final id in ['a', 'b', 'c', 'light']) {
      floor.electricalPoints.add(ElectricalPoint(id: id,
          type: id == 'light' ? ElectricalPointType.ceilingLight
              : ElectricalPointType.appliance, xMm: 0, yMm: 0));
    }
    final design = ElectricalDesignDraft(
      settings: const ElectricalSupplyDraft(phasesCount: 3,
          inputBreakerAmps: 25),
      consumers: {
        for (final id in ['a', 'b', 'c'])
          id: consumer(id, ElectricalConsumerKind.dedicated,
              2200, dedicated: true),
        'light': consumer('light', ElectricalConsumerKind.lighting,
            400, room: 'kitchen'),
      },
      lineOverrides: {
        'point:a': const ElectricalLineManualDraft(
          lineId: 'point:a', phase: ElectricalPhase.l3,
          lockedFields: {'phase'},
        ),
      },
    );
    final result = ElectricalDesignEngine.calculate(floor, design);
    expect(result.lines.singleWhere((l) => l.id == 'point:a').phase,
        ElectricalPhase.l3);
    expect(result.lines.where((l) => l.phase == ElectricalPhase.l1),
        isNotEmpty);
    expect(result.lines.where((l) => l.phase == ElectricalPhase.l2),
        isNotEmpty);
  });

  test('manual protection conflict remains visible, not silently fixed', () {
    final floor = FloorPlan(id: 's', name: 'Санузел');
    floor.electricalPoints.add(ElectricalPoint(id: 'socket',
        type: ElectricalPointType.socket, xMm: 0, yMm: 0));
    final draft = ElectricalDesignDraft(
      consumers: {
        'socket': consumer('socket', ElectricalConsumerKind.sockets,
            2200, room: 'bath', wet: true),
      },
      lineOverrides: {
        'auto:sockets:bath:1': const ElectricalLineManualDraft(
          lineId: 'auto:sockets:bath:1',
          breakerAmps: 25, cableSectionMm2: 2.5,
          adjustedAmpacityAmps: 20,
          lockedFields: {'breaker', 'cable'},
        ),
      },
    );
    final result = ElectricalDesignEngine.calculate(floor, draft);
    expect(result.issues.map((e) => e.code),
        containsAll(['ERR_CABLE_OVERLOAD', 'ERR_SOCKET_RATING',
          'ERR_WET_NO_RCD']));
    expect(draft.lineOverrides['auto:sockets:bath:1']!.breakerAmps, 25);
    expect(result.approvedForInstallation, isFalse);
  });

  test('unknown demand never becomes an apparently complete zero load', () {
    final floor = FloorPlan(id: 'u', name: 'Этаж');
    floor.electricalPoints.add(ElectricalPoint(
        id: 'p', type: ElectricalPointType.socket, xMm: 0, yMm: 0));
    final result = ElectricalDesignEngine.calculate(
        floor, ElectricalDesignDraft());
    expect(result.demandWatts, isNull);
    expect(result.issues.map((e) => e.code),
        containsAll(['MISSING_LOAD_ASSUMPTIONS', 'INCOMPLETE_LOADS']));
    expect(result.approvedForInstallation, isFalse);
  });

  test('unclassified appliance never appears as zero power', () {
    final floor = FloorPlan(id: 'missing', name: 'Дом');
    floor.electricalPoints.add(ElectricalPoint(id: 'hob',
        type: ElectricalPointType.appliance,
        xMm: 0, yMm: 0));
    final report = ElectricalDesignEngine.calculate(
        floor, ElectricalDesignDraft());
    expect(report.installedWatts, isNull);
    expect(report.demandWatts, isNull);
    expect(report.issues.map((e) => e.code),
        contains('MISSING_CONSUMER_CLASS'));
  });

  test('cannot lock a three-phase device onto L1', () {
    final floor = FloorPlan(id: '3ph', name: 'Дом');
    floor.electricalPoints.add(ElectricalPoint(id: 'hob',
        type: ElectricalPointType.appliance,
        xMm: 0, yMm: 0));
    final draft = ElectricalDesignDraft(
      settings: const ElectricalSupplyDraft(phasesCount: 3),
      consumers: {
        'hob': consumer('hob', ElectricalConsumerKind.dedicated,
            7000, dedicated: true, threePhase: true),
      },
      lineOverrides: {
        'point:hob': const ElectricalLineManualDraft(
          lineId: 'point:hob',
          phase: ElectricalPhase.l1,
          lockedFields: {'phase'},
        ),
      },
    );
    final result = ElectricalDesignEngine.calculate(floor, draft);
    expect(result.lines.single.phase, ElectricalPhase.threePhase);
    expect(result.issues.map((e) => e.code), contains('ERR_PHASE_LOCK'));
  });

  test('locked dedicated appliances cannot be merged into one circuit', () {
    final floor = FloorPlan(id: 'd', name: 'Кухня');
    for (final id in ['hob', 'oven']) {
      floor.electricalPoints.add(ElectricalPoint(id: id,
          type: ElectricalPointType.appliance, xMm: 0, yMm: 0));
    }
    final draft = ElectricalDesignDraft(consumers: {
      'hob': consumer('hob', ElectricalConsumerKind.dedicated,
          7000, dedicated: true, lockedLine: 'manual:same'),
      'oven': consumer('oven', ElectricalConsumerKind.dedicated,
          3500, dedicated: true, lockedLine: 'manual:same'),
    });
    final result = ElectricalDesignEngine.calculate(floor, draft);
    expect(result.issues.map((e) => e.code),
        contains('ERR_DEDICATED_MERGED'));
    expect(draft.consumers['oven']!.lockedLineId, 'manual:same');
    expect(result.approvedForInstallation, isFalse);
  });

  test('stale manual phase lock is saved but not silently transferred', () {
    final floor = FloorPlan(id: 'r', name: 'Спальня');
    for (final id in ['a', 'b']) {
      floor.electricalPoints.add(ElectricalPoint(id: id,
          type: ElectricalPointType.socket, xMm: 0, yMm: 0));
    }
    final draft = ElectricalDesignDraft(
      settings: const ElectricalSupplyDraft(phasesCount: 3),
      consumers: {
        'a': consumer('a', ElectricalConsumerKind.sockets,
            350, room: 'bed'),
        'b': consumer('b', ElectricalConsumerKind.sockets,
            350, room: 'bed'),
      },
      lineOverrides: {
        'auto:sockets:bed:1': const ElectricalLineManualDraft(
          lineId: 'auto:sockets:bed:1',
          phase: ElectricalPhase.l2,
          lockedFields: {'phase'},
          pointIdsSnapshot: ['a'],
        ),
      },
    );
    final result = ElectricalDesignEngine.calculate(floor, draft);
    expect(result.issues.map((e) => e.code),
        contains('ERR_STALE_LINE_OVERRIDE'));
    expect(result.lines.single.pointIds, ['a', 'b']);
    expect(result.lines.single.phase, ElectricalPhase.l1);
    expect(draft.lineOverrides['auto:sockets:bed:1']!.phase,
        ElectricalPhase.l2);
  });

  test('invalid supply and invalid lock payload fail closed', () {
    final design = ElectricalDesignDraft(
      settings: const ElectricalSupplyDraft(phasesCount: 2));
    expect(design.validate, throwsFormatException);
    final broken = ElectricalDesignDraft(
      lineOverrides: {
        'x': const ElectricalLineManualDraft(
          lineId: 'x', lockedFields: {'unrecognised'}),
      },
    );
    expect(broken.validate, throwsFormatException);
  });
  test('unassigned ceiling lights use real room geometry and two wall distances', () {
    final floor = FloorPlan(id:'room',name:'Этаж',nodes:[
      PlanNode(id:'a',xMm:0,yMm:0),PlanNode(id:'b',xMm:4000,yMm:0),
      PlanNode(id:'c',xMm:4000,yMm:3000),PlanNode(id:'d',xMm:0,yMm:3000),
    ],walls:[
      PlanWall(id:'ab',startNodeId:'a',endNodeId:'b'),
      PlanWall(id:'bc',startNodeId:'b',endNodeId:'c'),
      PlanWall(id:'cd',startNodeId:'c',endNodeId:'d'),
      PlanWall(id:'da',startNodeId:'d',endNodeId:'a'),
    ]);
    GeometryService.syncRoomMetadata(floor);
    for (final (id,x) in [('one',1000.0),('two',2000.0)]) {
      floor.electricalPoints.add(ElectricalPoint(id:id,type:ElectricalPointType.ceilingLight,xMm:x,yMm:1000));
    }
    final bases=ElectricalRoomGeometry.lightBases(floor,floor.electricalPoints.first);
    expect(bases,hasLength(2));
    final result=ElectricalDesignEngine.calculate(floor,ElectricalDesignDraft());
    expect(result.lines,hasLength(1));
    expect(result.lines.single.pointIds,hasLength(2));
    expect(result.demandWatts,isNull);
    expect(result.approvedForInstallation,isFalse);
  });

}
