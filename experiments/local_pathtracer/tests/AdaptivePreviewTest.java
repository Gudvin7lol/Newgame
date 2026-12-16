package ru.zamer.pathtracer;

public final class AdaptivePreviewTest {
    private static void eq(int expected,int actual){if(expected!=actual)throw new AssertionError(expected+" != "+actual);}
    private static void feed(AdaptivePreview a,double ms,int frames){for(int i=0;i<frames;i++)a.observe(ms);}
    public static void main(String[] args){
        AdaptivePreview a=new AdaptivePreview();
        eq(85,a.percent());
        feed(a,33.3,300);eq(85,a.percent());
        // A partially filled neutral window may finish before the two slow windows.
        feed(a,45,40);eq(70,a.percent());
        feed(a,45,100);eq(70,a.percent());
        feed(a,16,600);eq(100,a.percent());
        feed(a,16,600);eq(100,a.percent());
        a.reset();feed(a,50,5);a.observe(500);feed(a,50,5);eq(85,a.percent());
        a.reset();feed(a,50,100);eq(70,a.percent());
        a.resetWindow();eq(70,a.percent());
        a.reset();eq(85,a.percent());
        // 20% slow frames: mean 28 ms, but frequent 60 ms hitches.
        a.reset();
        for(int i=0;i<120;i++)a.observe(i%5==0?60:20);
        eq(70,a.percent());
        // A single isolated hitch must not force a downgrade.
        a.reset();feed(a,30,30);a.observe(70);feed(a,30,100);eq(85,a.percent());
        // Recovery still requires sustained clean frame delivery.
        a.reset();feed(a,50,100);eq(70,a.percent());
        for(int i=0;i<600;i++)a.observe(i%10==0?60:16);
        eq(70,a.percent());
        feed(a,16,600);eq(100,a.percent());
        a.reset();feed(a,110,5);eq(55,a.percent());
        feed(a,110,40);eq(45,a.percent());
        feed(a,16,1500);eq(100,a.percent());
        // P91: measured 15.3 FPS is sustained overload, not a neutral case.
        a.reset();feed(a,1000./15.3,8);eq(55,a.percent());
        a.reset();feed(a,350,5);eq(55,a.percent());
        a.resetAt(3);eq(70,a.percent());
        for(int i=0;i<100;i++)a.observe(45,true);
        eq(45,a.percent());
        feed(a,16,1500);eq(100,a.percent());
        System.out.println("ADAPTIVE_PREVIEW_OK");
    }
}
