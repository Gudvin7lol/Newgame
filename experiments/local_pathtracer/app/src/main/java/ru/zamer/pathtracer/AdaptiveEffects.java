package ru.zamer.pathtracer;

/** Independent optional effects budget. Never mutates the user's requests.
 * Uses delivered frame intervals, not a purported GPU timer. */
final class AdaptiveEffects {
    private int stage=0,slow=0,fast=0,cooldown=0,count=0,late=0;
    private double sum=0;
    int stage(){return stage;}
    void reset(){stage=0;cooldown=0;resetWindow();}
    void resetWindow(){slow=fast=count=late=0;sum=0;}
    void observe(double ms,boolean resolutionExhausted){
        if(!Double.isFinite(ms)||ms<1||ms>1000){resetWindow();return;}
        sum+=Math.min(ms,100.);count++;if(ms>50)late++;
        if(sum<500||count<5)return;
        double mean=sum/count,lateFraction=(double)late/count;sum=0;count=late=0;
        if(cooldown>0){cooldown--;return;}
        if(mean>=60&&resolutionExhausted&&stage<3){
            stage=Math.min(3,stage+2);changed();
        }else if((mean>36||lateFraction>=.15)&&resolutionExhausted){
            slow++;fast=0;
            if(slow>=3&&stage<3){stage++;changed();}
        }else if(mean<25&&lateFraction<=.02){
            fast++;slow=0;
            if(fast>=6&&stage>0){stage--;changed();}
        }else{slow=fast=0;}
    }
    private void changed(){slow=fast=0;cooldown=3;}
    static boolean gi(int stage){return stage<1;}
    static boolean ssr(int stage){return stage<2;}
    static boolean volume(int stage){return stage<2;}
    static int camera(int stage,int requested){return stage>=3?requested&1:requested;}
    static int shadow(int stage,int requested){return stage>=3?0:requested;}
    static int ao(int stage,int requested){return stage>=3?2:requested;}
}
