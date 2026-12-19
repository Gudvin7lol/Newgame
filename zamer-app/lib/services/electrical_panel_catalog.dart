import '../models/electrical_design_draft.dart';
import '../models/electrical_din_draft.dart';
import '../models/models.dart';
import 'electrical_din_layout.dart';
import 'electrical_schemes.dart';

enum PanelRole { input, breaker, rcbo, rcd }

class PanelProduct {
  const PanelProduct(this.role,this.sku,this.series,this.amps,this.ka);
  final PanelRole role;
  final String sku,series;
  final int amps;
  final double? ka; // Icn for circuit breakers only. No breaking claim for an RCCB.
  int get width => role==PanelRole.breaker ? 1 : 2;
  bool get differential => role==PanelRole.rcd || role==PanelRole.rcbo;
  String get brand => sku.startsWith('UI-') ? 'IEK' : 'Schneider';
  String get poles => role==PanelRole.rcbo ? '1P+N' : width==2 ? '2P' : '1P';
  String get mark => role==PanelRole.rcd ? '$amps А' : 'C$amps';
  String get description => [
    series,poles,mark,if(ka!=null) rating(ka,' кА'),if(differential) 'A · 30 мА',
  ].join(' · ');
}

// Limited nameplate set. IEK UNION (iek.ru) and Acti9 (se.com), indexed by
// manufacturer reference. No SKU inference outside the listed ratings.
final panelCatalog = List<PanelProduct>.unmodifiable([
  for(final a in [6,10,16,25])
    PanelProduct(PanelRole.breaker,'UI-VA20-1-${a.toString().padLeft(3,"0")}-C','ВА47-29',a,4.5),
  for(final a in [25,32,40,50,63])
    PanelProduct(PanelRole.input,'UI-VA20-2-0$a-C','ВА47-29',a,4.5),
  for(final a in [25,40,63])
    PanelProduct(PanelRole.rcd,'UI-DV21-2-0$a-030','ВД1-63',a,null),
  for(final a in [6,10,16])
    PanelProduct(PanelRole.rcbo,'UI-VD10-1-${a.toString().padLeft(3,"0")}-C-030-A-2','АВДТ 32',a,6),
  const PanelProduct(PanelRole.breaker,'A9F74110','iC60N',10,6),
  const PanelProduct(PanelRole.breaker,'A9F74116','iC60N',16,6),
  const PanelProduct(PanelRole.input,'A9F74232','iC60N',32,6),
  const PanelProduct(PanelRole.rcd,'A9R21240','iID',40,null),
  const PanelProduct(PanelRole.rcd,'A9R21263','iID',63,null),
]);

PanelProduct? productOf(String? sku) {
  for(final item in panelCatalog) {
    if(item.sku==sku) return item;
  }
  return null;
}

bool agrees(PanelProduct p, ElectricalLineManualDraft? m) {
  if(m==null) return false;
  if(p.differential && (m.rcdType!='A'||m.rcdLeakageMa!=30)) return false;
  if(p.role==PanelRole.rcd) return m.protection==ElectricalProtection.groupRcd &&
      m.rcdRatedAmps==p.amps;
  return p.role!=PanelRole.input && (p.role==PanelRole.rcbo)==(m.protection==ElectricalProtection.rcbo) &&
    m.curve=='C' && m.breakerAmps==p.amps && m.poles==p.poles && m.breakingKa==p.ka;
}

PanelProduct? railProduct(ElectricalDinLayout d,int index) {
  if(d.design.settings.phasesCount!=1) return null;
  if(index>=0) {
    final p=productOf(d.getItem(index)?.model);
    return p!=null && (p.role==PanelRole.breaker||p.role==PanelRole.rcbo) &&
      !d.stale(index) && !d.lines[index].threePhase && d.width(index)==p.width &&
      agrees(p,d.device(index)) ? p : null;
  }
  final h=d.heads[-3-index], p=productOf(h.sku);
  if(p==null || h.width!=p.width || h.amps!=p.amps) return null;
  if(h.line==null) return p.role==PanelRole.input ? p : null;
  if(p.role!=PanelRole.rcd) return null;
  for(var i=0;i<d.lines.length;i++){
    final m=d.device(i);
    if(m?.protection==ElectricalProtection.groupRcd && m?.rcdId?.trim()==h.name &&
       (!agrees(p,m)||d.lines[i].threePhase)) { return null; }
  }
  return p;
}

