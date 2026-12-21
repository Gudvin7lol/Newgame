import 'dart:math' as math;
import 'work_calendar.dart';

/// Room-side finish instruction for one wall, keyed by its stable wall ID.
/// Tiles fill the wall from floor level to tileHeightMm; the upper part is
/// available for paint. A different room on the other side has its own entry.
class WorkWallFinish {
  WorkWallFinish({
    required this.floorId,
    required this.roomId,
    required this.wallId,
    required this.tileHeightMm,
  });

  final String floorId, roomId, wallId;
  double tileHeightMm;

  String get key => '$floorId|$roomId|$wallId';

  Map<String, dynamic> toJson() => {
    'floorId': floorId,
    'roomId': roomId,
    'wallId': wallId,
    'tileHeightMm': tileHeightMm,
  };

  factory WorkWallFinish.fromJson(Map<String, dynamic> json) =>
      WorkWallFinish(
        floorId: json['floorId']?.toString() ?? '',
        roomId: json['roomId']?.toString() ?? '',
        wallId: json['wallId']?.toString() ?? '',
        tileHeightMm: (json['tileHeightMm'] as num?)?.toDouble() ?? 0,
      );
}

/// One straight division between tile and laminate within a room.
/// Coordinates are in the same millimetres as RoomFace.innerPolygon.
class WorkFloorFinishSplit {
  WorkFloorFinishSplit({
    required this.floorId,
    required this.roomId,
    required this.axis,
    required this.cutMm,
    required this.tileBeforeCut,
  });

  final String floorId, roomId;
  /// 'x' divides left/right; 'y' divides upper/lower in plan coordinates.
  final String axis;
  final double cutMm;
  final bool tileBeforeCut;

  Map<String, dynamic> toJson() => {
    'floorId': floorId,
    'roomId': roomId,
    'axis': axis,
    'cutMm': cutMm,
    'tileBeforeCut': tileBeforeCut,
  };

  factory WorkFloorFinishSplit.fromJson(Map<String, dynamic> json) =>
      WorkFloorFinishSplit(
        floorId: json['floorId']?.toString() ?? '',
        roomId: json['roomId']?.toString() ?? '',
        axis: json['axis']?.toString() ?? 'x',
        cutMm: (json['cutMm'] as num?)?.toDouble() ?? 0,
        tileBeforeCut: json['tileBeforeCut'] == true,
      );
}

/// A drawn, simple polygon on the floor, in plan millimetres.
/// Each room starts with its legacy base finish; drawn regions replace it
/// without changing the underlying RoomFace geometry.
class WorkFloorFinishZone {
  WorkFloorFinishZone({
    required this.id,
    required this.floorId,
    required this.roomId,
    required this.material,
    required List<math.Point<double>> polygon,
  }) : polygon = List.of(polygon);

  final String id, floorId, roomId;
  /// Supported in this iteration: tile and laminate.
  final String material;
  final List<math.Point<double>> polygon;

  Map<String, dynamic> toJson() => {
    'id': id, 'floorId': floorId, 'roomId': roomId, 'material': material,
    'polygon': [for (final p in polygon) {'xMm': p.x, 'yMm': p.y}],
  };

  factory WorkFloorFinishZone.fromJson(Map<String, dynamic> json) =>
      WorkFloorFinishZone(
        id: json['id']?.toString() ?? '',
        floorId: json['floorId']?.toString() ?? '',
        roomId: json['roomId']?.toString() ?? '',
        material: json['material']?.toString() ?? 'tile',
        polygon: [
          for (final point in ((json['polygon'] as List?) ?? const []))
            if (point is Map)
              math.Point<double>(
                (point['xMm'] as num?)?.toDouble() ?? 0,
                (point['yMm'] as num?)?.toDouble() ?? 0,
              ),
        ],
      );
}

