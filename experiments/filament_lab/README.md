# Zamer Filament Lab P0

Independent Android ARM64 test application. Does not replace the shipping renderer.
Thermion 0.8.0 / Filament, existing catalog GLB meshes, 5 x 4 x 2.7 m cutaway room.
No global illumination, HDR environment, wood grain textures, runtime editing or 4K capture yet.

CI generates the scene, analyzes the Dart code, and builds a separately installable APK.
The native engine has to be tested on a physical Android device; build success alone is not rendering validation.

Acceptance before integration: compare identical GLB assets and lighting in both engines, test orbit and free camera, verify metric dimensions, collect frame timing, memory, thermal stability, and capture real 4K output. Do not merge until compatibility and device results are known.
