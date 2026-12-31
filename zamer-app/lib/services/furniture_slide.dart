import '../models/models.dart';
import 'space_check_service.dart';

/// Retry a blocked drag one axis at a time, keeping the last clear position
/// even if a single touch update would put the object through the wall.
void slideToWall(FloorPlan floor, PlanObject object,
    double fromX, double fromY, double toX, double toY) {
  object.xMm = fromX;
  object.yMm = fromY;
  void axis(bool horizontal) {
    final start = horizontal ? object.xMm : object.yMm;
    final delta = (horizontal ? toX : toY) - start;
    if (delta.abs() < .001) return;
    void place(double fraction) {
      final value = start + delta * fraction;
      if (horizontal) {
        object.xMm = value;
      } else {
        object.yMm = value;
      }
    }
    place(1);
    if (!SpaceCheckService.intersectsWall(floor, object)) return;
    var clear = 0.0, blocked = 1.0;
    for (var i = 0; i < 10 && (blocked - clear) * delta.abs() > .5; i++) {
      final mid = (clear + blocked) / 2;
      place(mid);
      if (SpaceCheckService.intersectsWall(floor, object)) {
        blocked = mid;
      } else {
        clear = mid;
      }
    }
    place(clear);
  }
  final xFirst = (toX - fromX).abs() >= (toY - fromY).abs();
  axis(xFirst);
  axis(!xFirst);
}