/// Project-owned work records. They travel with the project's JSON/ZIP backup.
class WorkBoard {
  WorkBoard({List<WorkTask>? tasks, List<WorkIssue>? issues, List<WorkLog>? events,
    WorkCalendar? calendar, Map<String, double>? crewDailyHours,
    List<WorkWallFinish>? wallFinishes,
    List<WorkFloorFinishSplit>? floorFinishes,
    List<WorkFloorFinishZone>? floorZones})
      : tasks = tasks ?? [],
        issues = issues ?? [],
        events = events ?? [],
        calendar = calendar ?? WorkCalendar(),
        crewDailyHours = crewDailyHours ?? <String, double>{},
        wallFinishes = wallFinishes ?? <WorkWallFinish>[],
        floorFinishes = floorFinishes ?? <WorkFloorFinishSplit>[],
        floorZones = floorZones ?? <WorkFloorFinishZone>[];

  final List<WorkTask> tasks;
  final List<WorkIssue> issues;
  final List<WorkLog> events;
  final WorkCalendar calendar;
  /// Person-hours available per workday, indexed by a normalized crew name.
  final Map<String, double> crewDailyHours;
  final List<WorkWallFinish> wallFinishes;
  final List<WorkFloorFinishSplit> floorFinishes;
  final List<WorkFloorFinishZone> floorZones;


  double get actualProgress => _weighted((task) => task.progress);
  double get acceptedProgress => _weighted((task) => task.acceptedProgress);

  // Planned completion is a comparison metric, not a mutation of the baseline.
  double plannedProgress(DateTime at) => _weighted((task) =>
      calendar.plannedFraction(task.baselineStart, task.baselineFinish, at));

  double _weighted(double Function(WorkTask) portion) {
    final weight = tasks.fold<double>(0, (sum, task) => sum + math.max(0.1, task.hours));
    if (weight == 0) return 0;
    return tasks.fold<double>(0, (sum, task) =>
        sum + math.max(0.1, task.hours) * portion(task)) / weight;
  }

  void log(String description, {String? taskId}) {
    events.insert(0, WorkLog(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      timestamp: DateTime.now(),
      text: description,
      taskId: taskId,
    ));
  }

  Map<String, dynamic> toJson() => {
        'tasks': tasks.map((e) => e.toJson()).toList(),
        'issues': issues.map((e) => e.toJson()).toList(),
        'events': events.map((e) => e.toJson()).toList(),
        'calendar': calendar.toJson(),
        'crewDailyHours': crewDailyHours,
        'wallFinishes': wallFinishes.map((finish) => finish.toJson()).toList(),
        'floorFinishes': floorFinishes.map((finish) => finish.toJson()).toList(),
        'floorZones': floorZones.map((zone) => zone.toJson()).toList(),
      };

