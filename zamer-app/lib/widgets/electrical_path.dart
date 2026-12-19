import 'package:flutter/material.dart';

/// A vertical bus with parallel endpoints. Only the trunk is continuous.
class BranchRow extends StatelessWidget {
  const BranchRow({super.key,required this.title,required this.detail,required this.icon,
    required this.color,this.last=false,this.tap,this.first=false,this.leaf=false});
  final String title,detail;
  final IconData icon;
  final Color color;
  final bool first,last,leaf;
  final VoidCallback? tap;
  @override
  Widget build(BuildContext context)=>Stack(children:[
    Positioned.fill(child:CustomPaint(painter:_Bus(color,first,last,leaf))),
    Padding(padding:EdgeInsets.fromLTRB(leaf?36:24,4,0,4),
      child:Material(color:Color.alphaBlend(color.withValues(alpha:.07),const Color(0xff211f1d)),
        shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(14),
          side:BorderSide(color:color.withValues(alpha:.26))),
        child:InkWell(onTap:tap,borderRadius:BorderRadius.circular(14),child:Padding(
          padding:const EdgeInsets.symmetric(horizontal:10,vertical:10),child:Row(children:[
            Icon(icon,color:color,size:20),const SizedBox(width:9),
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(title,style:const TextStyle(fontWeight:FontWeight.w700,fontSize:14,color:Colors.white)),
              if(detail.isNotEmpty)Text(detail,style:TextStyle(fontSize:12,height:1.4,color:color)),
            ])),
            if(tap!=null)const Icon(Icons.chevron_right,size:17,color:Colors.white60),
          ])))))),
  ]);
}

class _Bus extends CustomPainter {
  const _Bus(this.color,this.first,this.last,this.leaf);
  final Color color;
  final bool first,last,leaf;
  @override
  void paint(Canvas canvas,Size size){
    final h=size.height/2;
    final pen=Paint()..color=color..strokeWidth=1.8..strokeCap=StrokeCap.round;
    canvas.drawLine(Offset(9,first?h:0),Offset(9,last?h:size.height),pen);
    canvas.drawLine(Offset(9,h),Offset(leaf?36:24,h),pen);
    canvas.drawCircle(Offset(9,h),leaf?3:5,pen);
    if(!leaf)canvas.drawCircle(Offset(9,h),2,Paint()..color=const Color(0xff271f1a));
  }
  @override
  bool shouldRepaint(_Bus old)=>old.color!=color||old.first!=first||old.last!=last||old.leaf!=leaf;
}
