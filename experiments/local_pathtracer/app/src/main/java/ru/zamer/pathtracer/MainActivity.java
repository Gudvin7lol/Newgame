package ru.zamer.pathtracer;

import android.app.Activity;
import android.os.Bundle;
import android.opengl.GLES30;
import android.opengl.GLSurfaceView;
import android.graphics.Color;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.WindowManager;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import javax.microedition.khronos.egl.EGLConfig;
import javax.microedition.khronos.opengles.GL10;

public final class MainActivity extends Activity {
    private GLSurfaceView surface;
    private TextView status;
    private TraceRenderer renderer;
    private float lastX,lastY;
    private int quality=0;
    private boolean lamp=false, paused=false;
    private final String vertex="#version 300 es\nvoid main(){ vec2 p=vec2(float((gl_VertexID<<1)&2),float(gl_VertexID&2)); gl_Position=vec4(p*2.0-1.0,0,1); }";

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        LinearLayout root=new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(Color.rgb(20,22,25));
        status=new TextView(this);
        status.setTextColor(Color.WHITE);
        status.setPadding(16,8,16,8);
        status.setText("ZAMER / Local Path Tracer · запуск GPU");
        root.addView(status);
        surface=new GLSurfaceView(this);
        surface.setEGLContextClientVersion(3);
        renderer=new TraceRenderer();
        surface.setRenderer(renderer);
        surface.setRenderMode(GLSurfaceView.RENDERMODE_WHEN_DIRTY);
        root.addView(surface,new LinearLayout.LayoutParams(-1,0,1));
        LinearLayout bar=new LinearLayout(this);
        bar.setGravity(Gravity.CENTER);
        root.addView(bar);
        button(bar,"Сброс",()->submit(()->{renderer.yaw=-.18f;renderer.pitch=-.12f;renderer.reset();}));
        button(bar,"Свет",()->{lamp=!lamp;boolean v=lamp;submit(()->{renderer.lamp=v;renderer.reset();});});
        Button q=button(bar,"360p low",()->{});
        q.setText("320 px");
        q.setOnClickListener(v->{quality=(quality+1)%3;int width=new int[]{320,480,640}[quality];q.setText(width+" px");submit(()->{renderer.requestedWidth=width;renderer.resize();});});
        Button p=button(bar,"Пауза",()->{});
        p.setOnClickListener(v->{paused=!paused;boolean value=paused;p.setText(paused?"Продолжить":"Пауза");submit(()->renderer.paused=value);});
        surface.setOnTouchListener((v,e)->{
            if(e.getActionMasked()==MotionEvent.ACTION_DOWN){lastX=e.getX();lastY=e.getY();return true;}
            if(e.getActionMasked()==MotionEvent.ACTION_MOVE){
                float dx=e.getX()-lastX,dy=e.getY()-lastY;lastX=e.getX();lastY=e.getY();
                submit(()->{renderer.yaw+=dx*.003f;renderer.pitch=Math.max(-1.25f,Math.min(1.25f,renderer.pitch+dy*.003f));renderer.reset();});
            }
            return true;
        });
        setContentView(root);
    }
    private Button button(LinearLayout bar,String label,Runnable action){
        Button b=new Button(this);b.setText(label);b.setAllCaps(false);b.setOnClickListener(v->action.run());bar.addView(b);return b;
    }
    private void submit(Runnable r){
        surface.queueEvent(()->{try{r.run();}catch(Exception e){renderer.fail(e);}});
        surface.requestRender();
    }
    private void report(String text){runOnUiThread(()->status.setText(text));}
    @Override protected void onPause(){super.onPause();surface.onPause();}
    @Override protected void onResume(){super.onResume();surface.onResume();surface.requestRender();}
    private String asset(String name)throws Exception{
        try(InputStream s=getAssets().open(name)){return new String(s.readAllBytes(),StandardCharsets.UTF_8);}
    }

    private final class TraceRenderer implements GLSurfaceView.Renderer {
        int trace,display,screenW,screenH,width,height,requestedWidth=320,index=0,current=0,precision=0;
        int[] textures=new int[2],fbos=new int[2];
        boolean initialized=false,failed=false,paused=false,lamp=false;
        float yaw=-.18f,pitch=-.12f;
        String gpu="";
        long start;
        @Override public void onSurfaceCreated(GL10 unused,EGLConfig config){
            failed=false;initialized=false;screenW=0;screenH=0;textures=new int[2];fbos=new int[2];
            try{
                gpu=GLES30.glGetString(GLES30.GL_RENDERER);
                report("GPU: "+gpu+" · компиляция шейдеров");
                trace=program(vertex,asset("trace.frag"));display=program(vertex,asset("display.frag"));
                initialized=true;
            }catch(Exception e){fail(e);}
        }
        @Override public void onSurfaceChanged(GL10 unused,int w,int h){
            screenW=w;screenH=h;
            try{resize();}catch(Exception e){fail(e);}
        }
        void resize(){
            if(!initialized||failed||screenW<1||screenH<1)return;
            width=Math.min(requestedWidth,screenW);height=Math.max(1,Math.round((float)width*screenH/screenW));
            deleteBuffers();
            precision=0;
            if(!allocate(GLES30.GL_RGBA16F,GLES30.GL_HALF_FLOAT)){
                deleteBuffers();precision=1;
                if(!allocate(GLES30.GL_RGBA8,GLES30.GL_UNSIGNED_BYTE))throw new IllegalStateException("Нет подходящего framebuffer");
            }
            reset();
        }
        private void deleteBuffers(){
            GLES30.glDeleteFramebuffers(2,fbos,0);GLES30.glDeleteTextures(2,textures,0);
            fbos=new int[2];textures=new int[2];
            while(GLES30.glGetError()!=GLES30.GL_NO_ERROR){}
        }
        private boolean allocate(int format,int type){
            GLES30.glGenTextures(2,textures,0);GLES30.glGenFramebuffers(2,fbos,0);
            for(int i=0;i<2;i++){
                GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,textures[i]);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MIN_FILTER,GLES30.GL_NEAREST);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MAG_FILTER,GLES30.GL_NEAREST);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_S,GLES30.GL_CLAMP_TO_EDGE);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_T,GLES30.GL_CLAMP_TO_EDGE);
                GLES30.glTexImage2D(GLES30.GL_TEXTURE_2D,0,format,width,height,0,GLES30.GL_RGBA,type,null);
                GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,fbos[i]);
                GLES30.glFramebufferTexture2D(GLES30.GL_FRAMEBUFFER,GLES30.GL_COLOR_ATTACHMENT0,GLES30.GL_TEXTURE_2D,textures[i],0);
                if(GLES30.glCheckFramebufferStatus(GLES30.GL_FRAMEBUFFER)!=GLES30.GL_FRAMEBUFFER_COMPLETE||GLES30.glGetError()!=GLES30.GL_NO_ERROR){
                    GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,0);return false;
                }
            }
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,0);return true;
        }
        void reset(){
            index=0;current=0;start=System.nanoTime();
            report("GPU: "+gpu+" · "+width+"×"+height+" · накопление");
            surface.requestRender();
        }
        void fail(Exception e){
            failed=true;report("Ошибка GPU: "+e.getMessage());android.util.Log.e("ZAMER_PT","Renderer failed",e);
        }
        @Override public void onDrawFrame(GL10 unused){
            if(failed||!initialized||width==0)return;
            try{
                int limit=precision==0?128:48;
                if(index==0||(!paused&&index<limit)){
                    int next=1-current;
                    GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,fbos[next]);
                    GLES30.glViewport(0,0,width,height);
                    GLES30.glUseProgram(trace);
                    bind(trace,"history",textures[current]);
                    GLES30.glUniform2f(loc(trace,"resolution"),width,height);
                    GLES30.glUniform1i(loc(trace,"sampleIndex"),index);
                    GLES30.glUniform1i(loc(trace,"bounceLimit"),4);
                    GLES30.glUniform1i(loc(trace,"lampOn"),lamp?1:0);
                    GLES30.glUniform1i(loc(trace,"lowPrecision"),precision);
                    GLES30.glUniform1f(loc(trace,"yaw"),yaw);GLES30.glUniform1f(loc(trace,"pitch"),pitch);
                    GLES30.glDrawArrays(GLES30.GL_TRIANGLES,0,3);
                    current=next;index++;
                }
                GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,0);
                GLES30.glViewport(0,0,screenW,screenH);
                GLES30.glUseProgram(display);bind(display,"image",textures[current]);
                GLES30.glUniform2f(loc(display,"size"),screenW,screenH);
                GLES30.glUniform1i(loc(display,"lowPrecision"),precision);
                GLES30.glDrawArrays(GLES30.GL_TRIANGLES,0,3);
                int error=GLES30.glGetError();if(error!=GLES30.GL_NO_ERROR)throw new IllegalStateException("GL 0x"+Integer.toHexString(error));
                if(index==1||index%8==0||index==limit||paused){
                    GLES30.glFinish();
                    double seconds=(System.nanoTime()-start)/1e9;
                    report(String.format(java.util.Locale.US,"%s · %dx%d · %s · %d/%d spp · %.1f s%s",gpu,width,height,precision==0?"FP16":"RGBA8",index,limit,seconds,paused?" · пауза":""));
                }
                if(!paused&&index<limit)surface.requestRender();
            }catch(Exception e){fail(e);}
        }
        int loc(int program,String name){return GLES30.glGetUniformLocation(program,name);}
        void bind(int program,String name,int tex){
            GLES30.glActiveTexture(GLES30.GL_TEXTURE0);GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,tex);
            GLES30.glUniform1i(loc(program,name),0);
        }
        int shader(int type,String code){
            int id=GLES30.glCreateShader(type);GLES30.glShaderSource(id,code);GLES30.glCompileShader(id);
            int[] ok=new int[1];GLES30.glGetShaderiv(id,GLES30.GL_COMPILE_STATUS,ok,0);
            if(ok[0]==0){String log=GLES30.glGetShaderInfoLog(id);GLES30.glDeleteShader(id);throw new IllegalStateException(log);}
            return id;
        }
        int program(String v,String f){
            int vs=shader(GLES30.GL_VERTEX_SHADER,v),fs=shader(GLES30.GL_FRAGMENT_SHADER,f);
            int p=GLES30.glCreateProgram();GLES30.glAttachShader(p,vs);GLES30.glAttachShader(p,fs);GLES30.glLinkProgram(p);
            GLES30.glDeleteShader(vs);GLES30.glDeleteShader(fs);
            int[] ok=new int[1];GLES30.glGetProgramiv(p,GLES30.GL_LINK_STATUS,ok,0);
            if(ok[0]==0)throw new IllegalStateException(GLES30.glGetProgramInfoLog(p));
            return p;
        }
    }
}
