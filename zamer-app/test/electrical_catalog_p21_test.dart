import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/services/electrical_device_catalog.dart';
import 'electrical_frame_fan_p15_test.dart' show fixture;

void main(){
 test('P21.1 IDs unique, generic variants do not change legacy point enums',(){
   final ids=ElectricalDeviceCatalog.variants.map((v)=>v.id).toList();
   expect(ids.toSet().length,ids.length);
   final v=ElectricalDeviceCatalog.byId('switch.twoWay')!;
   expect(v.type,ElectricalPointType.switchPoint);
   expect(v.module,ElectricalModuleType.switch1);
   expect(v.controlChannels,1);
 });
 test('P21.1 optional variant survives floor JSON and unknown IDs remain intact',(){
   final f=fixture();
   final p=ElectricalPoint(id:'sw',type:ElectricalPointType.switchPoint,xMm:500,yMm:0);
   f.electricalPoints.add(p);
   expect(p.toJson().containsKey('deviceCatalogId'),isFalse);
   expect(ElectricalDeviceCatalog.title(p),isNull);
   p.deviceCatalogId='switch.twoWay';
   final next=FloorPlan.fromJson(f.toJson()).electricalPoints.single;
   expect(next.deviceCatalogId,'switch.twoWay');
   expect(ElectricalDeviceCatalog.title(next),'Проходной одноклавишный');
   next.modules..clear()..add(ElectricalModuleType.switch2);
   expect(ElectricalDeviceCatalog.title(next),isNull);
   next.deviceCatalogId='future.unknown';
   expect(ElectricalPoint.fromJson(next.toJson()).deviceCatalogId,'future.unknown');
 });
}
