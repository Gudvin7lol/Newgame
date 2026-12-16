package ru.zamer.pathtracer;

public final class FrameStatsTest {
    private static void check(boolean v){if(!v)throw new AssertionError();}
    private static void eq(double a,double b){check(Math.abs(a-b)<1e-8);}
    public static void main(String[] args){
        FrameStats s=new FrameStats();
        check(Double.isNaN(s.fps()));
        for(int i=0;i<120;i++)s.add(100);
        eq(s.fps(),10);eq(s.percentile(.95),100);eq(s.slowFraction(),1);
        for(int i=0;i<120;i++)s.add(i%10==0?80:20);
        eq(s.fps(),1000./26);eq(s.percentile(.5),20);eq(s.percentile(.95),80);eq(s.slowFraction(),.1);
        for(int i=0;i<120;i++)s.add(1000./30);
        eq(s.fps(),30);eq(s.slowFraction(),0);
        s.add(2000);check(Double.isNaN(s.fps()));
        s.add(50);eq(s.fps(),20);
        s.reset();check(Double.isNaN(s.percentile(.95)));
        System.out.println("P90_FRAME_STATS_OK");
    }
}
