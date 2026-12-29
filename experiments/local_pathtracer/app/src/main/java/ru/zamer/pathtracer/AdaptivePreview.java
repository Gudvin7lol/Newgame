package ru.zamer.pathtracer;

/** Dynamic resolution based on delivered frame intervals, not CPU submit duration.
 * No claims about GPU performance are inferred from this controller. */
final class AdaptivePreview {
    private int tier=2,slow,fast,cooldown,count,late;
    private double sum;
    int tier(){return tier;}
    int percent(){return tier==1?100:tier==2?85:tier==3?70:tier==4?55:45;}
    void reset(){resetAt(2);}
    void resetAt(int startTier){tier=Math.max(1,Math.min(5,startTier));resetWindow();cooldown=0;}
    void resetWindow(){count=slow=fast=late=0;sum=0;}
    void observe(double ms){observe(ms,false);}
    void observe(double ms,boolean effectsExhausted){observe(ms,effectsExhausted,false);}
    void observe(double ms,boolean effectsExhausted,boolean walking){
        if(!Double.isFinite(ms)||ms<1||ms>1000){resetWindow();return;}
        sum+=Math.min(ms,100.);count++;if(ms>50)late++;
        // Shorten the measurement window only under sustained motion overload.
        if(count<5||sum<500&&!(walking&&sum>=260&&sum/count>40))return;
        double mean=sum/count,lateFraction=(double)late/count;
        sum=0;count=late=0;
        if(cooldown>0){cooldown--;return;}
        if(mean>=(walking?48:55)&&tier<5){
            // Severe sustained overload: reach a useful mobile scale quickly.
            tier=Math.min(5,tier+2);changed();
        }else if(mean>30||lateFraction>=.15){
            slow++;fast=0;
            if(slow>=(walking&&mean>40?1:2)&&(tier<3||(mean>38||effectsExhausted)&&tier<5)){tier++;changed();}
        }else if(mean<22&&lateFraction<=.02){
            fast++;slow=0;
            if(fast>=4&&tier>1){tier--;changed();}
        }else{slow=fast=0;}
    }
    private void changed(){slow=fast=0;cooldown=2;}
}
