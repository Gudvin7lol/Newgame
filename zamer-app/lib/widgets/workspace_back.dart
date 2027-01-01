import 'package:flutter/material.dart';

/// One system Back event consumes one step, even with multiple editors
/// retained in an IndexedStack. Inactive editors disable their own steps.
class WorkspaceBack extends StatefulWidget {
  const WorkspaceBack({super.key,required this.child,this.onExit});
  final Widget child;
  final VoidCallback? onExit;
  @override
  State<WorkspaceBack> createState()=>_WorkspaceBackState();
}

enum BackLevel { mode, layer, fullscreen, tool, selection, panel, fan }

class _WorkspaceBackState extends State<WorkspaceBack>{
  final steps=<_BackStepState>{};
  bool scheduled=false;
  void update(){
    if(scheduled)return;
    scheduled=true;
    WidgetsBinding.instance.addPostFrameCallback((_){
      scheduled=false;
      if(mounted)setState((){});
    });
  }
  void back(){
    // A failed write must be acknowledged before changing the workspace.
    final guard=widget.onExit;
    if(guard!=null){guard();return;}
    _BackStepState? top;
    for(final step in steps){
      if(step.mounted && step.widget.action!=null &&
          (top==null||step.widget.level.index>=top.widget.level.index))top=step;
    }
    top?.widget.action?.call();
  }
  @override
  Widget build(BuildContext context)=>PopScope(
    canPop:steps.isEmpty&&widget.onExit==null,
    onPopInvokedWithResult:(done,_){if(!done)back();},
    child:widget.child);
}

class BackStep extends StatefulWidget {
  const BackStep(this.level,{super.key,required this.action,required this.child});
  final BackLevel level;
  final VoidCallback? action;
  final Widget child;
  @override
  State<BackStep> createState()=>_BackStepState();
}
class _BackStepState extends State<BackStep>{
  _WorkspaceBackState? root;
  void detach(){
    final owner=root;
    if(owner!=null&&owner.steps.remove(this))owner.update();
    root=null;
  }
  @override
  void deactivate(){detach();super.deactivate();}
  @override
  Widget build(BuildContext context){
    final owner=context.findAncestorStateOfType<_WorkspaceBackState>();
    if(owner==null){
      return PopScope(canPop:widget.action==null,
        onPopInvokedWithResult:(done,_){if(!done)widget.action?.call();},child:widget.child);
    }
    if(owner!=root){detach();root=owner;}
    if(widget.action==null?owner.steps.remove(this):owner.steps.add(this))owner.update();
    return widget.child;
  }
}
