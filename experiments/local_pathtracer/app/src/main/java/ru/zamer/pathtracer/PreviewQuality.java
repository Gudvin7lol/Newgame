package ru.zamer.pathtracer;

/** Fixed quality tiers and static-view subpixel sampling. */
final class PreviewQuality {
    private PreviewQuality(){}
    static int dimension(int size,int mode){
        int percent=mode==2?85:mode==3?70:mode==4?55:mode==5?45:100;
        return Math.max(1,(int)Math.round(size*percent/100.0));
    }
    static float jitter(int phase,int base){
        int i=(phase%8)+1;
        float f=1f,r=0f;
        while(i>0){f/=base;r+=f*(i%base);i/=base;}
        return r-.5f;
    }
    static float currentWeight(int previous){
        return 1f/(Math.min(7,Math.max(0,previous))+1);
    }
}
