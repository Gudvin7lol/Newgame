import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/main_electrical_lab.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/models/electrical_network.dart';
import 'package:zamer_app/services/electrical_p36.dart';
import 'package:zamer_app/services/electrical_trace.dart';
import 'package:zamer_app/services/electrical_plan_tools.dart';
import 'package:zamer_app/models/electrical_design_draft.dart';
import 'electrical_interactive_p33_test.dart' show key,connect;
void main(){
  test('P36 independent TV and network routes on the mixed frame',(){
    final f=electricalLabFixture();
    final s=SignalPlan(f,1650,2030);
    expect(f.electricalNetwork,isNull);
    final copy=FloorPlan.fromJson(s.preview.toJson());
    final net=copy.electricalNetwork!;
    expect(net.circuits.every((c)=>c.kind==ElectricalCircuitKind.lowVoltage),isTrue);
    expect(net.cables.map((c)=>c.route3dId).toSet().length,2);
    expect(net.cables.map((c)=>c.cableSpec),unorderedEquals([PlanCables.data,PlanCables.tv]));
    expect(CableTrace(copy,'r3',signalOnly:true).cables.length,2);
    expect(CableTrace(copy,'r3',signalOnly:false).cables,isEmpty);
    expect(()=>SignalPlan(copy,2300,2100),throwsFormatException);
  });
  test('P36 master keeps excluded lights and roundtrips',(){
    final f=electricalLabFixture();
    connect(f,'l1',[key(f,'s1')]);
    connect(f,'l2',[key(f,'s2')]);
    f.electricalDesignDraft=ElectricalDesignDraft(masters:{'s3':['gl1']});
    final copy=FloorPlan.fromJson(f.toJson());
    final targets=MasterLight.targets(copy,'s3');
    expect(targets,{'gl1'});
    expect(MasterLight.toggle({'gl1','gl2'},targets),{'gl2'});
    expect(MasterLight.toggle({'gl2'},targets),{'gl1','gl2'});
    copy.electricalDesignDraft!.masters['s3']=[];
    expect(MasterLight.targets(copy,'s3'),{'gl1','gl2'});
    expect(PlanTools.remove(copy,'s3').electricalDesignDraft!.masters,isEmpty);
  });
}