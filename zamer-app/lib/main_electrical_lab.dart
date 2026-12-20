import 'dart:convert';
import 'services/electrical_photos.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'design_system/zamer_master_theme.dart';
import 'models/models.dart';
import 'screens/electrical_screen.dart';

const labStorageKey = 'electrical_lab_p01_floor_v1';

// Only enrich known synthetic fixture objects with missing catalog metadata.
// Existing authored catalog IDs, object geometry and electrical data stay intact.
const _labCatalog = <String, (String, String)>{
  'k1': ('Кухня', 'kitchen-base'),
  'k2': ('Мойка', 'kitchen-sink'),
  'k3': ('Варочная', 'kitchen-oven'),
  'k4': ('Холодильник', 'fridge'),
  'table': ('Стол', 'table-rect'),
  'sofa': ('Диван', 'sofa-3'),
  'tv': ('ТВ-тумба', 'tv-console-1600'),
  'bed': ('Кровать', 'bed-160'),
  'wardrobe': ('Шкаф', 'wardrobe-2'),
  'bath': ('Ванна', 'bath'),
  'basin': ('Раковина', 'sink'),
  'washer': ('Стиральная машина', 'washer'),
  'hall': ('Обувница', 'wardrobe-2'),
};

void enrichElectricalLabFixture(FloorPlan floor) {
  if (floor.id != 'lab-p18') return;
  for (final object in floor.planObjects) {
    final entry = _labCatalog[object.id];
    if (entry != null && object.label == entry.$1 && object.catalogId.isEmpty) {
      object.catalogId = entry.$2;
    }
  }
}

