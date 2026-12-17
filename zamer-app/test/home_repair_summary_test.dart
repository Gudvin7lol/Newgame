import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/models/work_board.dart';
import 'package:zamer_app/models/cost_entry.dart';
import 'package:zamer_app/services/home_repair_summary.dart';

void main() {
  final today = DateTime(2026, 12, 17);
  WorkTask task(String id, double done, double accepted, double hours, {bool paused = false}) =>
      WorkTask(id: id, title: id, start: today, finish: today,
        quantity: 10, unit: 'м²', hours: hours, done: done,
        accepted: accepted, paused: paused);

  test('empty dashboard has no invented progress, money or tasks', () {
    final project = MeasureProject(id: 'p', name: 'Квартира');
    final summary = HomeRepairSummary.fromProject(project, today);
    expect(summary.total, 0);
    expect(summary.progress, 0);
    expect(summary.spent, 0);
    expect(summary.next, isNull);
  });

  test('dashboard matches weighted progress, acceptance, issues and net payments', () {
    final project = MeasureProject(id: 'p', name: 'Квартира',
      workBoard: WorkBoard(tasks: [
        task('complete', 10, 0, 20),
        task('active', 5, 0, 10),
        task('paused', 0, 0, 10, paused: true),
      ], issues: [WorkIssue(id: 'i', title: 'Проверить', createdAt: today)]),
      costEntries: [
        CostEntry(id: 'a', at: today, category: CostCategory.materials, description: 'Покупка', amount: 15000),
        CostEntry(id: 'b', at: today, category: CostCategory.materials, description: 'Возврат', amount: 5000, reversesId: 'a'),
      ]);
    final summary = HomeRepairSummary.fromProject(project, today);
    expect(summary.progress, closeTo(.625, .00001));
    expect(summary.completed, 1);
    expect(summary.awaitingAcceptance, 1);
    expect(summary.openIssues, 1);
    expect(summary.spent, 10000);
    expect(summary.active?.id, 'active');
    expect(summary.next?.id, 'active');
    expect(HomeRepairSummary.rubles(286400), '286 400 ₽');
    project.workBoard.tasks.first.accepted = 10;
    expect(HomeRepairSummary.fromProject(project, today).awaitingAcceptance, 0);
  });
}
