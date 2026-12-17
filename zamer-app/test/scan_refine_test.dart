import 'package:flutter_test/flutter_test.dart';
import '../lib/scan/scan_room.dart';
import '../lib/scan/scan_wall_fit.dart';
import '../lib/scan/scan_refine.dart';
void main(){
  const raw=[ScanPoint(25,25),ScanPoint(3970,30),ScanPoint(3975,1170),ScanPoint(25,1175)];
  final samples=<DepthSample>[
    for(var x=200;x<=3800;x+=100)for(var y=400;y<=2200;y+=300)...[
      DepthSample(x.toDouble(),y.toDouble(),((x+y)%11-5).toDouble()),
      DepthSample(x.toDouble(),y.toDouble(),1200+((x+y)%11-5).toDouble())],
    for(var z=150;z<=1050;z+=50)for(var y=400;y<=2200;y+=300)...[
      DepthSample(((z+y)%11-5).toDouble(),y.toDouble(),z.toDouble()),
      DepthSample(4000+((z+y)%11-5).toDouble(),y.toDouble(),z.toDouble())],
  ];
  test('refines corridor without altering topology',(){
    final fit=refineContour(raw,samples);
    expect(fit,isNotNull);
    expect(fit!.corners.length,4);
    expect(fit.maxShiftMm,lessThan(120));
    expect(ScanRoom(fit.corners,heightMm:2700).areaM2,closeTo(4.8,0.06));
  });
  test('rejects absent and partial observations',(){
    expect(refineContour(raw,[]),isNull);
    expect(refineContour(raw,samples.where((p)=>p.z<100).toList()),isNull);
  });
}
