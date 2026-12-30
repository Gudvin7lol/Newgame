import 'package:flutter/material.dart';

import '../models/models.dart';
import '../models/work_board.dart';
import '../services/plan_viewport_link.dart';
import 'plan_editor_master_v4_screen.dart';
import 'measure_plan_tool.dart';

class PlanEditorProductionScreen extends StatelessWidget {
  const PlanEditorProductionScreen({
    super.key,
    required this.floor,
    this.projectFloors,
    this.projectWorkBoard,
    required this.onChanged,
    this.planTool = MeasurePlanTool.overview,
    this.preferredOpeningType,
    this.onSelectionChanged,
    this.propertyRequests,
    this.onEditObject,
    this.nativeKitV2 = false,
    this.sharedViewport,
    this.livePlan,
    this.onLivePlanChanged,
    this.viewportActive = true,
    required this.onOpenObjects,
    required this.onOpenReview,
    required this.onOpenPlanGeometry,
    this.onOpen3D,
    this.onOpenFloors,
    this.onOpenSettings,
    this.onOpenMaterials,
    this.onUndo,
    this.onRedo,
    this.canUndo = false,
    this.canRedo = false,
  });

  final FloorPlan floor;
  final List<FloorPlan>? projectFloors;
  final WorkBoard? projectWorkBoard;
  final Future<void> Function() onChanged;
  final MeasurePlanTool planTool;
  final OpeningType? preferredOpeningType;
  final ValueChanged<String?>? onSelectionChanged;
  final ValueNotifier<int>? propertyRequests;
  final ValueChanged<String>? onEditObject;
  final bool nativeKitV2;
  final ValueNotifier<PlanViewportSnapshot?>? sharedViewport;
  final bool viewportActive;
  final bool? livePlan;
  final ValueChanged<bool>? onLivePlanChanged;
  final VoidCallback onOpenObjects;
  final VoidCallback onOpenReview;
  final VoidCallback onOpenPlanGeometry;
  final VoidCallback? onOpen3D;
  final VoidCallback? onOpenFloors;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onOpenMaterials;
  final VoidCallback? onUndo;
  final VoidCallback? onRedo;
  final bool canUndo;
  final bool canRedo;

  @override
  Widget build(BuildContext context) {
    return PlanEditorMasterV4Screen(
      floor: floor,
      projectFloors: projectFloors,
      projectWorkBoard: projectWorkBoard,
      onChanged: onChanged,
      planTool: planTool,
      preferredOpeningType: preferredOpeningType,
      onSelectionChanged: onSelectionChanged,
      propertyRequests: propertyRequests, onEditObject: onEditObject,
      nativeKitV2: nativeKitV2,
      sharedViewport: sharedViewport,
      livePlan: livePlan,
      onLivePlanChanged: onLivePlanChanged,
      viewportActive: viewportActive,
      onOpenObjects: onOpenObjects,
      onOpenReview: onOpenReview,
      onOpenGeometry: onOpenPlanGeometry,
      onOpen3D: onOpen3D ?? onOpenPlanGeometry,
      onOpenFloors: onOpenFloors ?? onOpenPlanGeometry,
      onOpenSettings: onOpenSettings ?? onOpenPlanGeometry,
      onOpenMaterials: onOpenMaterials ?? onOpenPlanGeometry,
      onUndo: onUndo,
      onRedo: onRedo,
      canUndo: canUndo,
      canRedo: canRedo,
    );
  }
}
