package ru.zamer.pathtracer;
public final class RenderMemoryTest {
    private static void eq(long a,long b){if(a!=b)throw new AssertionError(a+" != "+b);}
    public static void main(String[] args){
        eq(RenderMemory.photoBytes(1920,634,true,8),19476480);
        eq(RenderMemory.photoBytes(1920,634,false,8),0);
        eq(RenderMemory.photoBytes(1920,634,true,4),9738240);
        eq(RenderMemory.sharedDepthSaving(2345,774,true,false),7260120);
        eq(RenderMemory.sharedDepthSaving(2345,774,true,true),0);
        eq(RenderMemory.sharedDepthSaving(2345,774,false,false),0);
        eq(RenderMemory.sharedDepthSaving(0,0,true,false),0);
        eq(RenderMemory.depthCopyAvoided(1920,1080,true),16588800);
        eq(RenderMemory.depthCopyAvoided(1920,1080,false),0);
        eq(RenderMemory.depthCopyAvoided(-1,1080,true),0);
        System.out.println("RENDER_MEMORY_OK");
    }
}
