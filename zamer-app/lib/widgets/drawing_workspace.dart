import 'package:flutter/material.dart';

/// Keep the measured drawing visible while changing a setting. A low,
/// wide viewport has space for a scrolling inspector beside the canvas.
class DrawingWorkspace extends StatelessWidget {
  const DrawingWorkspace({
    super.key,
    required this.controls,
    required this.drawing,
    required this.details,
    this.scrollDetails = false,
    this.focused = false,
  });

  final Widget controls;
  final Widget drawing;
  final Widget details;
  final bool scrollDetails, focused;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (box.maxWidth >= 540 && box.maxWidth > box.maxHeight * 1.25) {
        return Row(
          children: [
            TweenAnimationBuilder<double>(
              duration: Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 340),
              curve: Curves.easeInOutCubic,
              tween: Tween(end: focused ? 0.0 : 1.0),
              builder: (_,v,child) => ClipRect(child:Align(widthFactor:v,
                alignment:Alignment.centerRight,child:child)),
              child: SizedBox(
              width: (box.maxWidth * .42).clamp(288.0, 360.0).toDouble(),
              child: SingleChildScrollView(
                key: const ValueKey('drawing-side-controls'),
                child: Column(children: [controls, details]),
              ),
            )),
            Expanded(child: drawing),
          ],
        );
      }
      return Column(
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: box.maxHeight * .5),
            child: SingleChildScrollView(child: controls),
          ),
          Expanded(child: drawing),
          if (scrollDetails)
            SizedBox(
              height: (box.maxHeight * .335).clamp(0, 300).toDouble(),
              child: SingleChildScrollView(child: details),
            )
          else
            details,
        ],
      );
    },
  );
}
