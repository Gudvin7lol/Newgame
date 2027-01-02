import '../models/models.dart';
import '../models/cost_entry.dart';
import 'estimate_service.dart';

/// Missing prices must never be shown as a fully approved project budget.
class BudgetReview {
  const BudgetReview({
    required this.plannedMaterials,
    required this.plannedLabor,
    required this.actualMaterials,
    required this.actualLabor,
    required this.unpricedMaterials,
    required this.unpricedLabor,
    required this.derivedPackagePrices,
    required this.plannedPositions,
    required this.currentRoomCosts,
    this.quantityIssues = const [],
    this.suggestedPriceCount = 0,
    this.actualDelivery = 0,
    this.deliveryIds = const {},
  });

  final double plannedMaterials, plannedLabor;
  final double actualMaterials, actualLabor;
  final int unpricedMaterials, unpricedLabor, derivedPackagePrices;
  final int plannedPositions;
  final int suggestedPriceCount;
  final double actualDelivery;
  final Set<String> deliveryIds;
  /// Current priced estimate by stable floor/room ID. The empty key holds
  /// project-wide items. This is a calculation, not a stored room budget.
  final Map<String, double> currentRoomCosts;
  final List<String> quantityIssues;
  double get plannedTotal => plannedMaterials + plannedLabor;
  double get actualTotal => actualMaterials + actualLabor + actualDelivery;
  int get unpricedCount => unpricedMaterials + unpricedLabor;
  bool get completeEstimate => plannedPositions > 0 &&
      suggestedPriceCount == 0 && unpricedCount == 0 && derivedPackagePrices == 0 && quantityIssues.isEmpty;
  double? get remainingIfFullyPriced =>
      completeEstimate ? plannedTotal - actualTotal : null;
}

class BudgetService {
  static BudgetReview review(MeasureProject project) {
    final roomCosts = <String, double>{};
    // These are the same passes that return project-wide estimate lines.
    // Materials are aggregated/rounded once for the whole project, then
    // apportioned by consumption; never round separately per room.
    final labor = EstimateService.buildWork(project, roomCosts: roomCosts);
    final materials = EstimateService.buildPurchases(project,
        roomCosts: roomCosts);
    final hints = project.finance['suggestedPrices'];
    final tags = project.finance['tags'];
    final deliveries = <String>{};
    var delivery = 0.0;
    var spentMaterials = 0.0;
    var spentLabor = 0.0;
    for (final entry in project.costEntries) {
      final tag = tags is Map ? tags[entry.reversesId ?? entry.id] : null;
      if (tag is Map && tag['kind'] == 2 && entry.category == CostCategory.materials && entry.purchaseId == null) {
        deliveries.add(entry.id);
        delivery += entry.signedAmount;
      } else if (entry.category == CostCategory.materials) {
        spentMaterials += entry.signedAmount;
      } else {
        spentLabor += entry.signedAmount;
      }
    }
    return BudgetReview(
      plannedMaterials: materials.pricedTotal,
      plannedLabor: labor.pricedTotal,
      actualMaterials: spentMaterials,
      actualLabor: spentLabor,
      actualDelivery: delivery,
      deliveryIds: Set.unmodifiable(deliveries),
      suggestedPriceCount: hints is Map ? materials.lines.where(
        (line) => line.unitPrice > 0 && hints[line.key] == line.unitPrice).length : 0,
      unpricedMaterials: materials.unpricedCount,
      unpricedLabor: labor.unpricedCount,
      derivedPackagePrices: materials.derivedPriceCount,
      plannedPositions: materials.lines.length + labor.lines.length,
      currentRoomCosts: Map<String, double>.unmodifiable(roomCosts),
      quantityIssues: List.unmodifiable({...labor.quantityIssues, ...materials.quantityIssues}),
    );
  }

  static double actualForTask(MeasureProject project, String taskId) =>
      project.costEntries
          .where((entry) => entry.taskId == taskId)
          .fold<double>(0, (sum, entry) => sum + entry.signedAmount);

  static String _uniqueId(MeasureProject project, DateTime at) {
    var suffix = 0;
    final used = project.costEntries.map((item) => item.id).toSet();
    var id = 'cost-${at.microsecondsSinceEpoch}-${suffix}';
    while (used.contains(id)) {
      id = 'cost-${at.microsecondsSinceEpoch}-${++suffix}';
    }
    return id;
  }

  static CostEntry record(
    MeasureProject project, {
    required CostCategory category,
    required String description,
    required double amount,
    String? taskId,
    String? estimateKey,
    String? purchaseId,
    DateTime? at,
  }) {
    if (!amount.isFinite || amount <= 0 || amount > 1000000000000) {
      throw ArgumentError.value(amount, 'amount',
          'Сумма расхода должна быть положительной и конечной');
    }
    final title = description.trim();
    if (title.isEmpty || title.length > 240) {
      throw ArgumentError.value(description, 'description',
          'Укажите краткое описание расхода');
    }
    if (taskId != null &&
        !project.workBoard.tasks.any((task) => task.id == taskId)) {
      throw ArgumentError.value(taskId, 'taskId',
          'Связанная работа не найдена в проекте');
    }
    if (purchaseId != null) {
      if (category != CostCategory.materials) {
        throw ArgumentError.value(purchaseId, 'purchaseId',
            'К закупке можно привязать только расход на материалы');
      }
      final purchases = project.materialPurchases.where(
          (purchase) => purchase.id == purchaseId && !purchase.isReversal);
      if (purchases.length != 1 || project.materialPurchases.any(
          (purchase) => purchase.reversesId == purchaseId)) {
        throw ArgumentError.value(purchaseId, 'purchaseId',
            'Закупка не найдена или уже отменена');
      }
      if (project.costEntries.any((entry) =>
          entry.purchaseId == purchaseId && !entry.isReversal &&
          !project.costEntries.any((correction) =>
              correction.reversesId == entry.id))) {
        throw StateError('Эта закупка уже имеет активную запись оплаты');
      }
    }
    final date = at ?? DateTime.now();
    final entry = CostEntry(
      id: _uniqueId(project, date), at: date, category: category,
      description: title, amount: amount,
      taskId: taskId, estimateKey: estimateKey,
      purchaseId: purchaseId,
    );
    project.costEntries.add(entry);
    return entry;
  }

  /// Reverses an entry without deleting its historical payment fact.
  static CostEntry voidRecord(MeasureProject project, String id,
      {DateTime? at}) {
    final existing = project.costEntries.where((entry) => entry.id == id);
    if (existing.isEmpty) throw StateError('Расход не найден');
    final entry = existing.single;
    if (entry.isReversal || project.costEntries.any(
        (other) => other.reversesId == id)) {
      throw StateError('Запись уже отменена');
    }
    final date = at ?? DateTime.now();
    final correction = CostEntry(
      id: _uniqueId(project, date), at: date,
      category: entry.category, amount: entry.amount,
      description: 'Отмена: ${entry.description}',
      taskId: entry.taskId, estimateKey: entry.estimateKey,
      purchaseId: entry.purchaseId,
      reversesId: id,
    );
    project.costEntries.add(correction);
    return correction;
  }
}
