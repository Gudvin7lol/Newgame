package ru.zamer.pathtracer;

import java.util.Arrays;
import java.util.Locale;

/** P89: one elapsed-time query at a time; rotate through stages every fourth
 * realtime frame. Never nest with the full-frame timer, never wait on GPU. */
final class GpuStageProfiler {
    private static final String[] NAMES={"SHADOW","AO","PBR","SSR/GI","VOL","TAA","CAM/OUT"};
    private final GpuFrameTimer timer=new GpuFrameTimer();
    private final double[] ms=new double[NAMES.length];
    private final long[] times=new long[NAMES.length];
    private int frame,next,selected=-1,inFlight=-1;
    private boolean open;
    void init(){
        timer.init();Arrays.fill(ms,Double.NaN);Arrays.fill(times,0);
        frame=next=0;selected=inFlight=-1;open=false;
    }
    void invalidate(){
        Arrays.fill(ms,Double.NaN);Arrays.fill(times,0);inFlight=-1;next=0;
    }
    boolean beginFrame(){
        timer.poll();
        if(inFlight>=0&&timer.ready()){
            ms[inFlight]=timer.milliseconds();times[inFlight]=System.nanoTime();inFlight=-1;
        }
        selected=-1;open=false;
        if(!timer.supported())return false;
        if((frame++&3)!=0||!timer.ready())return false;
        selected=next;next=(next+1)%NAMES.length;
        return true;
    }
    void phase(int index){
        if(open){timer.end();open=false;}
        if(index==selected&&timer.ready()){
            timer.begin();open=true;inFlight=index;
        }
    }
    void endFrame(){
        if(open){timer.end();open=false;}
        selected=-1;
    }
    String label(){
        if(!timer.supported())return " · STAGES GPU n/a";
        long now=System.nanoTime();StringBuilder s=new StringBuilder(" · GPU STAGES sampled");
        for(int i=0;i<NAMES.length;i++){
            s.append(" ").append(NAMES[i]).append("=");
            if(Double.isFinite(ms[i])&&now-times[i]<8_000_000_000L)
                s.append(String.format(Locale.US,"%.1f",ms[i]));
            else s.append("n/a");
        }
        return s.append(" ms").toString();
    }
}
