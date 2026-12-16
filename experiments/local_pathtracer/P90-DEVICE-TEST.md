# P90 device verification

Baseline reported by user: P80, 8–10 FPS (profile and internal resolution not recorded). Target: sustained 30 FPS, stretch 60 FPS. This is a target, not a measured result.

## Repeatable comparison
- Same device, orientation, room, lighting, battery/power mode; compare P80 and P90 at the same fixed profile and internal resolution where possible.
- Start P90 in Realtime / Balance. Let auto resolution and effects settle for 20 seconds; record internal resolution and FX stage.
- Record diagnostics after 15 seconds of stationary view, then during the same 15-second walk and camera turn, then after stopping.
- Repeat Fast and Maximum. Keep the photo mode separate (samples per second, not realtime FPS).
- Tap the status line and Copy. Preserve GPU model, FPS, resolution, FX stage, frame p50/p95, >50 ms ratio, GPU ms and stage samples.
- Repeat mixed lighting, then switch between profiles and photo mode; look for missing shadows, corrupted depth history, reflection seams or ghosting.
- If GPU queries are unavailable, use delivered frame stats; do not treat CPU submit time as GPU time.
- Compare images at identical viewpoints. The adaptive modes can reduce screen effects, light quadrature, resolution and reflection blending. Maximum retains the full requested quality path.
- CI tests cover reference math, scheduling and APK integrity; they do not prove physical-device frame rate or visual correctness.

## P81–P90
P81 adaptive resolution and effects; P82 shader work; P83 direct light budget; P84 output passes; P85 depth ownership exchange; P86 rough reflection blend; P87 camera geometry culling; P88 stationary camera effects; P89 sampled GPU timings; P90 rolling frame stats and copied diagnostics.
