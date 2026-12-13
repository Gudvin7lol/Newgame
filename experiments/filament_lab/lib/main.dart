import 'package:flutter/material.dart';
import 'package:thermion_flutter/thermion_flutter.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;

void main() => runApp(const RenderLab());

class RenderLab extends StatelessWidget {
  const RenderLab({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData.dark(useMaterial3: true),
    home: const LabScreen(),
  );
}

class LabScreen extends StatefulWidget {
  const LabScreen({super.key});
  @override
  State<LabScreen> createState() => _LabScreenState();
}

class _LabScreenState extends State<LabScreen> {
  bool walk = false;
  bool loaded = false;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('ЗАМЕР / Filament Lab'),
      actions: [
        IconButton(
          tooltip: walk ? 'Обзор' : 'Свободная камера',
          icon: Icon(walk ? Icons.threesixty : Icons.directions_walk),
          onPressed: () => setState(() => walk = !walk),
        ),
      ],
    ),
    body: Column(children: [
      Expanded(
        child: ViewerWidget(
          assetPath: 'assets/room.glb',
          transformToUnitCube: false,
          initialCameraPosition: Vector3(6, 4, 7),
          background: const Color(0xff24272a),
          directLight: DirectLight.sun(),
          manipulatorType: walk ? ManipulatorType.FREE_FLIGHT : ManipulatorType.ORBIT,
          onAssetLoaded: (viewer, asset) async {
            if (mounted) setState(() => loaded = true);
          },
          initial: const Center(child: CircularProgressIndicator()),
        ),
      ),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Text(
            loaded
              ? '5 × 4 × 2,7 м • GLB • ${walk ? "Свободная камера" : "Обзор"}'
              : 'Загрузка сцены Filament…',
          ),
        ),
      ),
    ]),
  );
}
