import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'design_system/zamer_master_theme.dart';
import 'models/models.dart';
import 'screens/electrical_screen.dart';

const labStorageKey = 'electrical_lab_p01_floor_v1';

FloorPlan electricalLabFixture() {
  PlanNode n(String id, double x, double y) => PlanNode(id: id, xMm: x, yMm: y);
  PlanWall w(String id, String a, String b, {List<WallOpening>? openings}) =>
      PlanWall(id: id, startNodeId: a, endNodeId: b, openings: openings);
  WallOpening door(String id, double offset) => WallOpening(
    id: id, type: OpeningType.door, widthMm: 800, heightMm: 2100,
    offsetFromStartMm: offset);
  PlanObject furniture(String id, String label, double x, double y,
      double width, double depth) => PlanObject(id: id,
      type: PlanObjectType.furniture, label: label, xMm: x, yMm: y,
      widthMm: width, depthMm: depth);
  return FloorPlan(id: 'lab-p01', name: 'Электрика Lab · P01', nodes: [
    n('a', 0, 0), n('b', 3500, 0), n('c', 6500, 0),
    n('d', 6500, 4000), n('e', 3500, 4000), n('f', 0, 4000),
  ], walls: [
    w('ab', 'a', 'b', openings: [WallOpening(id: 'window', type: OpeningType.window,
      widthMm: 1400, heightMm: 1500, sillHeightMm: 900, offsetFromStartMm: 1100)]),
    w('bc', 'b', 'c'), w('cd', 'c', 'd'), w('de', 'd', 'e'),
    w('ef', 'e', 'f', openings: [door('entry', 1800)]),
    w('fa', 'f', 'a'), w('be', 'b', 'e', openings: [door('internal', 2800)]),
  ], planObjects: [
    furniture('k1', 'Кухня', 450, 450, 600, 600),
    furniture('k2', 'Мойка', 1050, 450, 600, 600),
    furniture('k3', 'Варочная', 1650, 450, 600, 600),
    furniture('k4', 'Холодильник', 2850, 450, 600, 650),
    furniture('table', 'Стол', 1750, 2200, 1200, 750),
    furniture('bed', 'Кровать', 5000, 1700, 1600, 2000),
  ], electricalPoints: [
    ElectricalPoint(id: 'r1', type: ElectricalPointType.socket, xMm: 2300,
      yMm: 0, wallId: 'ab', wallOffsetMm: 2300, heightMm: 1100,
      label: 'Фартук кухни', circuit: 'Кухня'),
    ElectricalPoint(id: 's1', type: ElectricalPointType.switchPoint, xMm: 1500,
      yMm: 4000, wallId: 'ef', wallOffsetMm: 2000, heightMm: 900,
      label: 'Свет кухни', circuit: 'Освещение'),
    ElectricalPoint(id: 'l1', type: ElectricalPointType.ceilingLight, xMm: 1750,
      yMm: 2000, heightMm: 2700, label: 'Свет кухни', circuit: 'Освещение'),
    ElectricalPoint(id: 'l2', type: ElectricalPointType.ceilingLight, xMm: 5000,
      yMm: 2000, heightMm: 2700, label: 'Свет спальни', circuit: 'Освещение'),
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
    home: ElectricalScreen(floor: floor, onChanged: onChanged,
      requestedMode: ElectricalMode.select),
  );
}
