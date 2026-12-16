package ru.zamer.pathtracer;

import android.opengl.GLES30;
import java.util.Locale;

/** Optional asynchronous elapsed-time query.
 * Some Android drivers expose the EXT timer target through GLES3 core query
 * entry points, others do not. Disable on GL error; never substitute CPU time.
 * The 32-bit result path is accepted only for short (<500ms) non-disjoint
 * measurements. Drivers requiring EXT-specific entry points fall back to N/A.
 */
final class GpuFrameTimer {
    private static final int TIME_ELAPSED_EXT=0x88BF, GPU_DISJOINT_EXT=0x8FBB;
    private int id=0;
    private boolean enabled,active,pending;
    private double ms=Double.NaN;
    private final int[] result=new int[1];
    void init(){
        id=0;active=pending=enabled=false;ms=Double.NaN;
        String ext=GLES30.glGetString(GLES30.GL_EXTENSIONS);
        if(ext==null||!java.util.Arrays.asList(ext.split(" ")).contains("GL_EXT_disjoint_timer_query"))return;
        GLES30.glGenQueries(1,result,0);id=result[0];
        enabled=id!=0&&GLES30.glGetError()==GLES30.GL_NO_ERROR;
        if(!enabled)disable();
    }
    void poll(){
        if(!enabled)return;
        GLES30.glGetIntegerv(GPU_DISJOINT_EXT,result,0);
        if(GLES30.glGetError()!=0){disable();return;}
        boolean disjoint=result[0]!=0;
        if(disjoint)ms=Double.NaN;
        if(!pending)return;
        GLES30.glGetQueryObjectuiv(id,GLES30.GL_QUERY_RESULT_AVAILABLE,result,0);
        if(GLES30.glGetError()!=0){disable();return;}
        if(result[0]==0){if(disjoint)discard=true;return;}
        GLES30.glGetQueryObjectuiv(id,GLES30.GL_QUERY_RESULT,result,0);
        if(GLES30.glGetError()!=0){disable();return;}
        long ns=Integer.toUnsignedLong(result[0]);
        GLES30.glGetIntegerv(GPU_DISJOINT_EXT,result,0);
        if(GLES30.glGetError()!=0){disable();return;}
        pending=false;
        if(!disjoint&&!discard&&result[0]==0&&ns>0&&ns<500000000L)
            ms=ns/1e6;
        else ms=Double.NaN;
        discard=false;
    }
    private boolean discard;
    void begin(){
        if(!enabled||pending||active)return;
        discard=false;
        GLES30.glBeginQuery(TIME_ELAPSED_EXT,id);
        if(GLES30.glGetError()!=0){disable();return;}
        active=true;
    }
    void end(){
        if(!active)return;
        GLES30.glEndQuery(TIME_ELAPSED_EXT);active=false;
        if(GLES30.glGetError()!=0){disable();return;}
        pending=true;
    }
    private void disable(){
        if(id!=0)GLES30.glDeleteQueries(1,new int[]{id},0);
        id=0;enabled=active=pending=false;ms=Double.NaN;discard=false;
    }
    boolean ready(){return enabled&&!active&&!pending;}
    boolean supported(){return enabled;}
    double milliseconds(){return ms;}
    String label(){return Double.isFinite(ms)?String.format(Locale.US," · GPU %.1f ms",ms):" · GPU n/a";}
}
