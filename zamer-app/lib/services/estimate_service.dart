import '../models/models.dart';
import 'engineering_service.dart';
import 'geometry_service.dart';
import 'material_service.dart';
import 'work_floor_surface_service.dart';
import 'work_surface_service.dart';

class EstimateLine {
  const EstimateLine(this.name, this.unit, this.quantity, this.unitPrice, {
    this.priceKey,
    this.detail = '',
    this.derivedPrice = false,
  });
  final String name, unit;
  final double quantity, unitPrice;
  /// Purchase price keys are unique to the physical package specification.
  final String? priceKey;
  final String detail;
  /// True if a pack price was estimated from an existing source-unit price.
  final bool derivedPrice;
  double get total => quantity * unitPrice;
  String get key => priceKey ?? '$name|$unit';
}

class ProjectEstimate {
  const ProjectEstimate(this.lines, {this.quantityIssues = const []});
  final List<EstimateLine> lines;
  final List<String> quantityIssues;
  double get pricedTotal => lines.fold(0, (sum, line) => sum + line.total);
  int get unpricedCount => lines.where((line) => line.unitPrice <= 0).length;
  int get derivedPriceCount =>
      lines.where((line) => line.derivedPrice).length;
}

/// Aggregated by exact material and physical packaging capacity.
class _PurchaseGroup {
  _PurchaseGroup(this.name, this.sourceUnit, this.packageUnit, this.packageSize);
  final String name, sourceUnit;
  final String? packageUnit;
  final double? packageSize;
  double required = 0;
  void add(double value) => required += value;
}

class EstimateService {
  // Editable planning assumptions. Keep purchase units separate from
  // consumption units and only round after aggregation across the floor.
  static const allowances=<String,(String,String,double,double)>{
    'primer':('Грунтовка','л/м²',.12,10),
    'grout':('Затирка','кг/м²',.35,2),
    'waterproof':('Гидроизоляция','кг/м²',1.5,15),
    'screed':('Сухая смесь для стяжки','кг/м²',80,25),
    'screws':('Саморезы ГКЛ','шт/м²',20,500),
  };
  static Map<String,double> consumption(MeasureProject p){
    final saved=p.finance['consumption'];
    return {for(final e in allowances.entries)
      e.key:saved is Map && saved[e.key] is num ? (saved[e.key] as num).toDouble() : e.value.$3};
  }
  static const _operations = {
    'floor_tile':'Укладка плитки пола','floor_laminate':'Укладка ламината',
    'floor_underlay':'Укладка подложки','wall_plaster':'Штукатурка стен',
    'wall_putty':'Шпаклёвка стен','wall_paint':'Покраска стен',
    'wall_tile':'Укладка плитки стен','ceiling_stretch':'Монтаж натяжного потолка',
    'ceiling_gkl':'Монтаж потолка ГКЛ','ceiling_paint':'Покраска потолка',
    'warm_floor':'Монтаж водяного тёплого пола',
  };

  static Map<String,double> _volumes(MeasureProject p,FloorPlan floor,RoomMeta meta){
    final result=<String,double>{};
    for(final task in p.workBoard.tasks){
      final code=task.operationCode;
      if(task.fullyAccepted || (task.generatedKey!=null && !task.quantityOverride))continue;
      if(task.floorId!=floor.id || task.roomId!=meta.id || code==null ||
          task.needsQuantityReview || task.unit!='м²' || task.quantity<=0 || !task.quantity.isFinite)continue;
      result[code]=(result[code]??0)+task.quantity;
    }
    return result;
  }
  static List<String> quantityIssues(MeasureProject project, {FloorPlan? onlyFloor}) {
    final issues = <String>[];
    for (final floor in onlyFloor == null ? project.floors : [onlyFloor]) {
      for (final face in GeometryService.roomFaces(floor)) {
        final room = floor.roomMetaByKey(face.key);
        if (room == null) continue;
        final issue = WorkSurfaceService.roomTakeoff(
            project.workBoard, floor, face).reviewReason;
        final s = room.materials;
        final label = '${floor.name} · ${room.name}';
        if (s.wallPutty && !s.validPutty) issues.add('$label · Проверьте расход и фасовку шпаклёвки');
        if (s.wallPutty && s.glassFleece && !s.validFleece) issues.add('$label · Уточните рулон, расход и фасовку клея для стеклохолста');
        if (s.roomScreed && !s.validScreed) issues.add('$label · Уточните толщину, расход и мешок стяжки');
        if (issue != null) issues.add('${floor.name} · ${room.name}: $issue');
      }
    }
    return List.unmodifiable(issues);
  }

