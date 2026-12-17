import '../models/models.dart';
import 'electrical_device_catalog.dart';

/// Explicit Lab commands: legacy modules remain the geometry projection.
/// Reject inconsistent metadata rather than silently transferring IDs.
class ElectricalMechanismEdit {
  static bool supported(ElectricalPoint p)=>const {
    ElectricalPointType.frame,ElectricalPointType.socket,ElectricalPointType.switchPoint,
    ElectricalPointType.tvSocket,ElectricalPointType.dataSocket,
  }.contains(p.type);

  static String? problem(ElectricalPoint p){
    if(p.mechanismRecords.isEmpty)return null;
    if(p.mechanismRecords.length!=p.modules.length)return 'Состав механизмов изменился вне редактора.';
    final ids=<String>{};
    for(var i=0;i<p.modules.length;i++){
      final r=p.mechanismRecords[i];
      final n=int.tryParse(r.id.startsWith('m')?r.id.substring(1):'');
      if(n==null || n<=0 || n>p.mechanismSequence || !ids.add(r.id) || r.module!=p.modules[i]){
        return 'Идентификаторы механизмов не согласованы с рамкой.';
      }
    }
    return null;
  }

  static ElectricalMechanismRecord _new(ElectricalPoint p,ElectricalModuleType module,
      {String? catalogId})=>ElectricalMechanismRecord(id:'m${++p.mechanismSequence}',module:module,catalogId:catalogId);

  static void initialize(ElectricalPoint p){
    if(!supported(p))throw const FormatException('Устройство не имеет редактора механизмов.');
    if(p.modules.isEmpty || p.modules.length>5)throw const FormatException('В рамке должно быть от 1 до 5 мест.');
    final issue=problem(p);
    if(issue!=null)throw FormatException(issue);
    if(p.mechanismRecords.isNotEmpty)return;
    for(final module in p.modules){
      final v=ElectricalDeviceCatalog.byId(p.deviceCatalogId);
      p.mechanismRecords.add(_new(p,module,catalogId:p.modules.length==1 && v?.module==module?p.deviceCatalogId:null));
    }
  }

  static void resize(ElectricalPoint p,int count){
    if(count<1||count>5)throw const FormatException('От 1 до 5 мест.');
    initialize(p);
    while(p.modules.length<count){
      p.modules.add(ElectricalModuleType.socket220);
      p.mechanismRecords.add(_new(p,ElectricalModuleType.socket220));
    }
    while(p.modules.length>count){
      p.modules.removeLast();
      p.mechanismRecords.removeLast();
    }
  }

  static void replace(ElectricalPoint p,int index,ElectricalModuleType module){
    initialize(p);
    if(p.modules[index]==module)return;
    // A changed device is a new identity, not an implicit rewire.
    p.modules[index]=module;
    p.mechanismRecords[index]=_new(p,module);
  }

  static void move(ElectricalPoint p,int from,int to){
    initialize(p);
    if(from==to)return;
    final module=p.modules.removeAt(from);
    final record=p.mechanismRecords.removeAt(from);
    p.modules.insert(to,module);
    p.mechanismRecords.insert(to,record);
  }

  static void update(ElectricalPoint p,int index,{required String? catalogId,
      required String label,required String group}){
    initialize(p);
    final old=p.mechanismRecords[index];
    final variant=ElectricalDeviceCatalog.byId(catalogId);
    if(catalogId!=null && catalogId!=old.catalogId &&
       (variant==null||variant.module!=old.module)){
      throw const FormatException('Разновидность не соответствует механизму.');
    }
    p.mechanismRecords[index]=ElectricalMechanismRecord(id:old.id,module:old.module,
      catalogId:catalogId,label:label.trim(),group:group.trim());
  }

  /// A copy has a new owning point ID. Retain device variants, not assignments.
  static void clearAssignments(ElectricalPoint p){
    for(var i=0;i<p.mechanismRecords.length;i++){
      final r=p.mechanismRecords[i];
      p.mechanismRecords[i]=ElectricalMechanismRecord(id:r.id,module:r.module,catalogId:r.catalogId);
    }
  }
}
