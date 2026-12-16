package ru.zamer.pathtracer;

/** Spatial FSR is run after HDR composition, on display-encoded RGB.
 * The photo-render path retains its own settings and resources. */
final class GameUpscale {
    private GameUpscale(){}
    static int forProfile(int id){return id==0?1:id==1?2:0;}
    // P84: keep TAA and HDR; trim separate upscale passes under pressure.
    // Stage 2 retains EASU, stage 3 uses the existing single presentation pass.
    static int effective(int requested,int effectsStage){
        if(effectsStage>=3)return 0;
        if(effectsStage>=2)return Math.min(requested,1);
        return requested;
    }
    static boolean enabled(int mode,int w,int h,int outW,int outH){
        return mode>0&&mode<=2&&w>0&&h>0&&w<=outW&&h<=outH&&(w<outW||h<outH);
    }
    // RCAS accepts attenuation in stops: smaller means stronger sharpening.
    static float sharpnessStops(int w,int h,int outW,int outH,boolean moving){
        if(w<=0||h<=0||outW<=0||outH<=0)return 1.25f;
        float ratio=Math.min((float)w/outW,(float)h/outH);
        float t=Math.max(0f,Math.min(1f,(ratio-.70f)/.15f));
        // Avoid accentuating reconstruction artifacts at the lowest tier.
        return 1.15f-.30f*t+(moving?.65f:0f);
    }
    static float smoothStops(float previous,float target,float seconds){
        float dt=Math.max(0f,Math.min(.25f,seconds));
        float a=(float)(1.-Math.exp(-dt/.16));
        return previous+(target-previous)*a;
    }
    // A native-sized LDR presentation without effects is an identity pass.
    // EASU can consume its existing RGBA8 source directly.
    static boolean directInput(boolean hdr,boolean spatial,boolean auto,boolean bloom,boolean volume){
        return !hdr&&!spatial&&!auto&&!bloom&&!volume;
    }
    static long bytes(boolean input,boolean output,int w,int h,int outW,int outH){
        return (input?(long)w*h*4:0)+(output?(long)outW*outH*4:0);
    }
}
