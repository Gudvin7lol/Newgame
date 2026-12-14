package ru.zamer.pathtracer;

/** Dynamic resolution based on delivered frame intervals, not CPU submit duration.
 * No claims about GPU performance are inferred from this controller. */
final class AdaptivePreview {
    private int tier=2,slow,fast,cooldown,count;
    private double sum;
    int tier(){return tier;}
    int percent(){return tier==1?100:tier==2?85:70;}
    void reset(){tier=2;resetWindow();cooldown=0;}
    void resetWindow(){count=slow=fast=0;sum=0;}
    void observe(double ms){
        if(!Double.isFinite(ms)||ms<1||ms>250){resetWindow();return;}
        sum+=ms;count++;
        if(sum<500||count<5)return;
        double mean=sum/count;
        sum=0;count=0;
        if(cooldown>0){cooldown--;return;}
        if(mean>36){
            slow++;fast=0;
            if(slow>=2&&tier<3){tier++;changed();}
        }else if(mean<26){
            fast++;slow=0;
            if(fast>=4&&tier>1){tier--;changed();}
        }else{slow=fast=0;}
    }
    private void changed(){slow=fast=0;cooldown=2;}
}
