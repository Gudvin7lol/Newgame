import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/models/work_board.dart';

void main() {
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