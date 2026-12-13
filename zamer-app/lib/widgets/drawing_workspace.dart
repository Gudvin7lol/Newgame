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
  });

  final Widget controls;
  final Widget drawing;
  final Widget details;
  final bool scrollDetails;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (box.maxWidth >= 540 && box.maxWidth > box.maxHeight * 1.25) {
        return Row(
          children: [
            SizedBox(
              width: (box.maxWidth * .42).clamp(288.0, 360.0).toDouble(),
              child: SingleChildScrollView(
                key: const ValueKey('drawing-side-controls'),
                child: Column(children: [controls, details]),
              ),
            ),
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
