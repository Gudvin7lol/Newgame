# ZAMER Local Path Tracer P0

Native Android proof of concept, no Flutter, Thermion, internet permission or backend. GLES 3.0 fragment shader evaluates four diffuse surface interactions per pixel, with stochastic rectangular area-light samples, shadow rays, and progressive averaging in ping-pong FP16 textures (RGBA8 tone-mapped fallback). Camera movement and lighting changes reset accumulation.

The 5 x 4 x 2.7 m room uses analytic box geometry and procedural floor colour, not the Blender furniture assets. No full PBR BRDF, textures, BVH, denoiser, 4K or Vulkan in this iteration. Render resolution 320/480/640 pixels wide, 128 samples per pixel on FP16 or 48 on the quantized fallback. The status shows the GPU renderer, accumulation, elapsed time and shader or framebuffer errors. Pause to reduce GPU load; accumulation stops at the limit.

P0 acceptance on a physical phone: open, verify room, light toggle, camera drag, progressive convergence and pause. Compare timing and FP16 availability across devices. Next: triangle meshes/GLB with BVH, rough/specular materials, denoising, then Vulkan compute and native-resolution export. The experiment is isolated from the existing Zamer app.
