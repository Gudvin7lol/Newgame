import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/services/electrical_batch_edit.dart';
import 'electrical_frame_fan_p15_test.dart' show fixture;
import 'electrical_lab_batch_p20_test.dart' show socket;

void main(){
 test('P20.6 distribution keeps order, height and first station',(){
   final f=fixture()..electricalPoints.addAll([
     socket('a',500,300),socket('b',900,500),socket('c',1600,700)]);
   final before=f.toJson();
   final n=ElectricalBatchEdit.distribute(f,{'c','a','b'},500);
   expect(n.electricalPoints.map((p)=>p.wallOffsetMm),[500,1000,1500]);
   expect(n.electricalPoints.map((p)=>p.heightMm),[300,500,700]);
   expect(f.toJson(),before);
 });
 test('P20.6 reject final collision and mixed wall faces atomically',(){
   final f=fixture()..electricalPoints.addAll([socket('a',500,300),socket('b',1000,300)]);
   final before=f.toJson();
   expect(()=>ElectricalBatchEdit.distribute(f,{'a','b'},50),throwsFormatException);
   expect(f.toJson(),before);
   f.electricalPoints.last.wallSide=-1;
   expect(()=>ElectricalBatchEdit.distribute(f,{'a','b'},300),throwsFormatException);
 });
 test('P20.6 copy fresh ids, no connectivity, no assigned load or group',(){
   final f=fixture()..electricalPoints.addAll([socket('a',500,300),socket('b',1000,300)]);
   f.electricalPoints.first..powerW=2000..circuit='Кухня';
   f.electricalRuns.add(ElectricalRun(id:'run',startPointId:'a',endPointId:'b'));
   final before=f.toJson();
   final n=ElectricalBatchEdit.duplicate(f,{'a','b'},1000,(i)=>'copy-$i');
   expect(n.electricalPoints.map((p)=>p.id),['a','b','copy-0','copy-1']);
   expect(n.electricalPoints.skip(2).map((p)=>p.wallOffsetMm),[1500,2000]);
   expect(n.electricalPoints.skip(2).every((p)=>p.circuit.isEmpty && p.powerW==0 && p.mounting==null && p.datumAssignment==null),isTrue);
   expect(n.electricalRuns.single.toJson(),f.electricalRuns.single.toJson());
   expect(f.toJson(),before);
   expect(()=>ElectricalBatchEdit.duplicate(f,{'a','b'},500,(i)=>'new-$i'),throwsFormatException);
   expect(()=>ElectricalBatchEdit.duplicate(f,{'a','b'},1000,(i)=>'a'),throwsFormatException);
 });
}
