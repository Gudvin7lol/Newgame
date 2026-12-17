# Zamer Scan lab

Independent Android-first capture pipeline. The default application, electrical lab and render branches remain untouched.

## S1 — metric room core
ScanRoom accepts ordered floor vertices (local x/z in mm) and height. It preserves nonrectangular footprints, rejects crossing boundaries, derives walls, area and volume, and supports horizontal calibration against a measured length. Measurement verification is explicit; geometry validation is not accuracy certification.

## S2 — AR capture
Native Kotlin ARCore optional availability and install check; camera permission, lifecycle-managed Session and preview; horizontal and vertical plane detection; enable AUTOMATIC depth only if supported. Capture user-confirmed corners using tracking-state-checked plane/depth hits; anchor observations and transform into a common local coordinate frame before finalizing. Export compact observations through a Flutter channel. On tracking loss pause capture and prevent stale hits. Depth unsupported: plane and manual workflows; AR unsupported: manual dimensions. Never fabricate depth.

## S3 — reconstruction
Confidence-filtered raw depth, bounded spatial voxel accumulation, plane fitting and wall intersection; explicit support for diagonal walls. Keep user-confirmed corners and manual measured lengths as constraints. Estimate height from floor/ceiling evidence or user entry. Distinguish observed, inferred and verified geometry.

## S4 — apartment topology
Capture adjoining rooms in a continuous session; align via shared doorway anchors and independently measured constraints. Detect drift and inconsistent shared walls; do not assume hidden wall thickness. Permit manual alignment after lost tracking. Add doors and windows with confirmed dimensions.

## S5 — integration
Versioned import payload with coordinate convention, uncertainty and provenance. Adapter into the current canonical CAD scene in a transaction, with preview and undo; no duplicate 2D and 3D geometry. Generate wall elevations from the same model. Keep existing projects untouched until user confirms import.

## S6 — device validation
Test physical room measurements against laser distance meter (multiple walls, diagonals and height). Initial acceptance target: median absolute length error <=30 mm in a single well-lit unobstructed room; report failures and errors rather than claiming accuracy. Verify tracking loss, reflective surfaces, blank walls, low light, memory and thermal behavior. A real device is required for camera/depth validation; an emulator only validates UI and replay fixtures.

Camera imagery and depth remain local by default. Camera capture and AR integration are not implemented in S1.