List<String> panelNotes(ElectricalDinLayout d) {
  final input=d.design.settings.inputBreakerAmps, fault=d.cabinet.faultKa;
  final notes=<String>[
    ...d.headIssues,
    if(!d.enoughSpare) 'Не хватает резерва. Добавь рейку или снизь процент.',
    if(input==null) 'Ввод не задан и не учтён в габаритах.',
    if(fault==null) 'Не задан максимальный ток КЗ на щите.',
    if(d.design.settings.phasesCount!=1) 'Трёхфазные аппараты показаны условно. Проверь ширину.',
  ];
  for(final i in [for(var k=0;k<d.heads.length;k++) -3-k,for(var j=0;j<d.lines.length;j++) j]){
    final h=i<0?d.heads[-3-i]:null;
    final id=h?.name??'C${i+1}';
    final p=railProduct(d,i);
    final sku=h!=null?h.sku:d.getItem(i)?.model;
    if(productOf(sku)!=null && p==null) notes.add('$id · $sku не совпадает с параметрами или шириной.');
    final ka=p?.ka??(i>=0?d.device(i)?.breakingKa:null);
    if(i>=0 && input!=null && (d.device(i)?.breakerAmps??0)>input) notes.add('$id · номинал выше ввода.');
    if(ka!=null && fault!=null && ka<fault) notes.add('$id · отключающая способность ниже тока КЗ.');
    if(h?.line!=null && input!=null && (h!.amps??0)<input) notes.add('$id · проверь защиту УЗО от перегрузки.');
  }
  return notes;
}

/// All preview changes live inside the DIN editor, including SKU assignments.
/// This editor never changes load, cable section, phase, or pinned position.
class PanelEditor {
  PanelEditor(this.d) { refresh(); }
  final ElectricalDinLayout d;
  late PanelPlan plan;
  ElectricalDinDraft get cab=>d.cabinet;
  void refresh(){
    d.design.validate();
    d.pack();
    plan=PanelPlan(FloorPlan.fromJson(d.floor.toJson())..electricalDesignDraft=d.design);
  }
  bool get single=>plan.supply.phasesCount==1;
  bool estimated(int i)=>plan.lines[i].pointIds.any((id)=>plan.result.consumers[id]?.estimated==true);
  String nextId(){
    var n=1;
    while(plan.branches.containsKey('rcd:VD$n') || cab.rcdSkus.containsKey('VD$n')) { n++; }
    return 'VD$n';
  }

  void _line(int i,Map<String,dynamic> fields) {
    final old=plan.device(i),line=plan.lines[i];
    final data=<String,dynamic>{...?old?.toJson(),...fields,'lineId':line.id,'pointIdsSnapshot':line.pointIds};
    final locks={...?old?.lockedFields}..removeAll(['breaker','protection','rcd']);
    if(data['breakerAmps']!=null) locks.add('breaker');
    if(data['rcdId']!=null) locks.add('rcd');
    if(data['protection']!=null && data['protection']!='unknown') locks.add('protection');
    data['lockedFields']=locks.toList();
    final value=ElectricalLineManualDraft.fromJson(data);
    value.validate();
    d.design.lineOverrides[line.id]=value;
  }
  void setData(int i,{double? iz,double? fault}){
    if(fault!=null && (!fault.isFinite||fault<=0)) throw const FormatException('Проверь ток КЗ.');
    if(i>=0 && !plan.stale(i)) _line(i,{'adjustedAmpacityAmps':iz});
    cab.faultKa=fault;
    refresh();
  }

  // Never extrapolate a rating from a cable label or an estimated load.
  String? block(int i,PanelProduct p,{bool strict=false}) {
    if(!single || (i>=0 && plan.lines[i].threePhase)) return 'Каталог только для 1 фазы';
    final input=plan.supply.inputBreakerAmps;
    if(p.role==PanelRole.input && (strict || d.floor.electricalDesignDraft?.settings.inputBreakerAmps!=null) &&
        input!=null && p.amps!=input) return 'На вводе задано ${rating(input," А")}';
    if(p.ka!=null && cab.faultKa!=null && p.ka!<cab.faultKa!) return 'Недостаточно кА';
    if(strict && (plan.supply.phaseVoltageV<220 || plan.supply.phaseVoltageV>240)) return 'Проверь напряжение сети';
    if(strict && input==null) return 'Укажи номинал ввода по документам';
    if(strict && cab.faultKa==null) return 'Укажи максимальный ток КЗ';
    if(p.role==PanelRole.input) return i<0?null:'Выбери ввод';
    if(i<0) return 'Выбери линию';
    if(plan.stale(i)||d.stale(i)) return 'Сбрось устаревшую привязку';
    final m=plan.device(i),ib=plan.amps(i),iz=m?.adjustedAmpacityAmps;
    if(p.role==PanelRole.rcd){
      if(m?.protection==ElectricalProtection.rcbo) return 'Сначала выбери обычный автомат';
      if(input!=null && p.amps<input) return 'Ниже номинала ввода';
      return null;
    }
    if(strict && plan.result.issues.any((issue)=>issue.subjectId==plan.lines[i].id &&
       const {'ERR_MIXED_LINE','ERR_DEDICATED_MERGED','ERR_LINE_LOAD_EXCEEDED'}.contains(issue.code))) {
      return 'Сначала проверь состав группы';
    }
    if(strict && (ib==null || ib<=0 || estimated(i))) return 'Уточни нагрузку';
    if(strict && iz==null) return 'Укажи допустимый ток кабеля';
    if(ib!=null && !estimated(i) && ib>p.amps) return 'Ниже тока нагрузки';
    if(iz!=null && p.amps>iz) return 'Выше допустимого тока кабеля';
    if(input!=null && p.amps>input) return 'Выше ввода';
    if(plan.lines[i].kind==ElectricalConsumerKind.sockets && p.amps>16) return 'Проверь номинал розеток';
    return null;
  }

