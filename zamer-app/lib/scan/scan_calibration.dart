import 'dart:math' as math;
import 'scan_room.dart';
import 'scan_wall_fit.dart';
import 'scan_opening.dart';

/// Least-squares horizontal scale from independently measured wall lengths.
/// Keeps raw observations intact; never certifies measurement accuracy.
class ScanCalibration {
  final double scale;
  final double maxResidualMm;
  final double rmsResidualMm;
  const ScanCalibration(this.scale,this.maxResidualMm,this.rmsResidualMm);
  factory ScanCalibration.fit(ScanRoom raw,Map<int,double> references){
    if(references.isEmpty)return const ScanCalibration(1,0,0);
    final walls=raw.walls;
    var numerator=0.0,denominator=0.0;
    for(final e in references.entries){
      if(e.key<0||e.key>=walls.length||!e.value.isFinite||e.value<100){
        throw ArgumentError('Некорректный контрольный размер');
      }
      final measured=walls[e.key].lengthMm;
      numerator+=measured*e.value;
      denominator+=measured*measured;
    }
    final k=numerator/denominator;
    if(!k.isFinite||k<0.85||k>1.15){
      throw ArgumentError('Поправка более 15%. Проверьте размер или пересканируйте комнату.');
    }
    var maxError=0.0,squared=0.0;
    for(final e in references.entries){
      final error=(walls[e.key].lengthMm*k-e.value).abs();
      maxError=math.max(maxError,error);
      squared+=error*error;
    }
    return ScanCalibration(k,maxError,math.sqrt(squared/references.length));
  }
  ScanPoint point(ScanPoint p)=>ScanPoint(p.x*scale,p.z*scale);
  DepthSample sample(DepthSample p)=>DepthSample(p.x*scale,p.y,p.z*scale);
  WallCandidate wall(WallCandidate w)=>WallCandidate(point(w.start),point(w.end),w.support,w.verticalSpanMm);
  OpeningObservation opening(OpeningObservation o)=>OpeningObservation(o.kind,sample(o.a),sample(o.b));
  ScanRoom room(ScanRoom raw)=>ScanRoom(raw.corners.map(point).toList(),heightMm:raw.heightMm);
}
