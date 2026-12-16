package ru.zamer.pathtracer;

/** Test the scheduler with a fake nonblocking query. No GPU timing claims. */
public final class GpuStageProfilerTest {
    private static void check(boolean v){if(!v)throw new AssertionError();}
    public static void main(String[] args){
        GpuStageProfiler p=new GpuStageProfiler();p.init();
        int sampled=0;
        for(int i=0;i<32;i++){
            boolean stage=p.beginFrame();
            if(stage)sampled++;
            for(int j=0;j<7;j++)p.phase(j);
            p.endFrame();
        }
        check(sampled==8);
        check(GpuFrameTimer.begins==8&&GpuFrameTimer.ends==8);
        check(p.label().contains("SHADOW=1.5")&&p.label().contains("CAM/OUT=1.5"));
        p.invalidate();check(p.label().contains("SHADOW=n/a"));
        p.beginFrame();p.endFrame();
        check(p.label().contains("SHADOW=n/a"));
        GpuFrameTimer.available=false;
        check(!p.beginFrame());
        check(p.label().contains("GPU n/a"));
        System.out.println("P89_STAGE_PROFILER_OK");
    }
}
// Compile this fixture separately from the Android implementation.
final class GpuFrameTimer {
    static boolean available=true;
    static int begins,ends;
    private boolean active,pending;
    void init(){active=pending=false;begins=ends=0;}
    void poll(){pending=false;}
    boolean ready(){return available&&!active&&!pending;}
    boolean supported(){return available;}
    double milliseconds(){return 1.5;}
    void begin(){if(!ready())throw new AssertionError();active=true;begins++;}
    void end(){if(!active)throw new AssertionError();active=false;pending=true;ends++;}
}
