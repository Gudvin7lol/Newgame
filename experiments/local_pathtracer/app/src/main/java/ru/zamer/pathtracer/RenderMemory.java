package ru.zamer.pathtracer;

/** Nominal attachment payload estimates, not measured driver allocation. */
final class RenderMemory {
    static long photoBytes(int w,int h,boolean deferred,int bytesPerPixel){
        return deferred?2L*Math.max(0,w)*Math.max(0,h)*bytesPerPixel:0;
    }
    static long sharedDepthSaving(int w,int h,boolean historyAllocated,boolean privateCurrentAllocated){
        return historyAllocated&&!privateCurrentAllocated?4L*Math.max(0,w)*Math.max(0,h):0;
    }
}
