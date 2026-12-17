# Visual Scan S7
Opt-in capture starts after the floor reference is confirmed. No server upload.
ZIP contains JPEG in native CPU orientation, pose (camera-to-floor, metres, quaternion XYZW),
per-image intrinsics in pixels, optional raw uint16-LE axial depth in mm and uint8 confidence,
and a 4-corner TEXTURE_NORMALIZED to IMAGE_PIXELS mapping (00,10,01,11).
Raw depth timestamp can be reused by ARCore: fresh=false denotes reprojected/repeated depth.
Geometry snapshot is uncalibrated. Floor anchor updates can cause residual drift between frames.
This format is not a standard COLMAP/Nerfstudio dataset. Convert axes and intrinsics explicitly.
Keyframes are gated by movement >=12 cm or rotation >=12 degrees and >=650 ms interval;
maximum 160 frames, 120 MB uncompressed, one worker slot. No synthetic missing depth.
Use Android share sheet to export the latest archive. Older archives stay in app-private storage.
No blur scoring, reconstruction or colored point fusion in this stage. Real phone test required.
