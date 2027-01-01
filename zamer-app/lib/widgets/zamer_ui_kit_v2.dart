import '../widgets/workspace_back.dart';
import '../design_system/zamer_press_effect.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../design_system/zamer_tokens.dart';

/// Native translation of ZAMER UI Kit 1.2: contextual radial dial v2.
/// The CAD model and all editing operations remain in the production screens.
/// This widget is presentation plus a typed command dispatcher, not a fake
/// second drawing surface.
abstract final class ZamerKitColors {
  static const canvas = ZamerColors.surfaceLow;
  static const bg = ZamerColors.background;
  static const panel = ZamerColors.surface;
  static const raised = ZamerColors.surfaceHighest;
  static const line = ZamerColors.outlineLight;
  static const text = ZamerColors.textPrimary;
  static const muted = ZamerColors.textMuted;
  static const peach = ZamerColors.accent;
  static const peachDim = Color(0xFFB58F68);
  static const ink = ZamerColors.accentInk;
}

class ZamerKitCommand {
  const ZamerKitCommand(this.id, this.label, this.icon, {this.enabled = true});
  final String id;
  final String label;
  final IconData icon;
  final bool enabled;
}

/// Controls only the real four domains. Object navigation has ONE category:
/// "Мебель". Kitchen, decor and sanitary models are catalog entries, not
/// separate pages/categories within the furniture window.
abstract final class ZamerKitNavigation {
  static const domains = <String>['План', 'Пол', 'Объекты', 'Электрика'];

  static List<String> categories(int domain) => switch (domain) {
    0 => const ['Стены', 'Перегородки', 'Проёмы', 'Демонтаж', 'Размеры'],
    1 => const ['Покрытия', 'Подложка', 'Плинтус'],
    2 => const ['Мебель'],
    _ => const ['Розетки', 'Выключатели', 'Свет', 'Линии', 'Щит', 'Группы'],
  };
}

/// Fixed primary slot placement is part of the accepted interaction contract.
class ZamerKitFan extends StatefulWidget {
  const ZamerKitFan({
    super.key,
    required this.contextId,
    required this.first,
    required this.second,
    required this.outer,
    required this.onCommand,
    this.selectedCommand = 'select',
    this.onHandChanged,
    this.lightCad=false,
    this.nextArc=const [],
    this.onMore,
  });

  final List<ZamerKitCommand> nextArc;
  // Retained for older callers. All layers share a single Cashmere dial.
  final bool lightCad;
  final VoidCallback? onMore;
  final String contextId;
  final ZamerKitCommand first, second;
  final List<ZamerKitCommand> outer;
  final String selectedCommand;
  final ValueChanged<bool>? onHandChanged;
  final ValueChanged<String> onCommand;

  @override
  State<ZamerKitFan> createState() => _ZamerKitFanState();
}

