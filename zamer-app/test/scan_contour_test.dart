import 'package:flutter_test/flutter_test.dart';
import '../lib/scan/scan_room.dart';
import '../lib/scan/scan_wall_fit.dart';
import '../lib/scan/scan_contour.dart';

WallCandidate wall(double x,double z,double X,double Z) =>
  WallCandidate(ScanPoint(x,z),ScanPoint(X,Z),100,1700);

void main() {
  final rectangle=[
    wall(-1900,-1500,1900,-1500),
    wall(2000,-1400,2000,1400),
    wall(1900,1500,-1900,1500),
    wall(-2000,1400,-2000,-1400),
  ];
  test('closes room with bounded endpoint extrapolation', () {
    final proposal=proposeContour([rectangle[2],rectangle[0],rectangle[3],rectangle[1]]);
    expect(proposal,isNotNull);
    expect(proposal!.corners.length,4);
    expect(ScanRoom(proposal.corners,heightMm:2700).areaM2,closeTo(12,0.01));
    expect(proposal.coverage,greaterThan(0.9));
  });
  test('refuses missing wall and disconnected segments', () {
    expect(proposeContour(rectangle.take(3).toList()),isNull);
    expect(proposeContour([...rectangle.take(3),wall(-2600,1400,-2600,-1400)]),isNull);
  });
  test('preserves a diagonal wall', () {
    final proposal=proposeContour([
      wall(-2000,-1500,2000,-1500),
      wall(2000,-1500,2000,500),
      wall(2000,500,1000,1500),
      wall(1000,1500,-2000,1500),
      wall(-2000,1500,-2000,-1500),
    ]);
    expect(proposal,isNotNull);
    expect(proposal!.corners.length,5);
    expect(ScanRoom(proposal.corners,heightMm:2700).areaM2,closeTo(11.5,0.01));
  });
  test('rejects closed contour unrelated to floor anchor', () {
    expect(proposeContour([
      wall(3000,3000,6000,3000), wall(6000,3000,6000,6000),
      wall(6000,6000,3000,6000), wall(3000,6000,3000,3000),
    ]),isNull);
  });
}
