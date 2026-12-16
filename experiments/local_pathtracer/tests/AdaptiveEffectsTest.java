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
        a.reset();
        for(int i=0;i<120;i++)a.observe(i%5==0?60:20,false);
        eq(0,a.stage());
        for(int i=0;i<120;i++)a.observe(i%5==0?60:20,true);
        check(a.stage()>0);
        a.reset();feed(a,30,30,true);a.observe(70,true);feed(a,30,100,true);eq(0,a.stage());
        a.reset();feed(a,45,36,true);eq(1,a.stage());
        for(int i=0;i<600;i++)a.observe(i%10==0?60:16,true);
        eq(1,a.stage());
        feed(a,16,1200,true);eq(0,a.stage());
        a.reset();feed(a,110,5,true);eq(2,a.stage());
        feed(a,110,40,true);eq(3,a.stage());
        eq(2,AdaptiveEffects.ao(3,3));eq(3,AdaptiveEffects.ao(2,3));
        a.reset();feed(a,1000./15.3,8,true);eq(2,a.stage());
        a.reset();feed(a,350,5,true);eq(2,a.stage());
        System.out.println("ADAPTIVE_EFFECTS_OK");
    }
}
