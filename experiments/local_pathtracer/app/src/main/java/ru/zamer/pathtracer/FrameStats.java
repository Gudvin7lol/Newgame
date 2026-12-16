package ru.zamer.pathtracer;

import java.util.Arrays;
import java.util.Locale;

/** Delivered frame intervals, not GPU duration. Rolling window of 120 frames. */
final class FrameStats {
    private final double[] ms=new double[120];
    private int count,next;
    void reset(){count=next=0;}
    void add(double value){
        if(!Double.isFinite(value)||value<1||value>1000){reset();return;}
        ms[next]=value;next=(next+1)%ms.length;count=Math.min(count+1,ms.length);
    }
    double fps(){
        if(count==0)return Double.NaN;
        double sum=0;for(int i=0;i<count;i++)sum+=ms[i];
        return 1000.*count/sum;
    }
    double percentile(double p){
        if(count==0)return Double.NaN;
        double[] a=Arrays.copyOf(ms,count);Arrays.sort(a);
        return a[Math.max(0,Math.min(count-1,(int)Math.ceil(p*count)-1))];
    }
    double slowFraction(){
        if(count==0)return Double.NaN;
        int slow=0;for(int i=0;i<count;i++)if(ms[i]>50)slow++;
        return (double)slow/count;
    }
    String label(){
        if(count<5)return " · FRAME n/a";
        return String.format(Locale.US," · FRAME p50 %.1f / p95 %.1f ms · >50ms %.0f%% · n=%d",percentile(.5),percentile(.95),100*slowFraction(),count);
    }
}