  static ProjectEstimate buildWork(MeasureProject project, {FloorPlan? onlyFloor, Map<String,double>? roomCosts}) {
    final amounts = <String, double>{};
    var room = '';
    var overrides=<String,double>{};
    void add(String name, String unit, double quantity) {
      if(unit=='м²')quantity=overrides[name]??quantity;
      if (!quantity.isFinite || quantity <= 0) return;
      final key = '$name|$unit';
      amounts[key] = (amounts[key] ?? 0) + quantity;
      roomCosts?.update(room, (v) => v + quantity * (project.workRates[key] ?? 0), ifAbsent: () => quantity * (project.workRates[key] ?? 0));
    }

    for (final floor in onlyFloor == null ? project.floors : [onlyFloor]) {
      GeometryService.syncRoomMetadata(floor);
      for (final face in GeometryService.roomFaces(floor)) {
        final meta = floor.roomMetaByKey(face.key);
        if (meta == null) continue;
        room = '${floor.id}/${meta.id}';
        final volumes=_volumes(project,floor,meta);
        overrides={for(final entry in volumes.entries)
          if(_operations.containsKey(entry.key))_operations[entry.key]!:entry.value};
        final s = meta.materials;
        final area = face.areaM2;
        final wallTakeoff = WorkSurfaceService.roomTakeoff(
            project.workBoard, floor, face);
        final walls = wallTakeoff.plasterArea;
        final floorParts = WorkFloorSurfaceService.areas(
          project.workBoard, floor, face);
        final paintWalls = wallTakeoff.puttyArea;
        final tileWalls = wallTakeoff.newTile;
        final assigned = WorkSurfaceService.hasAssignments(
          project.workBoard, floor, meta);
        add('Укладка плитки пола', 'м²', floorParts.tileM2);
        add('Укладка ламината', 'м²', floorParts.laminateM2);
        // Underlay is not laid beneath a standard bonded-tile finish.
        add('Укладка подложки', 'м²', floorParts.laminateM2);
        if (s.wallPlaster && walls != null) add('Штукатурка стен', 'м²', walls);
        if (s.wallPutty && paintWalls != null) add('Шпаклёвка стен', 'м²', paintWalls);
        if (s.roomScreed) add('Устройство стяжки пола', 'м²', volumes['screed'] ?? area);
        if (s.wallPutty && s.glassFleece && paintWalls != null) {
          add('Наклейка стеклохолста', 'м²', volumes['wall_putty'] ?? paintWalls);
        }
        if (!s.underWallpaper && (s.wallPaint || assigned) && paintWalls != null) {
          add('Покраска стен', 'м²', paintWalls);
        }
        if ((s.wallTile || assigned) && wallTakeoff.reviewReason == null) {
          add('Укладка плитки стен', 'м²', tileWalls);
        }
        add(
          switch (meta.ceiling.finish) {
            'stretch' => 'Монтаж натяжного потолка',
            'drywall' => 'Монтаж потолка ГКЛ',
            _ => 'Покраска потолка',
          },
          'м²',
          area,
        );
        final heating = EngineeringService.warmFloor(face, meta.heating);
        add('Монтаж водяного тёплого пола', 'м²', heating.areaM2);
      }
      room = '';
      overrides.clear();
      final partitions = MaterialService.partitionTakeoff(floor);
      add('Монтаж перегородок', 'м²', partitions.boardAreaM2 / 2);
      for (final wall in floor.walls) {
        if (wall.demolition || wall.projectLayer == ProjectLayer.demolition) {
          add(
            'Демонтаж стен',
            'м²',
            floor.wallLengthMm(wall) /
                1000 *
                (wall.heightOverrideMm ?? floor.defaultHeightMm) /
                1000,
          );
        }
        for (final opening in wall.openings) {
          add(
            opening.type == OpeningType.door
                ? 'Установка двери'
                : 'Установка окна',
            'шт.',
            1,
          );
        }
      }
      add(
        'Монтаж электроточек',
        'шт.',
        floor.electricalPoints.length.toDouble(),
      );
      for (final run in EngineeringService.routeLengths(floor).entries) {
        add('Монтаж трубы: ${run.key.label}', 'м', run.value);
      }
    }
    // Include manually planned jobs without charging a measured operation twice.
    for(final task in project.workBoard.tasks){
      if(onlyFloor!=null && task.floorId!=onlyFloor.id)continue;
      if(task.needsQuantityReview || (task.unit=='м²' && task.roomId!=null &&
          task.floorId!=null && _operations.containsKey(task.operationCode)))continue;
      if (task.unit == 'м²' && task.operationCode == 'screed' &&
          project.floors.where((f) => f.id == task.floorId).any((f) =>
              f.roomMetas.any((m) => m.id == task.roomId && m.materials.roomScreed))) continue;
      if(task.generatedKey!=null && const {'doors','partitions'}.contains(task.operationCode))continue;
      room=task.floorId==null||task.roomId==null?'':'${task.floorId}/${task.roomId}';
      add(task.title,task.unit,task.quantity);
    }
    final lines = amounts.entries.map((entry) {
      final pivot = entry.key.lastIndexOf('|');
      return EstimateLine(
        entry.key.substring(0, pivot),
        entry.key.substring(pivot + 1),
        entry.value,
        project.workRates[entry.key] ?? 0,
      );
    }).toList()..sort((a, b) => a.name.compareTo(b.name));
    return ProjectEstimate(lines, quantityIssues: quantityIssues(project, onlyFloor: onlyFloor));
  }

