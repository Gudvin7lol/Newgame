package ru.zamer.pathtracer;

import android.app.Activity;
import android.os.Bundle;
import android.opengl.GLES30;
import android.opengl.GLSurfaceView;
import android.opengl.Matrix;
import android.view.MotionEvent;
import android.view.ScaleGestureDetector;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.io.File;
import java.io.FileInputStream;
import java.nio.charset.StandardCharsets;
import org.json.JSONObject;
import javax.microedition.khronos.egl.EGLConfig;
import javax.microedition.khronos.opengles.GL10;

/** Project preview uses real geometry and never substitutes the demo scene. */
public final class ProjectPreviewActivity extends Activity {
    private GLSurfaceView surface;
    private TextView status;
    private ProjectRenderer renderer;
    private float lastX,lastY;
    private boolean pinching;
    @Override public void onCreate(Bundle state){
        super.onCreate(state);
        LinearLayout root=new LinearLayout(this);root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(0xff202126);
        status=new TextView(this);status.setTextColor(0xffeeeeee);status.setPadding(16,12,16,12);
        status.setText("Новый движок · загрузка проекта");root.addView(status);
        surface=new GLSurfaceView(this);surface.setEGLContextClientVersion(3);
        surface.setEGLConfigChooser(8,8,8,8,16,0);
        renderer=new ProjectRenderer();surface.setRenderer(renderer);
        surface.setRenderMode(GLSurfaceView.RENDERMODE_WHEN_DIRTY);
        root.addView(surface,new LinearLayout.LayoutParams(-1,0,1));
        LinearLayout controls=new LinearLayout(this);root.addView(controls);
        button(controls,"Назад",this::finish);
        button(controls,"Обзор",()->submit(()->{renderer.yaw=.75f;renderer.pitch=.85f;renderer.zoom=1;}));
        Button ceiling=button(controls,"Потолок: выкл",()->{});
        ceiling.setOnClickListener(v->submit(()->{
            renderer.ceiling=!renderer.ceiling;boolean on=renderer.ceiling;
            runOnUiThread(()->ceiling.setText(on?"Потолок: вкл":"Потолок: выкл"));
        }));
        ScaleGestureDetector scale=new ScaleGestureDetector(this,new ScaleGestureDetector.SimpleOnScaleGestureListener(){
            @Override public boolean onScale(ScaleGestureDetector d){
                float factor=d.getScaleFactor();
                if(Float.isFinite(factor)&&factor>0)submit(()->renderer.zoom=Math.max(.35f,Math.min(3.5f,renderer.zoom/factor)));
                return true;
            }
        });
        surface.setOnTouchListener((v,e)->{
            scale.onTouchEvent(e);int action=e.getActionMasked();
            if(action==MotionEvent.ACTION_DOWN){lastX=e.getX();lastY=e.getY();pinching=false;}
            else if(action==MotionEvent.ACTION_POINTER_DOWN||action==MotionEvent.ACTION_POINTER_UP){pinching=true;}
            else if(action==MotionEvent.ACTION_MOVE&&e.getPointerCount()==1){
                float x=e.getX(),y=e.getY();
                if(!pinching&&!scale.isInProgress()){
                    float dx=x-lastX,dy=y-lastY;
                    submit(()->{renderer.yaw-=dx*.006f;renderer.pitch=Math.max(.08f,Math.min(1.50f,renderer.pitch+dy*.006f));});
                }
                pinching=false;lastX=x;lastY=y;
            }
            return true;
        });
        setContentView(root);
    }
    private Button button(LinearLayout row,String text,Runnable action){
        Button b=new Button(this);b.setText(text);b.setAllCaps(false);b.setOnClickListener(v->action.run());
        row.addView(b,new LinearLayout.LayoutParams(0,-2,1));return b;
    }
    private void submit(Runnable r){surface.queueEvent(r);surface.requestRender();}
    private void message(String s){runOnUiThread(()->status.setText(s));}
    @Override protected void onPause(){super.onPause();if(surface!=null)surface.onPause();}
    @Override protected void onResume(){super.onResume();if(surface!=null){surface.onResume();surface.requestRender();}}
    private String asset(String name)throws Exception{
        try(java.io.InputStream in=getAssets().open(name)){return new String(in.readAllBytes(),StandardCharsets.UTF_8);}
    }
    private static int shader(int type,String source){
        int id=GLES30.glCreateShader(type);GLES30.glShaderSource(id,source);GLES30.glCompileShader(id);
        int[] ok=new int[1];GLES30.glGetShaderiv(id,GLES30.GL_COMPILE_STATUS,ok,0);
        if(ok[0]==0){String log=GLES30.glGetShaderInfoLog(id);GLES30.glDeleteShader(id);throw new IllegalStateException(log);}
        return id;
    }
    private static int program(String vertex,String fragment){
        int v=shader(GLES30.GL_VERTEX_SHADER,vertex),f=shader(GLES30.GL_FRAGMENT_SHADER,fragment);
        int p=GLES30.glCreateProgram();GLES30.glAttachShader(p,v);GLES30.glAttachShader(p,f);GLES30.glLinkProgram(p);
        GLES30.glDeleteShader(v);GLES30.glDeleteShader(f);
        int[] ok=new int[1];GLES30.glGetProgramiv(p,GLES30.GL_LINK_STATUS,ok,0);
        if(ok[0]==0){String log=GLES30.glGetProgramInfoLog(p);GLES30.glDeleteProgram(p);throw new IllegalStateException(log);}
        return p;
    }
    private static int[] upload(ProjectPreviewMesh mesh){
        if(mesh.count()==0)return new int[]{0,0,0};
        int[] a=new int[1],b=new int[1];GLES30.glGenVertexArrays(1,a,0);GLES30.glGenBuffers(1,b,0);
        GLES30.glBindVertexArray(a[0]);GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,b[0]);
        GLES30.glBufferData(GLES30.GL_ARRAY_BUFFER,mesh.count()*ProjectPreviewMesh.STRIDE*4,mesh.buffer(),GLES30.GL_STATIC_DRAW);
        int stride=ProjectPreviewMesh.STRIDE*4;
        int[] sizes={3,3,3,2,4,1},offsets={0,12,24,36,44,60};
        for(int i=0;i<sizes.length;i++){GLES30.glEnableVertexAttribArray(i);GLES30.glVertexAttribPointer(i,sizes[i],GLES30.GL_FLOAT,false,stride,offsets[i]);}
        GLES30.glBindVertexArray(0);GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,0);
        int error=GLES30.glGetError();if(error!=0)throw new IllegalStateException("GL "+error);
        return new int[]{a[0],b[0],mesh.count()};
    }
    private final class ProjectRenderer implements GLSurfaceView.Renderer {
        float yaw=.75f,pitch=.85f,zoom=1,radius=1,height=1;
        boolean ceiling,ready;
        int width=1,screenHeight=1,p;
        int[] body,roof;
        int shadowFbo,shadowTex,shadowProgram,shadowSize;
        int aoFbo,aoDepth,aoProgram,aoW,aoH,giGuide,giProgram;
        boolean aoUnsupported,aoReady,giUnsupported,giReady;
        float eyeX,eyeY,eyeZ;
        int baseColorArray;
        final float[] inverseVP=new float[16];
        private void deleteAo(){
            if(aoFbo!=0)GLES30.glDeleteFramebuffers(1,new int[]{aoFbo},0);
            if(aoDepth!=0)GLES30.glDeleteTextures(1,new int[]{aoDepth},0);
            if(giGuide!=0)GLES30.glDeleteTextures(1,new int[]{giGuide},0);
            aoFbo=aoDepth=aoW=aoH=giGuide=0;aoReady=giReady=false;
        }
        private void initAo(){
            aoFbo=aoDepth=aoProgram=aoW=aoH=giGuide=giProgram=0;aoReady=aoUnsupported=giReady=giUnsupported=false;
            try{
                aoProgram=program("#version 300 es\nlayout(location=0) in vec3 position;uniform mat4 viewProjection;void main(){gl_Position=viewProjection*vec4(position,1.);}",
                    "#version 300 es\nprecision mediump float;void main(){}");
            }catch(Exception e){aoUnsupported=true;android.util.Log.w("ZAMER_PROJECT","AO shader fallback",e);}
            try{giProgram=program(asset("project_bounce.vert"),asset("project_bounce.frag"));}
            catch(Exception e){giUnsupported=true;android.util.Log.w("ZAMER_PROJECT","Bounce shader fallback",e);}
        }
        private void attachBounceGuide(int w,int h){
            if(giUnsupported||giProgram==0)return;
            int[] ids=new int[1];
            GLES30.glGenTextures(1,ids,0);giGuide=ids[0];
            GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,giGuide);
            GLES30.glTexImage2D(GLES30.GL_TEXTURE_2D,0,GLES30.GL_RGBA8,w,h,0,GLES30.GL_RGBA,GLES30.GL_UNSIGNED_BYTE,null);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MIN_FILTER,GLES30.GL_NEAREST);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MAG_FILTER,GLES30.GL_NEAREST);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_S,GLES30.GL_CLAMP_TO_EDGE);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_T,GLES30.GL_CLAMP_TO_EDGE);
            GLES30.glFramebufferTexture2D(GLES30.GL_FRAMEBUFFER,GLES30.GL_COLOR_ATTACHMENT0,GLES30.GL_TEXTURE_2D,giGuide,0);
            GLES30.glDrawBuffers(1,new int[]{GLES30.GL_COLOR_ATTACHMENT0},0);GLES30.glReadBuffer(GLES30.GL_COLOR_ATTACHMENT0);
            int status=GLES30.glCheckFramebufferStatus(GLES30.GL_FRAMEBUFFER),error=GLES30.glGetError();
            if(status!=GLES30.GL_FRAMEBUFFER_COMPLETE||error!=0){
                GLES30.glFramebufferTexture2D(GLES30.GL_FRAMEBUFFER,GLES30.GL_COLOR_ATTACHMENT0,GLES30.GL_TEXTURE_2D,0,0);
                GLES30.glDrawBuffers(1,new int[]{GLES30.GL_NONE},0);GLES30.glReadBuffer(GLES30.GL_NONE);
                GLES30.glDeleteTextures(1,new int[]{giGuide},0);giGuide=0;giUnsupported=true;
                android.util.Log.w("ZAMER_PROJECT","Bounce guide unavailable; retain depth AO");
            }
        }
        private void updateAo(){
            aoReady=giReady=false;
            if(aoUnsupported||aoProgram==0)return;
            int w=Math.max(1,width/2),h=Math.max(1,screenHeight/2);
            try{
                if(aoFbo==0||aoW!=w||aoH!=h){
                    deleteAo();int[] ids=new int[1];
                    GLES30.glGenTextures(1,ids,0);aoDepth=ids[0];
                    GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,aoDepth);
                    GLES30.glTexImage2D(GLES30.GL_TEXTURE_2D,0,GLES30.GL_DEPTH_COMPONENT24,w,h,0,GLES30.GL_DEPTH_COMPONENT,GLES30.GL_UNSIGNED_INT,null);
                    GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MIN_FILTER,GLES30.GL_NEAREST);
                    GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MAG_FILTER,GLES30.GL_NEAREST);
                    GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_S,GLES30.GL_CLAMP_TO_EDGE);
                    GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_T,GLES30.GL_CLAMP_TO_EDGE);
                    GLES30.glGenFramebuffers(1,ids,0);aoFbo=ids[0];
                    GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,aoFbo);
                    GLES30.glFramebufferTexture2D(GLES30.GL_FRAMEBUFFER,GLES30.GL_DEPTH_ATTACHMENT,GLES30.GL_TEXTURE_2D,aoDepth,0);
                    GLES30.glDrawBuffers(1,new int[]{GLES30.GL_NONE},0);GLES30.glReadBuffer(GLES30.GL_NONE);
                    if(GLES30.glCheckFramebufferStatus(GLES30.GL_FRAMEBUFFER)!=GLES30.GL_FRAMEBUFFER_COMPLETE)
                        throw new IllegalStateException("AO framebuffer");
                    attachBounceGuide(w,h);
                    aoW=w;aoH=h;
                }else GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,aoFbo);
                GLES30.glViewport(0,0,w,h);GLES30.glEnable(GLES30.GL_DEPTH_TEST);
                GLES30.glDisable(GLES30.GL_CULL_FACE);GLES30.glClear(GLES30.GL_DEPTH_BUFFER_BIT);
                boolean bounce=giGuide!=0&&!giUnsupported&&giProgram!=0;
                int pass=bounce?giProgram:aoProgram;
                if(bounce)GLES30.glClearBufferfv(GLES30.GL_COLOR,0,new float[]{0,0,0,0},0);
                GLES30.glUseProgram(pass);
                GLES30.glUniformMatrix4fv(GLES30.glGetUniformLocation(pass,"viewProjection"),1,false,vp,0);
                if(bounce){
                    GLES30.glUniformMatrix4fv(GLES30.glGetUniformLocation(pass,"lightVP"),1,false,lightVP,0);
                    GLES30.glUniform3f(GLES30.glGetUniformLocation(pass,"eye"),eyeX,eyeY,eyeZ);
                    bindBaseTextures(pass);
                    GLES30.glUniform1i(GLES30.glGetUniformLocation(pass,"shadowEnabled"),shadowReady?1:0);
                    GLES30.glActiveTexture(GLES30.GL_TEXTURE0);
                    GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,shadowReady?shadowTex:0);
                    GLES30.glUniform1i(GLES30.glGetUniformLocation(pass,"shadowMap"),0);
                }
                draw(body);if(ceiling)draw(roof);
                int error=GLES30.glGetError();
                if(error!=0&&bounce){
                    GLES30.glFramebufferTexture2D(GLES30.GL_FRAMEBUFFER,GLES30.GL_COLOR_ATTACHMENT0,GLES30.GL_TEXTURE_2D,0,0);
                    GLES30.glDrawBuffers(1,new int[]{GLES30.GL_NONE},0);GLES30.glReadBuffer(GLES30.GL_NONE);
                    GLES30.glDeleteTextures(1,new int[]{giGuide},0);giGuide=0;giUnsupported=true;
                    GLES30.glClear(GLES30.GL_DEPTH_BUFFER_BIT);
                    GLES30.glUseProgram(aoProgram);
                    GLES30.glUniformMatrix4fv(GLES30.glGetUniformLocation(aoProgram,"viewProjection"),1,false,vp,0);
                    draw(body);if(ceiling)draw(roof);
                    error=GLES30.glGetError();bounce=false;
                }
                if(error!=0)throw new IllegalStateException("AO depth pass");
                aoReady=Matrix.invertM(inverseVP,0,vp,0);giReady=aoReady&&bounce;
            }catch(Exception e){
                aoUnsupported=true;deleteAo();android.util.Log.w("ZAMER_PROJECT","AO depth fallback",e);
            }finally{
                GLES30.glBindVertexArray(0);GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,0);
                GLES30.glViewport(0,0,width,screenHeight);
            }
        }
        boolean shadowReady,shadowDirty=true,shadowCeiling;
        final float[] lightView=new float[16],lightProjection=new float[16],lightVP=new float[16];
        private void initShadow() {
            shadowReady=false;shadowDirty=true;shadowFbo=shadowTex=shadowProgram=0;
            try{
                shadowProgram=program("#version 300 es\nlayout(location=0) in vec3 position;uniform mat4 lightVP;void main(){gl_Position=lightVP*vec4(position,1.);}",
                    "#version 300 es\nprecision mediump float;void main(){}");
                int[] ids=new int[1];
                GLES30.glGetIntegerv(GLES30.GL_MAX_TEXTURE_SIZE,ids,0);
                shadowSize=Math.min(2048,ids[0]);
                if(shadowSize<512)throw new IllegalStateException("shadow texture limit");
                GLES30.glGenTextures(1,ids,0);shadowTex=ids[0];
                GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,shadowTex);
                GLES30.glTexImage2D(GLES30.GL_TEXTURE_2D,0,GLES30.GL_DEPTH_COMPONENT24,shadowSize,shadowSize,0,GLES30.GL_DEPTH_COMPONENT,GLES30.GL_UNSIGNED_INT,null);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MIN_FILTER,GLES30.GL_NEAREST);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_MAG_FILTER,GLES30.GL_NEAREST);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_S,GLES30.GL_CLAMP_TO_EDGE);
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D,GLES30.GL_TEXTURE_WRAP_T,GLES30.GL_CLAMP_TO_EDGE);
                GLES30.glGenFramebuffers(1,ids,0);shadowFbo=ids[0];
                GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,shadowFbo);
                GLES30.glFramebufferTexture2D(GLES30.GL_FRAMEBUFFER,GLES30.GL_DEPTH_ATTACHMENT,GLES30.GL_TEXTURE_2D,shadowTex,0);
                GLES30.glDrawBuffers(1,new int[]{GLES30.GL_NONE},0);GLES30.glReadBuffer(GLES30.GL_NONE);
                if(GLES30.glCheckFramebufferStatus(GLES30.GL_FRAMEBUFFER)!=GLES30.GL_FRAMEBUFFER_COMPLETE||GLES30.glGetError()!=0)
                    throw new IllegalStateException("shadow framebuffer");
                float r=radius+height;
                Matrix.setLookAtM(lightView,0,-.6f*r*3,height*.5f+r*3,.4f*r*3,0,height*.5f,0,0,1,0);
                Matrix.orthoM(lightProjection,0,-r,r,-r,r,.01f,r*8);
                Matrix.multiplyMM(lightVP,0,lightProjection,0,lightView,0);
                shadowReady=true;
            }catch(Exception e){
                android.util.Log.w("ZAMER_PROJECT","Shadow fallback",e);
                if(shadowFbo!=0)GLES30.glDeleteFramebuffers(1,new int[]{shadowFbo},0);
                if(shadowTex!=0)GLES30.glDeleteTextures(1,new int[]{shadowTex},0);
                if(shadowProgram!=0)GLES30.glDeleteProgram(shadowProgram);
                shadowFbo=shadowTex=shadowProgram=0;
            }finally{GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,0);}
        }
        private void updateShadow(){
            if(!shadowReady||(!shadowDirty&&shadowCeiling==ceiling))return;
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,shadowFbo);
            GLES30.glViewport(0,0,shadowSize,shadowSize);
            GLES30.glEnable(GLES30.GL_DEPTH_TEST);GLES30.glDisable(GLES30.GL_CULL_FACE);
            GLES30.glEnable(GLES30.GL_POLYGON_OFFSET_FILL);GLES30.glPolygonOffset(1.5f,2);
            GLES30.glClear(GLES30.GL_DEPTH_BUFFER_BIT);
            GLES30.glUseProgram(shadowProgram);
            GLES30.glUniformMatrix4fv(GLES30.glGetUniformLocation(shadowProgram,"lightVP"),1,false,lightVP,0);
            draw(body);if(ceiling)draw(roof);
            GLES30.glDisable(GLES30.GL_POLYGON_OFFSET_FILL);
            GLES30.glBindVertexArray(0);GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER,0);
            shadowDirty=false;shadowCeiling=ceiling;
            if(GLES30.glGetError()!=0){shadowReady=false;message("Проект · PBR · тени недоступны на этом GPU");}
        }
        final float[] projection=new float[16],view=new float[16],vp=new float[16];
        @Override public void onSurfaceCreated(GL10 unused,EGLConfig config){
            ready=false;
            baseColorArray=0;
            try{
                File file=new File(getCacheDir(),"zamer-project-scene-v1.json");
                byte[] bytes;
                try(FileInputStream in=new FileInputStream(file)){bytes=in.readAllBytes();}
                if(bytes.length>2*1024*1024)throw new IllegalArgumentException("Слишком большая сцена");
                ProjectPreviewMesh.Scene scene=ProjectPreviewMesh.fromJson(new JSONObject(new String(bytes,StandardCharsets.UTF_8)),getAssets(),getCacheDir());
                radius=scene.radius;height=scene.height;
                p=program(asset("project_preview.vert"),asset("project_preview.frag"));
                body=upload(scene.body);roof=upload(scene.roof);initShadow();initAo();
                baseColorArray=scene.textures.upload();
                ready=true;message("Проект · PBR · "+(shadowReady?"PCF тени · ":"без теней · ")+((body[2]+roof[2])/3)+" треуг. · GLB/резерв");
            }catch(Exception e){android.util.Log.e("ZAMER_PROJECT","Preview failed",e);message("Ошибка сцены: "+e.getMessage());}
        }
        @Override public void onSurfaceChanged(GL10 unused,int w,int h){width=Math.max(1,w);screenHeight=Math.max(1,h);}
        @Override public void onDrawFrame(GL10 unused){
            if(ready)updateShadow();
            GLES30.glViewport(0,0,width,screenHeight);GLES30.glClearColor(.15f,.17f,.20f,1);
            GLES30.glEnable(GLES30.GL_DEPTH_TEST);GLES30.glDisable(GLES30.GL_CULL_FACE);
            GLES30.glClear(GLES30.GL_COLOR_BUFFER_BIT|GLES30.GL_DEPTH_BUFFER_BIT);
            if(!ready)return;
            float aspect=(float)width/screenHeight;
            float target=height*.4f,distance=radius*3f*zoom*Math.max(1,1/aspect);
            float horizontal=distance*(float)Math.cos(pitch);
            float x=horizontal*(float)Math.sin(yaw),z=horizontal*(float)Math.cos(yaw),y=target+distance*(float)Math.sin(pitch);
            Matrix.setLookAtM(view,0,x,y,z,0,target,0,0,1,0);
            Matrix.perspectiveM(projection,0,48,aspect,Math.max(.01f,radius*.001f),Math.max(100,distance+radius*8));
            Matrix.multiplyMM(vp,0,projection,0,view,0);
            eyeX=x;eyeY=y;eyeZ=z;
            updateAo();
            GLES30.glUseProgram(p);bindBaseTextures(p);GLES30.glUniformMatrix4fv(GLES30.glGetUniformLocation(p,"viewProjection"),1,false,vp,0);
            GLES30.glUniform3f(GLES30.glGetUniformLocation(p,"eye"),x,y,z);
            GLES30.glUniformMatrix4fv(GLES30.glGetUniformLocation(p,"lightVP"),1,false,lightVP,0);
            GLES30.glUniform1i(GLES30.glGetUniformLocation(p,"shadowEnabled"),shadowReady?1:0);
            GLES30.glActiveTexture(GLES30.GL_TEXTURE0);
            GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,shadowReady?shadowTex:0);
            GLES30.glUniform1i(GLES30.glGetUniformLocation(p,"shadowMap"),0);
            GLES30.glActiveTexture(GLES30.GL_TEXTURE1);
            GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,aoReady?aoDepth:0);
            GLES30.glUniform1i(GLES30.glGetUniformLocation(p,"sceneDepth"),1);
            GLES30.glUniform1i(GLES30.glGetUniformLocation(p,"aoEnabled"),aoReady?1:0);
            GLES30.glActiveTexture(GLES30.GL_TEXTURE2);
            GLES30.glBindTexture(GLES30.GL_TEXTURE_2D,giReady?giGuide:0);
            GLES30.glUniform1i(GLES30.glGetUniformLocation(p,"bounceGuide"),2);
            GLES30.glUniform1i(GLES30.glGetUniformLocation(p,"bounceEnabled"),giReady?1:0);
            GLES30.glUniformMatrix4fv(GLES30.glGetUniformLocation(p,"inverseVP"),1,false,inverseVP,0);
            GLES30.glUniformMatrix4fv(GLES30.glGetUniformLocation(p,"viewProjection"),1,false,vp,0);
            GLES30.glUniform2f(GLES30.glGetUniformLocation(p,"viewportSize"),width,screenHeight);
            GLES30.glActiveTexture(GLES30.GL_TEXTURE0);
            draw(body);if(ceiling)draw(roof);
            GLES30.glBindVertexArray(0);
        }
        private void bindBaseTextures(int program){
            GLES30.glActiveTexture(GLES30.GL_TEXTURE3);
            GLES30.glBindTexture(GLES30.GL_TEXTURE_2D_ARRAY,baseColorArray);
            GLES30.glUniform1i(GLES30.glGetUniformLocation(program,"baseColorMaps"),3);
            GLES30.glUniform1i(GLES30.glGetUniformLocation(program,"baseColorEnabled"),baseColorArray!=0?1:0);
            GLES30.glActiveTexture(GLES30.GL_TEXTURE0);
        }
        private void draw(int[] a){if(a[2]>0){GLES30.glBindVertexArray(a[0]);GLES30.glDrawArrays(GLES30.GL_TRIANGLES,0,a[2]);}}
    }
}
