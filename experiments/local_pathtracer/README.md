# ZAMER Local Path Tracer P0

Native Android proof of concept, no Flutter, Thermion, internet permission or backend. GLES 3.0 fragment shader evaluates four diffuse surface interactions per pixel, with stochastic rectangular area-light samples, shadow rays, and progressive averaging in ping-pong FP16 textures (RGBA8 tone-mapped fallback). Camera movement and lighting changes reset accumulation.

The 5 x 4 x 2.7 m room uses analytic box geometry and procedural floor colour, not the Blender furniture assets. No full PBR BRDF, textures, BVH, denoiser, 4K or Vulkan in this iteration. Render resolution 320/480/640 pixels wide, 128 samples per pixel on FP16 or 48 on the quantized fallback. The status shows the GPU renderer, accumulation, elapsed time and shader or framebuffer errors. Pause to reduce GPU load; accumulation stops at the limit.

P0 acceptance on a physical phone: open, verify room, light toggle, camera drag, progressive convergence and pause. Compare timing and FP16 availability across devices. Next: triangle meshes/GLB with BVH, rough/specular materials, denoising, then Vulkan compute and native-resolution export. The experiment is isolated from the existing Zamer app.

## P0.2 Mesh test
Three actual bundled catalog GLBs (sofa-3, table-rect, wardrobe-2) are packed during CI into metric world-space triangles, interpolated normals, diffuse base colors and a median-split threaded BVH. A deterministic 64-ray CPU comparison checks BVH traversal against brute force. Android uploads the packed data to nearest-filtered RGBA32F textures and traverses the BVH in the existing GLES shader. The GLB/BOX toggle resets accumulation for comparison. Box mode uses P0.1 geometry; table and cabinet dimensions differ between the modes. Default 640 px / 128 spp; higher resolutions remain available.
P0.2 installs separately (ru.zamer.pathtracer.mesh). The room shell remains analytic. Only diffuse base colors, no image textures, UV shading, PBR reflection or GPU BVH performance validation yet. Shader validation and successful APK compilation do not demonstrate physical-device compatibility.