  factory WorkBoard.fromJson(Map<String, dynamic> json) => WorkBoard(
        floorZones: ((json['floorZones'] as List?) ?? const [])
            .whereType<Map>()
            .map((value) => WorkFloorFinishZone.fromJson(
              Map<String, dynamic>.from(value)))
            .toList(),
        floorFinishes: ((json['floorFinishes'] as List?) ?? const [])
            .whereType<Map>()
            .map((value) => WorkFloorFinishSplit.fromJson(
              Map<String, dynamic>.from(value)))
            .toList(),
        wallFinishes: ((json['wallFinishes'] as List?) ?? const [])
            .whereType<Map>()
            .map((value) => WorkWallFinish.fromJson(
              Map<String, dynamic>.from(value)))
            .toList(),
        crewDailyHours: ((json['crewDailyHours'] as Map?) ?? const {})
            .map((key, value) => MapEntry(key.toString(),
                value is num ? value.toDouble() : 8.0)),
        calendar: WorkCalendar.fromJson(
          Map<String, dynamic>.from((json['calendar'] as Map?) ?? const {})),
        tasks: ((json['tasks'] as List?) ?? const [])
            .map((e) => WorkTask.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        issues: ((json['issues'] as List?) ?? const [])
            .map((e) => WorkIssue.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        events: ((json['events'] as List?) ?? const [])
            .map((e) => WorkLog.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );
}

class WorkTask {
  WorkTask({
    required this.id,
    required this.title,
    required this.start,
    required this.finish,
    DateTime? baselineStart,
    DateTime? baselineFinish,
    required this.quantity,
    required this.unit,
    required this.hours,
    this.floorId,
    this.roomId,
    this.roomName = '',
    this.assignee = '',
    this.category = 'Отделка',
    this.predecessorId,
    this.done = 0,
    this.accepted = 0,
    this.paused = false,
    this.lagDays = 0,
    this.operationCode,
    this.generatedKey,
    this.quantityOverride = false,
    this.acceptedAt,
    List<String>? requiredPredecessorIds,
    List<String>? surfaceWallIds,
    List<String>? coStageTaskIds,
    this.needsQuantityReview = false,
  }) : coStageTaskIds = coStageTaskIds ?? [],
       surfaceWallIds = surfaceWallIds ?? [],
       requiredPredecessorIds = requiredPredecessorIds ?? [],
       baselineStart = baselineStart ?? start,
       baselineFinish = baselineFinish ?? finish;

  final DateTime baselineStart, baselineFinish;
  final String id;
  String title, unit, category, assignee, roomName;
  String? floorId, roomId, predecessorId;
  DateTime start, finish;
  double quantity, done, accepted, hours;
  bool paused;
  int lagDays;
  String? operationCode, generatedKey;
  bool quantityOverride;
  DateTime? acceptedAt;
  /// All required gates. Legacy tasks retain the single predecessorId.
  final List<String> requiredPredecessorIds;
  /// Peers in one parallel phase. These tasks can start independently, but
  /// their common successors must wait until all peers are accepted.
  final List<String> coStageTaskIds;
  /// Wall sides referenced by this task, interpreted in its floorId/roomId.
  final List<String> surfaceWallIds;
  bool needsQuantityReview;

  // Match the rounded figures actually displayed, including legacy quantities.
  double get visibleBalance => (double.parse(quantity.toStringAsFixed(1)) * 10 -
      double.parse(done.toStringAsFixed(1)) * 10).round() / 10;
  double? afterAdding(double value) {
    if (!value.isFinite || value <= 0 || value > quantity + .1 || complete) return null;
    final step = double.parse(value.toStringAsFixed(1));
    if (step <= 0 || step > visibleBalance) return null;
    if (step == visibleBalance) return quantity;
    return double.parse((done + step).toStringAsFixed(1)).clamp(done, quantity).toDouble();
  }

  double get progress => quantity <= 0 ? 0 : (done / quantity).clamp(0, 1).toDouble();
  double get acceptedProgress =>
      quantity <= 0 ? 0 : (accepted / quantity).clamp(0, 1).toDouble();
  bool get fullyAccepted => quantity > 0 && accepted >= quantity - 0.0001;
  bool get complete => quantity > 0 && done >= quantity - 0.0001;

  bool isDelayed(DateTime now) =>
      now.isAfter(DateTime(finish.year, finish.month, finish.day, 23, 59, 59)) &&
      !complete;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'start': start.toIso8601String(),
        'finish': finish.toIso8601String(),
        'baselineStart': baselineStart.toIso8601String(),
        'baselineFinish': baselineFinish.toIso8601String(),
        'quantity': quantity,
        'unit': unit,
        'hours': hours,
        'floorId': floorId,
        'roomId': roomId,
        'roomName': roomName,
        'assignee': assignee,
        'category': category,
        'predecessorId': predecessorId,
        'done': done,
        'accepted': accepted,
        'paused': paused,
        'lagDays': lagDays,
        'operationCode': operationCode,
        'generatedKey': generatedKey,
        if(quantityOverride) 'quantityOverride':true,
        if(acceptedAt!=null)'acceptedAt':acceptedAt!.toIso8601String(),
        'requiredPredecessorIds': requiredPredecessorIds,
        'coStageTaskIds': coStageTaskIds,
        'surfaceWallIds': surfaceWallIds,
        'needsQuantityReview': needsQuantityReview,
      };

  factory WorkTask.fromJson(Map<String, dynamic> json) => WorkTask(
        id: json['id']?.toString() ?? '',
        title: json['title']?.toString() ?? 'Работа',
        start: DateTime.tryParse(json['start']?.toString() ?? '') ?? DateTime.now(),
        finish: DateTime.tryParse(json['finish']?.toString() ?? '') ?? DateTime.now(),
        baselineStart: DateTime.tryParse(json['baselineStart']?.toString() ?? ''),
        baselineFinish: DateTime.tryParse(json['baselineFinish']?.toString() ?? ''),
        quantity: (json['quantity'] as num?)?.toDouble() ?? 0,
        unit: json['unit']?.toString() ?? 'м²',
        hours: (json['hours'] as num?)?.toDouble() ?? 1,
        floorId: json['floorId']?.toString(),
        roomId: json['roomId']?.toString(),
        roomName: json['roomName']?.toString() ?? '',
        assignee: json['assignee']?.toString() ?? '',
        category: json['category']?.toString() ?? 'Отделка',
        predecessorId: json['predecessorId']?.toString(),
        done: (json['done'] as num?)?.toDouble() ?? 0,
        accepted: (json['accepted'] as num?)?.toDouble() ?? 0,
        paused: json['paused'] == true,
        lagDays: (json['lagDays'] as num?)?.toInt() ?? 0,
        operationCode: json['operationCode']?.toString(),
        generatedKey: json['generatedKey']?.toString(),
        quantityOverride: json['quantityOverride']==true,
        acceptedAt:DateTime.tryParse(json['acceptedAt']?.toString()??''),
        requiredPredecessorIds: ((json['requiredPredecessorIds'] as List?) ?? const [])
            .map((value) => value.toString()).toList(),
        coStageTaskIds: ((json['coStageTaskIds'] as List?) ?? const [])
            .map((value) => value.toString()).toList(),
        needsQuantityReview: json['needsQuantityReview'] == true,
        surfaceWallIds: ((json['surfaceWallIds'] as List?) ?? const [])
            .map((value) => value.toString()).toList(),
      );
}

class WorkIssue {
  WorkIssue({
    required this.id,
    required this.title,
    required this.createdAt,
    this.taskId,
    this.roomId,
    this.roomName = '',
    this.description = '',
    this.responsible = '',
    this.priority = 'Средняя',
    this.due,
    this.closedAt,
  });

  final String id;
  String title, description, roomName, responsible, priority;
  String? taskId, roomId;
  DateTime createdAt;
  DateTime? due, closedAt;
  bool get open => closedAt == null;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'createdAt': createdAt.toIso8601String(),
        'taskId': taskId,
        'roomId': roomId,
        'roomName': roomName,
        'description': description,
        'responsible': responsible,
        'priority': priority,
        'due': due?.toIso8601String(),
        'closedAt': closedAt?.toIso8601String(),
      };

  factory WorkIssue.fromJson(Map<String, dynamic> json) => WorkIssue(
        id: json['id']?.toString() ?? '',
        title: json['title']?.toString() ?? 'Замечание',
        createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? '') ?? DateTime.now(),
        taskId: json['taskId']?.toString(),
        roomId: json['roomId']?.toString(),
        roomName: json['roomName']?.toString() ?? '',
        description: json['description']?.toString() ?? '',
        responsible: json['responsible']?.toString() ?? '',
        priority: json['priority']?.toString() ?? 'Средняя',
        due: DateTime.tryParse(json['due']?.toString() ?? ''),
        closedAt: DateTime.tryParse(json['closedAt']?.toString() ?? ''),
      );
}

class WorkLog {
  WorkLog({required this.id, required this.timestamp, required this.text, this.taskId});
  final String id, text;
  final DateTime timestamp;
  final String? taskId;
  Map<String, dynamic> toJson() => {
        'id': id, 'timestamp': timestamp.toIso8601String(), 'text': text, 'taskId': taskId,
      };
  factory WorkLog.fromJson(Map<String, dynamic> json) => WorkLog(
        id: json['id']?.toString() ?? '',
        timestamp: DateTime.tryParse(json['timestamp']?.toString() ?? '') ?? DateTime.now(),
        text: json['text']?.toString() ?? '',
        taskId: json['taskId']?.toString(),
      );
}
