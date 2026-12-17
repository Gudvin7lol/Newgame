import 'package:flutter_test/flutter_test.dart';
import '../lib/scan/scan_room.dart';
import '../lib/scan/scan_wall_fit.dart';
import '../lib/scan/scan_opening.dart';
import '../lib/scan/scan_calibration.dart';

void main(){
  final raw=ScanRoom(const [ScanPoint(0,0),ScanPoint(4000,0),
    ScanPoint(4000,1200),ScanPoint(0,1200)],heightMm:2700);
  test('one reference corrects horizontal geometry and preserves height',(){
    final fit=ScanCalibration.fit(raw,{0:4040});
    expect(fit.scale,closeTo(1.01,1e-8));
    expect(fit.room(raw).walls[0].lengthMm,closeTo(4040,1e-6));
    expect(fit.room(raw).heightMm,2700);
    expect(raw.walls[0].lengthMm,4000);
    expect(fit.sample(const DepthSample(1000,900,2000)).y,900);
    final o=fit.opening(const OpeningObservation(OpeningKind.door,
      DepthSample(100,0,0),DepthSample(1000,2100,0)));
    expect(o.b.x,1010);expect(o.b.y,2100);
  });
  test('conflicting references remain visible, not marked verified',(){
    final fit=ScanCalibration.fit(raw,{0:4000,1:1260});
    expect(fit.maxResidualMm,greaterThan(40));
    expect(fit.room(raw).manuallyVerified,isFalse);
  });
  test('invalid references fail and reset keeps original',(){
    expect(()=>ScanCalibration.fit(raw,{0:5000}),throwsArgumentError);
    expect(()=>ScanCalibration.fit(raw,{8:1000}),throwsArgumentError);
    expect(ScanCalibration.fit(raw,{}).scale,1);
  });
}
