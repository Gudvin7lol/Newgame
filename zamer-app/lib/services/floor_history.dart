import 'dart:convert';
import '../models/models.dart';

class FloorHistory {
  final _items=<String>[];
  int index=-1,_size=0;
  int get length=>_items.length;
  String get current=>_items[index];
  void record(String snapshot){
    if(index>=0&&current==snapshot)return;
    while(_items.length>index+1){_size-=_items.removeLast().length;}
    _items.add(snapshot);_size+=snapshot.length;
    while(_items.length>101||(_size>8*1024*1024&&_items.length>2)){
      _size-=_items.removeAt(0).length;
    }
    index=length-1;
  }
  String? travel(int delta){
    final next=index+delta;
    if(next<0||next>=length)return null;
    index=next;return current;
  }
  static void checkpoint(MeasureProject project,FloorPlan floor,String snapshot,String name,{bool automatic=false}){
    final versions=project.revisions;
    final label=automatic?'Авто · $name':'Замер · $name';
    final previous=FloorPlan.fromJson(jsonDecode(snapshot) as Map<String,dynamic>);
    if(previous.id!=floor.id)throw ArgumentError('Другой этаж');
    versions.insert(0,ProjectRevision(label:label,createdAt:DateTime.now(),
      floors:[for(final f in project.floors)f.id==floor.id?previous:FloorPlan.fromJson(f.toJson())],
      workRates:Map.of(project.workRates),unitPrices:Map.of(project.unitPrices)));
    if(automatic){
      int seen=0;
      versions.removeWhere((r)=>r.label.startsWith('Авто · ')&&++seen>3);
    }
  }
}
