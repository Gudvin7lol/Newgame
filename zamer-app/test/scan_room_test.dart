import 'package:flutter_test/flutter_test.dart';
import '../lib/scan/scan_room.dart';

void main() {
  const rectangle = [
    ScanPoint(0,0), ScanPoint(5000,0),
    ScanPoint(5000,4000), ScanPoint(0,4000),
  ];
  test('metric rectangle and serialization', () {
    final room = ScanRoom(rectangle, heightMm: 2700);
    expect(room.areaM2, 20);
    expect(room.perimeterMm, 18000);
    expect(room.volumeM3, closeTo(54, 1e-9));
    expect(room.walls.length, 4);
    expect(room.toJson()['units'], 'mm');
    expect(room.manuallyVerified, false);
  });
  test('calibration rescales only the horizontal footprint', () {
    final room = ScanRoom(rectangle, heightMm: 2700, manuallyVerified: true);
    final calibrated = room.calibrateWall(0, 5100);
    expect(calibrated.walls.first.lengthMm, closeTo(5100, 1e-9));
    expect(calibrated.areaM2, closeTo(20.808, 1e-9));
    expect(calibrated.heightMm, 2700);
    expect(calibrated.manuallyVerified, false);
  });
  test('concave footprint preserves geometry', () {
    final room = ScanRoom(const [
      ScanPoint(0,0), ScanPoint(4000,0), ScanPoint(4000,2000),
      ScanPoint(2000,2000), ScanPoint(2000,4000), ScanPoint(0,4000),
    ], heightMm: 2700);
    expect(room.areaM2, 12);
  });
  test('rejects crossing contour, repeated corners and invalid height', () {
    expect(() => ScanRoom([rectangle[0], rectangle[2], rectangle[1],
      rectangle[3]], heightMm: 2700), throwsArgumentError);
    expect(() => ScanRoom([rectangle[0], rectangle[0], rectangle[2]],
      heightMm: 2700), throwsArgumentError);
    expect(() => ScanRoom(rectangle, heightMm: 0), throwsArgumentError);
  });
}