  static String _allowanceDetail(String name) =>
      allowances.values.any((rule) => rule.$1 == name)
          ? 'Расход по ориентировочной норме; уточните по упаковке и толщине слоя'
          : '';

  /// One room takeoff for room sheets, reports, project estimates and
  /// procurement. Norm previews are transient; the caller must explicitly
  /// save them if the user approves changes. Zero excludes that material.
  static List<MaterialEstimate> roomMaterials(
    MeasureProject project, FloorPlan floor, RoomFace face, RoomMeta meta, {
    Map<String, double>? norms,
  }) {
    final floorParts = WorkFloorSurfaceService.areas(
        project.workBoard, floor, face);
    final wallTakeoff = WorkSurfaceService.roomTakeoff(
        project.workBoard, floor, face);
    final paintWalls = wallTakeoff.puttyArea;
    final wallScopeValid = wallTakeoff.reviewReason == null;
    final tileWalls = wallTakeoff.newTile;
    final assigned = WorkSurfaceService.hasAssignments(
        project.workBoard, floor, meta);
    final volumes = _volumes(project, floor, meta);
    final paintWall = (!meta.materials.underWallpaper && (meta.materials.wallPaint || assigned))
        ? (paintWalls ?? double.nan) : 0.0;
    final tileWall = wallScopeValid && (meta.materials.wallTile || assigned)
        ? tileWalls : 0.0;
    final result = MaterialService.roomEstimates(
      floor, face, meta, workVolumes: volumes,
      laminateAreaM2: floorParts.laminateM2,
      tileFloorAreaM2: floorParts.tileM2,
      paintWallAreaM2: paintWall,
      puttyWallAreaM2: paintWalls ?? double.nan,
      plasterWallAreaM2: wallTakeoff.plasterArea ?? double.nan,
      tileWallAreaM2: tileWall,
    );

    // Defaults are present before the finance screen is ever opened.
    final rules = {...consumption(project), ...?norms};
    final section = project.workBoard.tasks.where((task) =>
        task.floorId == floor.id && task.roomId == meta.id &&
        task.unit == 'м²');
    double scheduled(String code, double fallback) {
      final jobs = section.where((task) =>
          task.operationCode == code && !task.needsQuantityReview);
      return jobs.isEmpty
          ? fallback
          : jobs.fold<double>(0, (sum, task) => sum + task.quantity);
    }
    void include(String code, double basis) {
      final rule = allowances[code]!;
      final norm = rules[code]!;
      final quantity = basis * norm;
      if (!quantity.isFinite || quantity <= 0) return;
      result.add(MaterialEstimate(
        name: rule.$1,
        unit: rule.$2.split('/').first,
        quantity: quantity,
        packages: (quantity / rule.$4 - 1e-9).ceil(),
        packageSize: rule.$4,
        packageLabel: code == 'primer' ? 'кан.' : code == 'screws' ? 'уп.' : 'меш.',
        note: 'Ориентировочная норма: $norm ${rule.$2}. Уточните по упаковке и толщине слоя.',
      ));
    }

    final wallPrimer = !wallScopeValid ? 0.0 :
        scheduled('wall_primer', meta.materials.wallPlaster
            ? wallTakeoff.plasterArea! : 0.0) +
        scheduled('wall_prime_finish', meta.materials.underWallpaper ? (paintWalls ?? 0.0) : volumes['wall_paint'] ?? paintWall);
    include('primer', wallPrimer +
        scheduled('ceiling_prime', meta.ceiling.finish == 'paint' ? face.areaM2 : 0.0));
    include('grout', (wallScopeValid ? (volumes['wall_tile'] ?? tileWall) : 0.0) +
        (volumes['floor_tile'] ?? floorParts.tileM2));
    include('waterproof', (wallScopeValid ? scheduled('wall_waterproof', 0) : 0.0) +
        scheduled('floor_waterproof', 0));
    if (!meta.materials.roomScreed) include('screed', scheduled('screed', 0));
    include('screws', meta.ceiling.finish == 'drywall'
        ? (volumes['ceiling_gkl'] ?? face.areaM2) : 0.0);
    return result;
  }

