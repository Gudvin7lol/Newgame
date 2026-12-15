package ru.zamer.pathtracer;
public final class AdaptiveEffectsTest {
    private static void eq(int a,int b){if(a!=b)throw new AssertionError(a+" != "+b);}
    private static void check(boolean v){if(!v)throw new AssertionError();}
    private static void feed(AdaptiveEffects a,double ms,int frames,boolean floor){for(int i=0;i<frames;i++)a.observe(ms,floor);}
    public static void main(String[] args){
        AdaptiveEffects a=new AdaptiveEffects();
        feed(a,45,300,false);eq(0,a.stage());
        a.reset();feed(a,45,36,true);eq(1,a.stage());
        feed(a,45,72,true);eq(2,a.stage());
        feed(a,45,72,true);eq(3,a.stage());
        feed(a,33.3,300,true);eq(3,a.stage());
        feed(a,16,1200,true);eq(0,a.stage());
        a.reset();feed(a,50,5,true);a.observe(500,true);feed(a,50,5,true);eq(0,a.stage());
        check(AdaptiveEffects.gi(0)&&!AdaptiveEffects.gi(1));
        check(AdaptiveEffects.ssr(1)&&!AdaptiveEffects.ssr(2));
        check(AdaptiveEffects.volume(1)&&!AdaptiveEffects.volume(2));
        eq(1,AdaptiveEffects.camera(3,3));eq(0,AdaptiveEffects.camera(3,2));
        eq(3,AdaptiveEffects.camera(2,3));eq(0,AdaptiveEffects.shadow(3,2));
        System.out.println("ADAPTIVE_EFFECTS_OK");
    }
}