FloorPlan electricalLabFixture() {
  // Synthetic 9 x 7 m apartment; not a surveyed or approved installation.
  PlanNode n(String id, double x, double y) => PlanNode(id: id, xMm: x, yMm: y);
  WallOpening door(String id, double offset, {double width = 800}) =>
      WallOpening(id: id, type: OpeningType.door, widthMm: width,
        heightMm: 2100, offsetFromStartMm: offset);
  WallOpening window(String id, double offset, double width) =>
      WallOpening(id: id, type: OpeningType.window, widthMm: width,
        heightMm: 1500, sillHeightMm: 900, offsetFromStartMm: offset);
  PlanWall w(String id, String a, String b, {List<WallOpening>? openings}) =>
      PlanWall(id: id, startNodeId: a, endNodeId: b, openings: openings);
  PlanObject obj(String id, String label, double x, double y,
      double width, double depth, {PlanObjectType type = PlanObjectType.furniture}) =>
      PlanObject(id: id, type: type, label: label, xMm: x, yMm: y,
        widthMm: width, depthMm: depth,
        catalogId: _labCatalog[id]?.$2 ?? '');
  ElectricalPoint wallPoint(String id, ElectricalPointType type, String wall,
      double x, double y, double u, double z, int side, String label, String group,
      {List<ElectricalModuleType>? modules}) => ElectricalPoint(
        id: id, type: type, xMm: x, yMm: y, wallId: wall,
        wallOffsetMm: u, heightMm: z, wallSide: side, label: label,
        circuit: group, modules: modules);
  ElectricalPoint light(String id, double x, double y, String room) =>
      ElectricalPoint(id: id, type: ElectricalPointType.ceilingLight,
        xMm: x, yMm: y, heightMm: 2700, label: room, circuit: 'Освещение');
  return FloorPlan(id: 'lab-p18', name: 'Электрика Lab · P18',
    notes: 'Учебная квартира. Не монтажный проект.', nodes: [
      n('a',0,0), n('b',3500,0), n('c',9000,0),
      n('d',9000,3500), n('e',9000,4600), n('f',9000,7000),
      n('g',5500,7000), n('h',0,7000), n('i',0,4600),
      n('j',0,3500), n('k',3500,3500), n('m',5500,4600),
    ], walls: [
      w('ab','a','b',openings:[window('kw',1000,1400)]),
      w('bc','b','c',openings:[window('lw',1800,1800)]),
      w('cd','c','d'), w('de','d','e',openings:[door('entry',100,width:900)]),
      w('ef','e','f'), w('fg','f','g'),
      w('gh','g','h',openings:[window('bw',1700,1800)]),
      w('hi','h','i'), w('ij','i','j'), w('ja','j','a'),
      w('bk','b','k'),
      w('jk','j','k',openings:[door('kd',2100)]),
      w('kd','k','d',openings:[door('ld',3500)]),
      w('im','i','m',openings:[door('bd',3900)]),
      w('me','m','e',openings:[door('wd',700)]),
      w('mg','m','g'),
    ], planObjects: [
      obj('k1','Кухня',450,450,600,600),
      obj('k2','Мойка',1100,450,600,600),
      obj('k3','Варочная',1800,450,600,600),
      obj('k4','Холодильник',3000,450,600,650),
      obj('table','Стол',1600,2200,1200,750),
      obj('sofa','Диван',6900,2700,2200,850),
      obj('tv','ТВ-тумба',6500,450,1600,400),
      obj('bed','Кровать',1900,5800,1600,2000),
      obj('wardrobe','Шкаф',500,5700,600,1500),
      obj('bath','Ванна',8150,6450,1500,700,type:PlanObjectType.sanitary),
      obj('basin','Раковина',5950,6200,550,450,type:PlanObjectType.sanitary),
      obj('washer','Стиральная машина',8500,5100,600,600),
      obj('hall','Обувница',500,4050,600,350),
    ], electricalPoints: [
      wallPoint('r1',ElectricalPointType.frame,'ab',2850,0,2850,1100,1,
        'Фартук кухни','Кухня',modules:[ElectricalModuleType.socket220,ElectricalModuleType.socket220]),
      wallPoint('r2',ElectricalPointType.socket,'bk',3500,500,500,300,1,
        'Холодильник','Кухня'),
      wallPoint('s1',ElectricalPointType.switchPoint,'jk',1750,3500,1750,900,-1,
        'Свет кухни','Освещение'),
      wallPoint('r3',ElectricalPointType.frame,'bc',4800,0,1300,300,1,
        'Медиа','Гостиная',modules:[ElectricalModuleType.socket220,ElectricalModuleType.tv,ElectricalModuleType.data]),
      wallPoint('r4',ElectricalPointType.socket,'hi',0,6100,900,300,1,
        'У кровати','Спальня'),
      wallPoint('r5',ElectricalPointType.socket,'gh',1000,7000,4500,300,1,
        'У кровати','Спальня'),
      wallPoint('s2',ElectricalPointType.switchPoint,'im',3550,4600,3550,900,1,
        'Свет спальни','Освещение'),
      wallPoint('s3',ElectricalPointType.switchPoint,'me',5900,4600,400,900,-1,
        'Свет ванной','Освещение'),
      wallPoint('panel',ElectricalPointType.panel,'kd',8300,3500,4800,1500,1,
        'Щит прихожей','Ввод'),
      light('l1',1750,1750,'Кухня'),
      light('l2',6250,1750,'Гостиная'),
      light('l3',2750,5800,'Спальня'),
      light('l4',7250,5800,'Ванная'),
      light('l5',4500,4050,'Коридор'),
    ]);
}
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  final prefs = await SharedPreferences.getInstance();
  var floor = electricalLabFixture();
  final saved = prefs.getString(labStorageKey);
  if (saved != null) {
    try { floor = FloorPlan.fromJson(Map<String, dynamic>.from(jsonDecode(saved) as Map)); }
    catch (_) { /* Invalid lab state falls back to the fixture. */ }
  }
  enrichElectricalLabFixture(floor);
  try{await SiteArchive.recover(floor.id);}catch(_){debugPrint('Photo recovery unavailable');}
  runApp(ElectricalLabApp(floor: floor, onChanged: () async {
    await prefs.setString(labStorageKey, jsonEncode(floor.toJson()));
  }));
}

class ElectricalLabApp extends StatelessWidget {
  const ElectricalLabApp({super.key, required this.floor, required this.onChanged});
  final FloorPlan floor;
  final Future<void> Function() onChanged;
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false, title: 'Замер · Electrical Lab',
    theme: ZamerMasterTheme.dark,
    home: Scaffold(body: SafeArea(child: ElectricalScreen(
      floor: floor, onChanged: onChanged,
      requestedMode: ElectricalMode.select, labCompactUi: true))),
  );
}
