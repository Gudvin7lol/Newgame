import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/models/work_board.dart';

import 'package:zamer_app/services/demo_project_factory.dart';
import 'package:zamer_app/services/work_generation_service.dart';
import 'package:zamer_app/services/estimate_service.dart';

void main() {
  test('Ceiling finishes wait for dusty work across rooms and propagate to handover',(){
    final p=DemoProjectFactory.create();
    for(final room in p.floors.first.roomMetas){room.ceiling.finish='paint';}
    final batch=WorkGenerationService.preview(p,begin:DateTime(2026,12,21),includeOptional:true);
    final dusty=batch.tasks.where((t)=>const {'wall_putty','floor_tile','demolition','screed','electrical_rough'}.contains(t.operationCode));
    expect(dusty.map((t)=>t.roomId).toSet().length,greaterThan(1));
    expect(batch.tasks.any((t)=>t.operationCode=='ceiling_paint'),isTrue);
    final tasks={for(final t in batch.tasks)t.id:t};
    for(final t in batch.tasks){
      if(t.operationCode=='ceiling_paint'){
        expect(dusty.every((d)=>t.start.isAfter(d.finish)),isTrue);
      }
      for(final id in t.requiredPredecessorIds){
        expect(t.start.isAfter(tasks[id]!.finish),isTrue,reason:'${t.operationCode} after $id');
      }
      expect(t.start,t.baselineStart);
    }
    expect(p.workBoard.tasks,isEmpty);
  });
  test('Amended ceiling quantities drive labor and paint without duplicate charges',(){
    final p=DemoProjectFactory.create();
    for(final room in p.floors.first.roomMetas){room.ceiling.finish='paint';}
    final plan=WorkGenerationService.preview(p);
    for(final t in plan.tasks.where((t)=>t.operationCode=='ceiling_paint')){
      t.quantity=10;
      t.quantityOverride=true;
      p.workBoard.tasks.add(t);
    }
    final count=p.workBoard.tasks.length;
    expect(count,greaterThan(1));
    expect(EstimateService.buildWork(p).lines.singleWhere((l)=>l.name=='Покраска потолка').quantity,10*count);
    expect(EstimateService.buildPurchases(p).lines.singleWhere((l)=>l.name=='Краска потолка').quantity,2*count);
  });
  test('Room allocation matches priced labor including common work',(){
    final p=DemoProjectFactory.create();
    for(final line in EstimateService.buildWork(p).lines){p.workRates[line.key]=125.5;}
    final rooms=<String,double>{};
    final estimate=EstimateService.buildWork(p,roomCosts:rooms);
    expect(rooms.length,greaterThan(1));
    expect(rooms.values.reduce((a,b)=>a+b),closeTo(estimate.pricedTotal,.001));
  });

  test('Visible tenths close exact balances without changing measured quantities',(){
    final t=WorkTask(id:'a',title:'Стены',quantity:13.24,unit:'м²',hours:2,
      start:DateTime(2026),finish:DateTime(2026));
    expect(t.afterAdding(13.3),isNull);
    expect(t.afterAdding(double.nan),isNull);
    expect(t.afterAdding(13.2),13.24);
    t.done=4.37;
    expect(t.visibleBalance,8.8);
    t.done=t.afterAdding(8.8)!;
    expect(t.complete,isTrue);
    expect(t.progress,1);
    expect(t.quantity,13.24);
    t.quantity=13.26;
    t.done=0;
    expect(t.afterAdding(13.3),13.26);
  });
  test('Project status survives persistence and older projects remain active',(){
    final p=MeasureProject(id:'p',name:'Квартира',stage:ProjectStage.paused);
    expect(MeasureProject.fromJson(p.toJson()).stage,ProjectStage.paused);
    expect(MeasureProject.fromJson(p.toJson()..remove('stage')).stage,ProjectStage.active);
  });
}