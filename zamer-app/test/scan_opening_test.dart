import 'package:flutter_test/flutter_test.dart';
import '../lib/scan/scan_room.dart';
import '../lib/scan/scan_wall_fit.dart';
import '../lib/scan/scan_opening.dart';

void main(){
  final room=ScanRoom(const [ScanPoint(0,0),ScanPoint(4000,0),
    ScanPoint(4000,3000),ScanPoint(0,3000)],heightMm:2700);
  const door=OpeningObservation(OpeningKind.door,DepthSample(1200,2050,25),DepthSample(300,10,-10));
  test('door snaps to correct wall and preserves dimensions',(){
    final o=attachOpening(room,door)!;
    expect(o.wallIndex,0);expect(o.offsetMm,300);expect(o.widthMm,900);
    expect(o.bottomMm,0);expect(o.heightMm,2050);
  });
  test('window sill and width on reverse wall',(){
    final o=attachOpening(room,const OpeningObservation(OpeningKind.window,
      DepthSample(1000,900,3000),DepthSample(2500,2200,3000)))!;
    expect(o.wallIndex,2);expect(o.offsetMm,1500);expect(o.widthMm,1500);
    expect(o.bottomMm,900);expect(o.heightMm,1300);
  });
  test('rejects mismatched wall, ceiling overflow and duplicate',(){
    expect(attachOpening(room,const OpeningObservation(OpeningKind.window,
      DepthSample(300,900,0),DepthSample(4000,2000,900))),isNull);
    expect(attachOpening(room,const OpeningObservation(OpeningKind.window,
      DepthSample(300,900,0),DepthSample(1000,2900,0))),isNull);
    final fit=fitOpenings(room,[door,door]);
    expect(fit.accepted.length,1);expect(fit.rejected,1);
  });
}
