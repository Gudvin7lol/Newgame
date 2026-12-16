# Electrical Lab P01

Standalone portrait test screen; no changes to main. Reuse existing project geometry through an adapter, with millimetres as canonical units. Stable wall IDs, wall side, along-wall offset and finished-floor height define wall points. Ceiling lights use room-local XY and ceiling height. Frames contain 1–5 mechanisms with configurable pitch and orientation. Undo/redo must be atomic.

## Interaction
- Compact fan: select, add, delete in first row; confirmation or undo for deletion.
- Selected point shows dimensions to wall ends directly on plan; popup shows appliance and circuit only.
- Drag snaps to correct wall face; numeric editing preserves wall attachment; ceiling points have two orthogonal dimensions.
- Pan/zoom must not move selected points accidentally. All controls usable in portrait.
- Plan and elevations derive from same point data; no duplicate state.

## Acceptance
Test furnished apartment: kitchen appliance sockets, two-post frame, ceiling light, bedside sockets, switch near door. Verify wall side, corner distances, height, save/reload, undo/redo, frame spacing, elevation consistency and portrait layout. Build a separate APK before integration. No automatic safety certification or breaker sizing in P01.
