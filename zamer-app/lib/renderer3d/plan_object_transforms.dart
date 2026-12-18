import 'dart:math' as math;

import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

import '../models/models.dart';
import 'scene_fingerprint.dart';
import 'zamer_scene_geometry.dart';

/// Holds only the nodes of the installed graph, never a graph under construction.
class PlanObjectTransforms {
  final _nodes = <String, Node>{};
  final _angles = <String, double>{};
  final _previous = <String, (double, double, double)>{};

  void bind(String id, Node node, double yawCorrection) {
    _nodes[id] = node;
    _angles[id] = yawCorrection;
    _previous.remove(id);
  }

  /// Use the bounds that positioned the walls. Recentring on a moved item
  /// would displace it relative to CAD when it crosses the room bounds.
  int sync(FloorPlan floor, ZamerSceneBounds bounds) {
    var changed = 0;
    for (final item in floor.planObjects) {
      if (!ZamerSceneFingerprint.movable(item)) continue;
      final node = _nodes[item.id];
      if (node == null) continue;
      final pose = (item.xMm, item.yMm, item.rotationDeg);
      if (_previous[item.id] == pose) continue;
      node.position = vm.Vector3(
        (item.xMm - bounds.centerX) / 1000,
        node.position.y,
        (item.yMm - bounds.centerY) / 1000,
      );
      node.rotation = vm.Quaternion.axisAngle(
        vm.Vector3(0, 1, 0),
        _angles[item.id]! - item.rotationDeg * math.pi / 180,
      );
      node.markBoundsDirty();
      _previous[item.id] = pose;
      changed++;
    }
    return changed;
  }
}
