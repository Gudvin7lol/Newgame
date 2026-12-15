package ru.zamer.pathtracer;

/** Spatial FSR is run after HDR composition, on display-encoded RGB.
 * The photo-render path retains its own settings and resources. */
final class GameUpscale {
    private GameUpscale(){}
    static int forProfile(int id){return id==0?1:id==1?2:0;}
    static boolean enabled(int mode,int w,int h,int outW,int outH){
        return mode>0&&mode<=2&&w>0&&h>0&&w<=outW&&h<=outH&&(w<outW||h<outH);
    }
    static long bytes(boolean input,boolean output,int w,int h,int outW,int outH){
        return (input?(long)w*h*4:0)+(output?(long)outW*outH*4:0);
    }
}
