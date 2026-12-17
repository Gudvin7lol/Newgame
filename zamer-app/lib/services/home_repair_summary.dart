import '../models/models.dart';
import '../models/work_board.dart';

/// Read-only home dashboard derived from the same records as Works and Budget.
class HomeRepairSummary {
  const HomeRepairSummary({
    required this.total, required this.completed, required this.awaitingAcceptance,
    required this.openIssues, required this.progress, required this.spent,
    this.active, this.next,
  });
  final int total, completed, awaitingAcceptance, openIssues;
  final double progress, spent;
  final WorkTask? active, next;

  factory HomeRepairSummary.fromProject(MeasureProject project, DateTime now) {
    final board = project.workBoard;
    final tasks = board.tasks;
    final pending = tasks.where((t) => !t.complete && !t.paused).toList()
      ..sort((a,b) {
        final date = a.start.compareTo(b.start);
        return date == 0 ? a.id.compareTo(b.id) : date;
      });
    final active = pending.where((t) => t.progress > 0).firstOrNull;
    final planned = pending.where((t) => !t.start.isAfter(now)).firstOrNull;
    return HomeRepairSummary(
      total: tasks.length,
      completed: tasks.where((t) => t.complete).length,
      awaitingAcceptance: tasks.where((t) => t.complete && !t.fullyAccepted).length,
      openIssues: board.issues.where((e) => e.open).length,
      progress: board.actualProgress.clamp(0.0, 1.0).toDouble(),
      spent: project.costEntries.fold<double>(0, (s,e) => s + e.signedAmount),
      active: active,
      next: active ?? planned ?? pending.firstOrNull,
    );
  }

  static String rubles(double value) {
    final raw = value.round().toString();
    return '${raw.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ' ')} ₽';
  }
}