class _ZamerKitFanState extends State<ZamerKitFan> {
  // Keep construction canvas accessible until the dial is explicitly opened.
  bool _expanded = false, _next=false;
  bool _leftHanded = false;
  double _scroll=0;
  static const _select = ZamerKitCommand('select','Выбрать',Icons.near_me_outlined);
  @override
  void didUpdateWidget(covariant ZamerKitFan oldWidget) {
    super.didUpdateWidget(oldWidget);
    if(widget.contextId!=oldWidget.contextId || widget.outer.length!=oldWidget.outer.length){
      _scroll=0;
      _expanded=false;_next=false;
    }
  }
  void _showAll() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: ZamerKitColors.panel,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * .72),
          child: ListView(
            shrinkWrap: true,
            children: [
              if(widget.onMore!=null)ListTile(leading:const Icon(Icons.layers_outlined),
                title:const Text('Материалы и виды'),onTap:(){Navigator.pop(ctx);widget.onMore!();}),
              for (final cmd in [_select, widget.first, widget.second,
                ...widget.outer])
                ListTile(
                  key: ValueKey('fan-command-${cmd.id}'),
                  enabled: cmd.enabled,
                  leading: Icon(cmd.icon,
                    color: cmd.enabled
                      ? ZamerKitColors.peach : ZamerKitColors.muted),
                  title: Text(cmd.label),
                  trailing: !cmd.enabled
                    ? const Icon(Icons.lock_outline_rounded, size: 18)
                    : null,
                  onTap: !cmd.enabled ? null : () {
                    Navigator.pop(ctx);
                    widget.onCommand(cmd.id);
                  },
                ),
              SwitchListTile.adaptive(
                title: const Text('Для левой руки'),
                value: _leftHanded,
                onChanged: (value) {
                  setState(() => _leftHanded = value);
                  widget.onHandChanged?.call(value);
                  Navigator.pop(ctx);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
  @override
  Widget build(BuildContext context) {
    final extra=(_next?widget.nextArc:widget.outer).where((cmd)=>cmd.enabled).toList();
    final inlineMore=extra.isEmpty && widget.onMore!=null;
    if(inlineMore)extra.add(const ZamerKitCommand('views','Виды',Icons.layers_outlined));
    return BackStep(BackLevel.fan,action:_expanded?()=>setState((){
      if(_next){_next=false;}else{_expanded=false;}
      _scroll=0;
    }):null,child:TapRegion(onTapOutside:_expanded?(_)=>setState((){
      _next=false;_expanded=false;_scroll=0;
    }):null,child:TweenAnimationBuilder<double>(
      tween:Tween(begin:0.0,end:_expanded?1.0:0.0),
      duration:Duration(milliseconds:MediaQuery.disableAnimationsOf(context)?0:(_expanded?285:175)),
      curve:_expanded?Curves.easeOutCubic:Curves.easeInCubic,
      builder:(context,reveal,_){
        const side=208.0;
        final center=Offset(_leftHanded?27:side-27,side-27);
        Widget item(ZamerKitCommand cmd,double radius,double step,{bool outer=false}){
          final angle=math.pi+step*math.pi/8;
          final pos=center+Offset((_leftHanded?-1:1)*math.cos(angle),math.sin(angle))*radius;
          final active=widget.selectedCommand==cmd.id;
          return Positioned(key:ValueKey('slot-${cmd.id}'),left:pos.dx-24,top:pos.dy-24,
            child:Opacity(opacity:cmd.enabled?(outer?reveal:1.0):.35,
              child:ZPressEffect(enabled:cmd.enabled, scale:.88, haptic:false, child:GestureDetector(
                key:ValueKey(cmd.id=='select'?'fan-quick-select':'fan-item-${cmd.id}'),
                behavior:HitTestBehavior.opaque,
                onTap:!cmd.enabled?null:(){
                  setState((){_expanded=false;_next=false;_scroll=0;});
                  if(inlineMore && cmd.id=='views'){widget.onMore!();return;}
                  widget.onCommand(cmd.id);
                },
                child:AnimatedContainer(width:48,height:48,duration:const Duration(milliseconds:150),
                  decoration:BoxDecoration(shape:BoxShape.circle,
                    color:active?ZamerColors.accent.withValues(alpha:.27):Colors.transparent),
                  child:AnimatedScale(scale:active?1.07:1,duration:const Duration(milliseconds:150),child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
                    Icon(cmd.icon,size:23,color:cmd.id=='delete'?const Color(0xffff967c):
                      cmd.id=='select'?ZamerKitColors.text:const Color(0xffffc28c)),
                    FittedBox(fit:BoxFit.scaleDown,child:Text(cmd.label,maxLines:1,
                      style:const TextStyle(fontSize:9,color:Color(0xfff4ede5)))),
                  ])))))));
        }
        return FittedBox(fit:BoxFit.scaleDown,child:SizedBox(width:side,height:side,child:Stack(children:[
          Positioned.fill(child:IgnorePointer(child:Transform.flip(flipX:_leftHanded,child:CustomPaint(painter:CashmereFanArcPainter(Offset(side-27,side-27),reveal))))),
          if(reveal>.001) Positioned.fill(child:IgnorePointer(ignoring:!_expanded,child:GestureDetector(
            onPanUpdate:(d){
              final v=d.localPosition-center;
              if(v.distance<1 || extra.length<=5)return;
              final delta=(-v.dy*d.delta.dx+v.dx*d.delta.dy)/v.distance*(_leftHanded?-1:1);
              setState(()=>_scroll=(_scroll-delta/58).clamp(0,extra.length-5).toDouble());
            },
            onPanEnd:(_)=>setState(()=>_scroll=_scroll.roundToDouble()),
            child:TweenAnimationBuilder<double>(
              key:ValueKey(_next),tween:Tween(begin:0.0,end:1.0),
              duration:Duration(milliseconds:MediaQuery.disableAnimationsOf(context)?0:185),
              builder:(_,v,child)=>Opacity(opacity:v,child:Transform.scale(scale:.91+.09*v,alignment:_leftHanded?Alignment.bottomLeft:Alignment.bottomRight,child:child)),
              child:Stack(children:[
              for(int i=0;i<extra.length;i++)
                if(i-_scroll>=0 && i-_scroll<=4)
                  item(extra[i],108+40*reveal,i-_scroll,outer:true)
            ]))))),
          if(_expanded && widget.nextArc.isNotEmpty) Positioned(
            left:_leftHanded?null:0,right:_leftHanded?0:null,top:0,
            child:Material(color:ZamerKitColors.panel,elevation:3,shape:const CircleBorder(),
              child:IconButton(key:const ValueKey('fan-next-arc'),color:ZamerColors.accent,
                tooltip:_next?'Основные инструменты':'Другие инструменты',
                icon:Icon(_next?Icons.arrow_back_rounded:Icons.arrow_forward_rounded),
                onPressed:()=>setState((){_next=!_next;_scroll=0;}))))
          else if(_expanded && widget.onMore!=null && !inlineMore) Positioned(
            left:_leftHanded?null:0,right:_leftHanded?0:null,top:0,
            child:Material(color:ZamerKitColors.panel,elevation:3,shape:const CircleBorder(),
              child:IconButton(color:ZamerColors.accent,tooltip:'Материалы и виды',icon:const Icon(Icons.more_horiz),
                onPressed:(){setState(()=>_expanded=false);widget.onMore!();}))),
          item(_select,73,0),item(widget.first,73,2),item(widget.second,73,4),
          Positioned(left:center.dx-22,top:center.dy-22,child:Material(
            color:ZamerColors.accent,elevation:3,shape:const CircleBorder(),
            child:Semantics(label:_expanded?'Свернуть':'Инструменты',button:true,
            child:ZPressEffect(scale:.9, haptic:false, child:InkWell(key:ValueKey(_expanded?'fan-collapse':'fan-expand'),customBorder:const CircleBorder(),
              onLongPress:widget.onHandChanged==null && widget.nextArc.isEmpty?_showAll:(){
                setState(()=>_leftHanded=!_leftHanded);
                widget.onHandChanged?.call(_leftHanded);
              },onTap:(){
                if(extra.isEmpty && widget.onMore==null){_showAll();return;}
                setState((){_next=false;_scroll=0;_expanded=!_expanded;});
              },child:SizedBox.square(dimension:44,child:AnimatedRotation(turns:_expanded ? .25 : 0,
                duration:const Duration(milliseconds:220),
                child:Icon(_expanded?Icons.close_rounded:Icons.apps_rounded,color:ZamerKitColors.ink,size:24)))))))),
        ])));
      })));
  }
}
class CashmereFanArcPainter extends CustomPainter {
  const CashmereFanArcPainter(this.center,this.reveal);
  final Offset center;
  final double reveal;
  @override
  void paint(Canvas canvas,Size size){
    void band(double r,double alpha){
      final rect=Rect.fromCircle(center:center,radius:r);
      final path=Path()..addArc(rect,math.pi-.04,math.pi/2+.08);
      final stroke = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      canvas.drawPath(path.shift(const Offset(0, 3)), stroke
        ..strokeWidth = 54
        ..color = Colors.black.withValues(alpha: .24 * alpha)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5));
      canvas.drawPath(path, stroke
        ..maskFilter = null
        ..strokeWidth = 52
        ..color = ZamerColors.outlineLight.withValues(alpha: .91 * alpha));
      canvas.drawPath(path, stroke
        ..strokeWidth = 50
        ..shader = LinearGradient(
          begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: [
            ZamerColors.surfaceHighest.withValues(alpha: alpha),
            ZamerColors.graphite.withValues(alpha: alpha),
            ZamerColors.surfaceLow.withValues(alpha: alpha),
          ],
          stops: const [0, .48, 1],
        ).createShader(Rect.fromPoints(center - Offset(r+26,r+26), center)));
    }
    if(reveal>.001)band(108+40*reveal,reveal);
    band(73,1);
  }
  @override
  bool shouldRepaint(covariant CashmereFanArcPainter old)=>old.center!=center||old.reveal!=reveal;
}

