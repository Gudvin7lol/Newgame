import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/services/electrical_mechanism_edit.dart';
import 'package:zamer_app/services/electrical_batch_edit.dart';
import 'electrical_frame_fan_p15_test.dart' show fixture,frame;

void main(){
 test('legacy JSON remains unchanged until explicit mechanism initialization',(){
   final p=frame();
   final raw=p.toJson();
   expect(raw.containsKey('mechanismRecords'),isFalse);
   final copy=ElectricalPoint.fromJson(raw);
   ElectricalMechanismEdit.initialize(copy);
   expect(copy.mechanismRecords.map((r)=>r.id),['m1','m2','m3']);
   expect(p.toJson(),raw);
   expect(ElectricalPoint.fromJson(copy.toJson()).toJson(),copy.toJson());
 });
 test('reorder preserves identity and replacement never reuses IDs',(){
   final p=frame();
   ElectricalMechanismEdit.initialize(p);
   ElectricalMechanismEdit.replace(p,1,ElectricalModuleType.switch1);
   ElectricalMechanismEdit.update(p,1,catalogId:'switch.twoWay',label:'Свет',group:'Кухня');
   final id=p.mechanismRecords[1].id;
   ElectricalMechanismEdit.move(p,1,0);
   expect(p.mechanismRecords.first.id,id);
   expect(p.mechanismRecords.first.catalogId,'switch.twoWay');
   expect(p.mechanismRecords.first.group,'Кухня');
   expect(p.modules.first,ElectricalModuleType.switch1);
   final removed=p.mechanismRecords.last.id;
   ElectricalMechanismEdit.resize(p,2);
   ElectricalMechanismEdit.resize(p,3);
   expect(p.mechanismRecords.last.id,isNot(removed));
   expect(ElectricalMechanismEdit.problem(p),isNull);
   expect(ElectricalPoint.fromJson(p.toJson()).toJson(),p.toJson());
 });
 test('copy preserves variant but not mechanism assignment, distinct owner IDs',(){
   final p=frame();
   ElectricalMechanismEdit.initialize(p);
   ElectricalMechanismEdit.update(p,0,catalogId:'socket.usb',label:'Телефон',group:'Кухня');
   final f=fixture()..electricalPoints.add(p);
   final copy=ElectricalBatchEdit.duplicate(f,{p.id},1000,(_)=>'new');
   final next=copy.electricalPoints.last;
   expect(next.id,isNot(p.id));
   expect(next.mechanismRecords.first.catalogId,'socket.usb');
   expect(next.mechanismRecords.first.group,isEmpty);
   expect(next.mechanismRecords.first.label,isEmpty);
   expect(p.mechanismRecords.first.group,'Кухня');
 });
 test('inconsistent legacy edit rejected without retargeting records',(){
   final p=frame();
   ElectricalMechanismEdit.initialize(p);
   p.modules[0]=ElectricalModuleType.switch1;
   expect(ElectricalMechanismEdit.problem(p),isNotNull);
   expect(()=>ElectricalMechanismEdit.initialize(p),throwsFormatException);
 });
}
