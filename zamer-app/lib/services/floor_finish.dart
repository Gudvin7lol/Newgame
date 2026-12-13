import '../models/models.dart';
import 'material_catalog.dart';

/// Change the visual and the take-off together, only on an explicit edit.
/// Existing projects and work-board split zones are never rewritten on load.
abstract final class FloorFinish {
  static String mode(RoomMaterialSettings s) =>
      s.floorTile || s.floorMode == 'tile' ? 'tile' : s.floorMode;

  static void choose(RoomMaterialSettings s, String materialId) {
    final preset = MaterialCatalog.floorFinishes.firstWhere(
      (material) => material.id == materialId,
    );
    s.floorMaterialId = preset.id;
    setMode(s, preset.category == 'Плитка' ? 'tile' : 'laminate');
  }

  static void setMode(RoomMaterialSettings s, String value) {
    if (!const {'laminate', 'tile', 'none'}.contains(value)) {
      throw ArgumentError.value(value, 'value');
    }
    s.floorMode = value;
    s.floorTile = value == 'tile';
    if (value == 'none') return;
    final category = s.floorTile ? 'Плитка' : 'Пол';
    if (MaterialCatalog.byId(s.floorMaterialId).category != category) {
      s.floorMaterialId = s.floorTile ? 'tile-light-stone' : 'oak-natural';
    }
  }
}
