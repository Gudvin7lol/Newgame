/// Input precision in the editor is one millimetre. Hit targets and snap
/// distances are independent of this limit. Allow for trig/offset roundoff.
const double minWallMm = 1.0;
const double minAxisMm = minWallMm - 1e-6;