  /// Package rounding is deliberately performed AFTER aggregating all
  /// room demands, never by summing their individual package counts.
  static List<MaterialEstimate> _materialTakeoff(MeasureProject project, {FloorPlan? onlyFloor,
      Map<MaterialEstimate,String>? sources,Map<String,double>? norms}) {
    final lines = <MaterialEstimate>[];
    for (final floor in onlyFloor == null ? project.floors : [onlyFloor]) {
      GeometryService.syncRoomMetadata(floor);
      for (final face in GeometryService.roomFaces(floor)) {
        final meta = floor.roomMetaByKey(face.key);
        if (meta == null) continue;
        for (final item in roomMaterials(project, floor, face, meta, norms: norms)) {
          sources?[item] = '${floor.id}/${meta.id}';
          lines.add(item);
        }
      }
      final partitions = MaterialService.partitionTakeoff(floor);
      lines.add(MaterialEstimate(
          name: 'ГКЛ перегородок', unit: 'м²',
          quantity: partitions.boardAreaM2));
      lines.add(MaterialEstimate(
          name: 'Стоечный профиль перегородок', unit: 'шт.',
          quantity: partitions.studs.toDouble()));
      lines.add(MaterialEstimate(
          name: 'Направляющий профиль перегородок', unit: 'м',
          quantity: partitions.trackM));
      for (final entry in EngineeringService.routeLengths(floor).entries) {
        lines.add(MaterialEstimate(
            name: 'Труба: ${entry.key.label}', unit: 'м',
            quantity: entry.value * 1.10));
      }
    }
    return lines.where((item) =>
        item.quantity.isFinite && item.quantity > 0).toList();
  }

  /// Existing measured-consumption estimate, intentionally unchanged.
  static ProjectEstimate build(MeasureProject project, {FloorPlan? onlyFloor}) {
    final quantities = <String, double>{};
    for (final item in _materialTakeoff(project, onlyFloor: onlyFloor)) {
      final key = '${item.name}|${item.unit}';
      quantities[key] = (quantities[key] ?? 0) + item.quantity;
    }
    final lines = quantities.entries.map((entry) {
      final pivot = entry.key.lastIndexOf('|');
      return EstimateLine(
        entry.key.substring(0, pivot),
        entry.key.substring(pivot + 1),
        entry.value,
        project.unitPrices[entry.key] ?? 0,
        detail: _allowanceDetail(entry.key.substring(0, pivot)),
      );
    }).toList()..sort((a, b) => a.name.compareTo(b.name));
    return ProjectEstimate(lines, quantityIssues: quantityIssues(project, onlyFloor: onlyFloor));
  }

