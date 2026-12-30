import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Shared tactile/visual press feedback for ZAMER controls.
///
/// Uses pointer events instead of a gesture recognizer, so it can safely wrap
/// Material/InkWell controls without stealing their tap gesture.
class ZPressEffect extends StatefulWidget {
  const ZPressEffect({
    super.key,
    required this.child,
    this.enabled = true,
    this.scale = .95,
    this.opacity = .90,
    this.haptic = true,
  });

  final Widget child;
  final bool enabled;
  final double scale;
  final double opacity;
  final bool haptic;

  @override
  State<ZPressEffect> createState() => _ZPressEffectState();
}

class _ZPressEffectState extends State<ZPressEffect> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if ((value && !widget.enabled) || _pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final pressed = widget.enabled && _pressed && !MediaQuery.disableAnimationsOf(context);
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) {
        if (!widget.enabled) return;
        _setPressed(true);
        if (widget.haptic) HapticFeedback.selectionClick();
      },
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: pressed ? widget.scale : 1,
        duration: Duration(milliseconds: pressed ? 85 : 165),
        curve: Curves.easeOutCubic,
        child: AnimatedOpacity(
          opacity: pressed ? widget.opacity : 1,
          duration: Duration(milliseconds: pressed ? 85 : 165),
          curve: Curves.easeOutCubic,
          child: widget.child,
        ),
      ),
    );
  }
}

/// Keep one live editor, camera and gesture tree during tab changes.
class WorkspaceMotion extends StatefulWidget {
  const WorkspaceMotion({super.key, required this.index, required this.child});
  final int index;
  final Widget child;
  @override
  State<WorkspaceMotion> createState() => _WorkspaceMotionState();
}

class _WorkspaceMotionState extends State<WorkspaceMotion> with SingleTickerProviderStateMixin {
  late final _slide = AnimationController(vsync: this, value: 1,
      duration: const Duration(milliseconds: 245));
  double _direction = 1;

  @override
  void didUpdateWidget(WorkspaceMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index == oldWidget.index) return;
    _direction = widget.index > oldWidget.index ? 1 : -1;
    _slide.forward(from: 0);
  }

  @override
  void dispose() {
    _slide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipRect(child: AnimatedBuilder(
    animation: _slide, child: widget.child,
    builder: (context, child) {
      final remaining = MediaQuery.disableAnimationsOf(context)
          ? 0.0 : 1 - Curves.easeOutCubic.transform(_slide.value);
      return Transform.translate(offset: Offset(_direction * 22 * remaining, 0),
        child: Opacity(opacity: 1 - .38 * remaining, child: child));
    },
  ));
}
