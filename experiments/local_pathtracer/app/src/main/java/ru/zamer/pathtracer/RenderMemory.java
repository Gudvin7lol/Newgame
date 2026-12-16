package ru.zamer.pathtracer;

/** Nominal attachment payload estimates, not measured driver allocation. */
final class RenderMemory {
    static long photoBytes(int w,int h,boolean deferred,int bytesPerPixel){
        return deferred?2L*Math.max(0,w)*Math.max(0,h)*bytesPerPixel:0;
    }
    // Nominal read + write payload of the former D24 depth blit.
    // Tile compression, caches and driver behavior can change actual traffic.
    static long depthCopyAvoided(int w,int h,boolean taa){
        return taa?8L*Math.max(0,w)*Math.max(0,h):0;
    }
    static long sharedDepthSaving(int w,int h,boolean historyAllocated,boolean privateCurrentAllocated){
        return historyAllocated&&!privateCurrentAllocated?4L*Math.max(0,w)*Math.max(0,h):0;
    }
}
