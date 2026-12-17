import 'package:flutter_test/flutter_test.dart';
import '../lib/scan/scan_wall_fit.dart';

void main() {
  test('finds vertical wall with noise and height coverage', () {
    final points = <DepthSample>[
      for (var x=0; x<=4000; x+=100)
        for (var y=300; y<=2300; y+=100)
          DepthSample(x.toDouble(), y.toDouble(), ((x+y)%70-35).toDouble()),
      for (var i=0; i<100; i++)
        DepthSample((i*73%4000).toDouble(), 300+(i*19%1800).toDouble(),
          500+(i*97%3000).toDouble()),
    ];
    final candidates = findWallCandidates(points);
    expect(candidates, isNotEmpty);
    final wall = candidates.first;
    expect(wall.start.z.abs(), lessThan(90));
    expect(wall.end.z.abs(), lessThan(90));
    expect(wall.start.distanceTo(wall.end), greaterThan(3200));
    expect(wall.verticalSpanMm, greaterThan(1500));
  });
  test('rejects floor and low horizontal clutter', () {
    final points = [
      for (var x=0; x<3000; x+=100)
        for (var z=0; z<3000; z+=100)
          DepthSample(x.toDouble(), 50, z.toDouble()),
      for (var x=0; x<3000; x+=100)
        DepthSample(x.toDouble(), 800, 0),
    ];
    expect(findWallCandidates(points), isEmpty);
  });
  test('empty and invalid input produce no walls', () {
    expect(findWallCandidates([]), isEmpty);
    expect(findWallCandidates([const DepthSample(double.nan, 900, 0)]), isEmpty);
  });
}
