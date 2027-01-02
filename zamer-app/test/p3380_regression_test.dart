import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/models/cost_entry.dart';
import 'package:zamer_app/services/budget_service.dart';
import 'package:zamer_app/services/project_financial_report_service.dart';
import 'package:zamer_app/services/project_backup_service.dart';
import 'package:zamer_app/services/project_store.dart';
import 'package:zamer_app/services/work_generation_service.dart';
import 'package:zamer_app/services/cable_takeoff.dart';

MeasureProject sample() => MeasureProject(id:'p', name:'Объект',
  floors:[FloorPlan(id:'f', name:'Этаж')]);

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  test('delivery stays separate in totals and CSV',(){
    final p=sample();
    BudgetService.record(p,category:CostCategory.materials,amount:10000,description:'Плитка');
    final d=BudgetService.record(p,category:CostCategory.materials,amount:2000,description:'Рейс');
    p.finance['tags']={d.id:{'kind':2}};
    final report=ProjectFinancialReportService.build(MeasureProject.fromJson(p.toJson()));
    expect(report.budget.actualTotal,12000);
    expect(report.budget.actualDelivery,2000);
    expect(report.budget.actualMaterials,10000);
    expect(report.unlinkedMaterialPayments,1);
    expect(report.toCsv(),contains('Доставка'));
  });

  test('corrupt record does not roll back healthy projects',() async {
    final prior=sample();
    final live=MeasureProject(id:'q',name:'Новые данные');
    SharedPreferences.setMockInitialValues({
      'zamer_projects_v3':jsonEncode([live.toJson(),{'id':'p','floors':42}]),
      'zamer_projects_v3_backup':jsonEncode([prior.toJson()]),
    });
    final result=await ProjectStore().loadWithStatus();
    expect(result.recovered,isTrue);
    expect(result.projects.map((p)=>p.name),['Новые данные','Объект']);
  });

  test('portable ZIP stores one copy while restored attachments remain independent',() async {
    final dir=await Directory.systemTemp.createTemp('zamer-roundtrip');
    addTearDown(()=>dir.delete(recursive:true));
    final image=await File('${dir.path}/a.jpg').writeAsBytes([1,2,3]);
    var p=sample();
    p.floors.single.roomMetas.add(RoomMeta(id:'r',faceKey:'face',name:'Зал',
      photoPaths:[image.path,image.path]));
    for(var i=0;i<2;i++){
      final zip=ProjectBackupService.decodePortable(await ProjectBackupService.encodePortable(p));
      expect(zip.photos,hasLength(1));
      p=await zip.importAsCopy('copy$i',dir);
      final paths=p.floors.single.roomMetas.single.photoPaths;
      expect(paths.toSet(),hasLength(2));
      expect(await File(paths.first).readAsBytes(),[1,2,3]);
    }
  });

  test('generation rejects a changed floor with no side effects',(){
    final p=sample();
    final plan=WorkGenerationService.preview(p);
    p.floors.single.nodes.add(PlanNode(id:'n',xMm:1,yMm:1));
    expect(WorkGenerationService.apply(p.workBoard,plan),isNotNull);
    expect(p.workBoard.tasks,isEmpty);
  });

  test('unmapped 2D cable is marked for review and not purchased',(){
    final f=sample().floors.single;
    f.electricalRuns.add(ElectricalRun(id:'r',startPointId:'a',endPointId:'b'));
    final t=CableTakeoff.of(f);
    expect(t.review,isTrue);
    expect(t.meters,isEmpty);
    expect(t.unmapped,1);
  });
}