  /// Purchase-ready material requirements. Non-packaged items remain in
  /// measured units. Packaged items are grouped by compatible package size,
  /// summed across rooms, then rounded to whole purchasable packages.
  ///
  /// Package prices are stored under name|pack-unit|size+source-unit.
  /// Source-unit prices are used as explicitly labelled estimates only.
  static ProjectEstimate buildPurchases(MeasureProject project,{Map<String,double>? roomCosts,Map<String,double>? norms}) {
    final origin=Map<MaterialEstimate,String>.identity();
    final consumptionByRoom=<String,Map<String,double>>{};
    final groups = <String, _PurchaseGroup>{};
    for (final item in _materialTakeoff(project,sources:origin,norms:norms)) {
      final size = item.packageSize;
      final packUnit = item.packageLabel;
      final packaged = size != null && size.isFinite && size > 0 &&
          packUnit != null && packUnit.isNotEmpty;
      final groupKey = packaged
          ? '${item.name}|${item.unit}|$packUnit|${size!.toStringAsFixed(6)}'
          : '${item.name}|${item.unit}|unpackaged';
      final group = groups.putIfAbsent(groupKey, () => _PurchaseGroup(
        item.name, item.unit,
        packaged ? packUnit : null,
        packaged ? size : null,
      ));
      group.add(item.quantity);
      if(roomCosts!=null){
        final key=packaged?'${item.name}|$packUnit|${size!.toStringAsFixed(6)} ${item.unit}':'${item.name}|${item.unit}';
        final weights=consumptionByRoom[key]??=<String,double>{};
        final room=origin[item]??'';
        weights[room]=(weights[room]??0)+item.quantity;
      }
    }
    final result = <EstimateLine>[];
    for (final group in groups.values) {
      final size = group.packageSize;
      if (size == null) {
        final key = '${group.name}|${group.sourceUnit}';
        result.add(EstimateLine(group.name, group.sourceUnit,
            group.required, project.unitPrices[key] ?? 0,
            detail: ['Расход без округления (упаковка не задана)',
              _allowanceDetail(group.name)].where((s) => s.isNotEmpty).join('; ')));
        continue;
      }
      final count = (group.required / size - 1e-9).ceil();
      if (count <= 0) continue;
      final packUnit = group.packageUnit!;
      // Six fractional digits avoid collapsing valid different package sizes.
      final packKey = '${group.name}|$packUnit|'
          '${size.toStringAsFixed(6)} ${group.sourceUnit}';
      final configuredPrice = project.unitPrices[packKey];
      final sourceUnitPrice = project.unitPrices[
          '${group.name}|${group.sourceUnit}'] ?? 0;
      final derived = configuredPrice == null && sourceUnitPrice > 0;
      final price = configuredPrice ?? sourceUnitPrice * size;
      result.add(EstimateLine(
        group.name, packUnit, count.toDouble(), price,
        priceKey: packKey,
        detail: [
          'Нужно ${group.required.toStringAsFixed(2)} '
              '${group.sourceUnit}; упаковка ${size.toStringAsFixed(2)} '
              '${group.sourceUnit} / $packUnit',
          _allowanceDetail(group.name),
        ].where((s) => s.isNotEmpty).join('; '),
        derivedPrice: derived,
      ));
    }
    if(roomCosts!=null){
      for(final line in result){
        final weights=consumptionByRoom[line.key]!;
        final total=weights.values.reduce((a,b)=>a+b);
        var left=line.total;
        for(final room in weights.keys){
          final amount=room==weights.keys.last?left:line.total*weights[room]!/total;
          roomCosts[room]=(roomCosts[room]??0)+amount;
          left-=amount;
        }
      }
    }
    result.sort((a, b) {
      final name = a.name.compareTo(b.name);
      return name != 0 ? name : a.key.compareTo(b.key);
    });
    return ProjectEstimate(result, quantityIssues: quantityIssues(project));
  }
}
