import 'dart:math' as math;
import 'dart:ui' show Size;

/// All wall overlays must use the same inset. Reserve space for the height,
/// opening chain, device tags and dimensions even on a short phone display.
double elevationScale(Size size, double lengthMm, double heightMm) {
  if (size.isEmpty || lengthMm <= 0 || heightMm <= 0) return 0;
  final horizontalMargin = math.min(49.0, size.width * .20);
  final verticalMargin = math.min(58.0, size.height * .28);
  return math.min(
    (size.width - horizontalMargin * 2) / lengthMm,
    (size.height - verticalMargin * 2) / heightMm,
  );
}