  List<PanelProduct> candidates(int i,PanelRole role,String? brand){
    final list=panelCatalog.where((p)=>p.role==role && (brand==null||brand==p.brand) &&
      block(i,p,strict:true)==null).toList();
    list.sort((a,b)=>a.amps!=b.amps?a.amps.compareTo(b.amps):a.sku.compareTo(b.sku));
    return list;
  }

  /// Only fills gaps in this detached preview. Never overwrites recorded equipment.
  List<String> fillMissing({String? brand,bool differential=false}){
    final report=<String>[];
    var added=0;
    for(var i=0;i<plan.lines.length;i++){
      final m=plan.device(i),name='C${i+1}';
      if(plan.stale(i)||d.stale(i)||m?.breakerAmps!=null || m?.curve!=null ||
          m?.poles!=null || m?.breakingKa!=null || m?.locked('breaker')==true ||
          d.getItem(i)?.model.isNotEmpty==true){
        report.add('$name · сохранены ручные данные');
        continue;
      }
      final rcbo=m?.protection==ElectricalProtection.rcbo ||
        ((differential||plan.lines[i].wet) && (m==null||m.protection==ElectricalProtection.unknown));
      final role=rcbo?PanelRole.rcbo:PanelRole.breaker;
      if(rcbo && ((m?.rcdType!=null && m!.rcdType!='A') ||
        (m?.rcdLeakageMa!=null && m!.rcdLeakageMa!=30) || m?.rcdId!=null || m?.rcdRatedAmps!=null)){
        report.add('$name · проверь параметры дифзащиты');
        continue;
      }
      final possible=candidates(i,role,brand);
      if(possible.isEmpty){
        final options=panelCatalog.where((p)=>p.role==role && (brand==null||p.brand==brand));
        final reasons=options.map((p)=>block(i,p,strict:true)).whereType<String>().toSet();
        report.add('$name · ${reasons.isEmpty?"Нет моделей этой марки":reasons.join(" / ")}');
        continue;
      }
      final p=possible.first;
      choose(i,p);
      added++;
      report.add('$name · ${p.mark} · ${p.sku}');
    }
    return ['Подобрано $added из ${plan.lines.length}',...report];
  }

  void choose(int i,PanelProduct p,{String? group}){
    final reason=block(i,p);
    if(reason!=null) throw FormatException(reason);
    if(p.role==PanelRole.input){
      d.design.settings=ElectricalSupplyDraft.fromJson({...plan.supply.toJson(),'inputBreakerAmps':p.amps});
      cab.inputSku=p.sku;
    } else if(p.role==PanelRole.rcd){
      final id=group??plan.shared(i)??nextId();
      final members={i,...?plan.branches['rcd:$id']};
      for(final j in members){
        if(block(j,p)!=null) throw const FormatException('Проверь состав группы УЗО.');
      }
      for(final j in members){
        _line(j,{'protection':'groupRcd','rcdId':id,'rcdType':'A','rcdRatedAmps':p.amps,'rcdLeakageMa':30});
      }
      cab.rcdSkus[id]=p.sku;
    } else {
      final old=d.getItem(i);
      _line(i,{
        'breakerAmps':p.amps,'curve':'C','breakingKa':p.ka,'poles':p.poles,
        if(p.role==PanelRole.rcbo)...{
          'protection':'rcbo','rcdId':null,'rcdRatedAmps':null,'rcdType':'A','rcdLeakageMa':30,
        } else if(plan.device(i)?.protection==ElectricalProtection.rcbo)...{
          'protection':'unknown','rcdId':null,'rcdRatedAmps':null,'rcdType':null,'rcdLeakageMa':null,
        },
      });
      cab.items[d.lines[i].id]=DinAllocation(points:d.lines[i].pointIds,width:p.width,
        model:p.sku,row:old?.row,slot:old?.slot);
    }
    refresh();
    cab.rcdSkus.removeWhere((key,_)=>!plan.branches.containsKey('rcd:$key'));
  }
}