/// The warm Cashmere surface system. Native
/// gradients, not raster screenshots, so taps remain accessible.
class ZamerKitSegment extends StatelessWidget {
  const ZamerKitSegment({
    super.key, required this.label, required this.icon,
    required this.selected, required this.onTap,
    this.stacked = false,
    this.fitLabel = false,
  });
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  /// Compact icon-over-label mode for five main Measure destinations.
  final bool stacked;
  final bool fitLabel;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, limits) {
      final compact = limits.maxWidth < 108 || fitLabel;
      final textOnly = fitLabel && (limits.maxWidth < 94 ||
          MediaQuery.textScalerOf(context).scale(11) > 12);
      return ZPressEffect(scale:.92, haptic:false, child:Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 240),
            padding: EdgeInsets.symmetric(
              horizontal: stacked || compact ? 4 : 12,
              vertical: stacked ? 4 : 7),
            constraints: BoxConstraints(minHeight: stacked ? 46 : 40),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              gradient: LinearGradient(
                begin: Alignment.topLeft, end: Alignment.bottomRight,
                colors: selected
                  ? const [Color(0xFFF7D8B0), Color(0xFFEDCEAA),
                      Color(0xFFE3C5A2), Color(0xFFD9B48C)]
                  : const [Color(0xFF65574A), Color(0xFF40362D),
                      Color(0xFF28231F), Color(0xFF44392F)],
                stops: const [0, .18, .75, 1],
              ),
              border: Border.all(color: selected
                  ? ZamerKitColors.peach : ZamerKitColors.line),
              boxShadow: selected ? [BoxShadow(
                color: ZamerKitColors.peach.withValues(alpha:.18),
                blurRadius: 18)] : null,
            ),
            child: stacked ? Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 17, color: selected
                  ? ZamerKitColors.ink : ZamerKitColors.peach),
                const SizedBox(height: 2),
                Flexible(child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(label, maxLines: 1,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: selected
                    ? ZamerKitColors.ink : ZamerKitColors.text,
                    fontSize: 10, fontWeight: selected
                      ? FontWeight.w700 : FontWeight.w600)))),
              ],
            ) : Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!textOnly) ...[
                  Icon(icon, size: compact ? 16 : 19, color: selected
                      ? ZamerKitColors.ink : ZamerKitColors.peach),
                  SizedBox(width: compact ? 3 : 7),
                ],
                Flexible(
                  child: Text(label, maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: selected
                      ? ZamerKitColors.ink : ZamerKitColors.text,
                      fontSize: fitLabel ? 11 : compact ? 10 : 12, fontWeight: selected
                        ? FontWeight.w700 : FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ),
      ));
    },
  );
}
