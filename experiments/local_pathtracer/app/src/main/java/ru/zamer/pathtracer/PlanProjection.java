package ru.zamer.pathtracer;

import android.content.res.AssetManager;
import android.opengl.*;
import static android.opengl.EGL14.*;
import static android.opengl.GLES30.*;
import java.io.*;
import java.nio.*;
import org.json.JSONObject;

/** Shares the 3D project's mesh, board coordinates, scan and presentation
 * lighting. Called only on a serial worker, never on Flutter's GL thread. */
public final class PlanProjection {
    private static byte[] read(AssetManager assets,String name)throws IOException{
        try(InputStream in=assets.open(name); ByteArrayOutputStream out=new ByteArrayOutputStream()){
            byte[] buf=new byte[16384];
            for(int n;(n=in.read(buf))!=-1;)out.write(buf,0,n);
            return out.toByteArray();
        }
    }
    private static int shader(AssetManager assets,int type,String file)throws Exception{
        int id=glCreateShader(type);
        String source=new String(read(assets,file),"UTF-8");
        if(type==GL_FRAGMENT_SHADER)source=source.replace("#version 300 es","#version 300 es\n#define PLAN_EDITOR 1");
        glShaderSource(id,source);
        glCompileShader(id);
        int[] ok=new int[1];
        glGetShaderiv(id,GL_COMPILE_STATUS,ok,0);
        if(ok[0]==0)throw new IOException(glGetShaderInfoLog(id));
        return id;
    }
    private static void set(int p,String key,int value){
        glUniform1i(glGetUniformLocation(p,key),value);
    }
    private static void check(boolean ok,String step)throws IOException{
        if(!ok)throw new IOException("Plan projection: "+step);
    }
    private static void copy(ByteBuffer pixels,byte[] rgba,int offset,int w,int h)throws IOException{
        glReadBuffer(GL_COLOR_ATTACHMENT0);
        glFinish();
        // Keep transfers below the emulator transport's shared buffer size.
        for(int start=0;start<h;start+=32){
            int rows=Math.min(32,h-start);
            pixels.clear();
            glReadPixels(0,start,w,rows,GL_RGBA,GL_UNSIGNED_BYTE,pixels);
            check(glGetError()==GL_NO_ERROR,"draw");
            pixels.rewind();
            for(int y=0;y<rows;y++)pixels.get(rgba,offset+(h-start-y-1)*w*4,w*4);
        }
        int covered=0;
        for(int i=offset+3;i<offset+w*h*4;i+=4)if(rgba[i]!=0)covered++;
        android.util.Log.i("ZamerPlan","Layer "+offset+" covered pixels: "+covered);
        check(covered>0,"empty layer "+offset);
    }
    public static byte[] render(AssetManager assets,String packet,int w,int h,java.io.File cache)throws Exception{
        check(w>0&&h>0&&w<=2560&&h<=2560&&w*h<=4200000,"size");
        JSONObject root=new JSONObject(packet);
        ProjectSceneAdapter scene;
        try{scene=new ProjectSceneAdapter(root,assets,cache,false);}catch(OutOfMemoryError e){
            throw new IllegalStateException("Недостаточно памяти для проекции проекта",e);
        }
        boolean wall=scene.elevation!=null;
        check(wall||scene.topPlan!=null,"camera");
        EGLDisplay d=eglGetDisplay(EGL_DEFAULT_DISPLAY);
        check(d!=EGL_NO_DISPLAY&&eglInitialize(d,new int[2],0,new int[2],0),"display");
        EGLContext ctx=EGL_NO_CONTEXT;
        EGLSurface surface=EGL_NO_SURFACE;
        try{
            EGLConfig[] config=new EGLConfig[1];
            int[] count=new int[1];
            int[] attrs={EGL_RENDERABLE_TYPE,0x40,EGL_SURFACE_TYPE,EGL_PBUFFER_BIT,
                EGL_RED_SIZE,8,EGL_GREEN_SIZE,8,EGL_BLUE_SIZE,8,EGL_ALPHA_SIZE,8,
                EGL_DEPTH_SIZE,24,EGL_NONE};
            check(eglChooseConfig(d,attrs,0,config,0,1,count,0)&&count[0]>0,"config");
            ctx=eglCreateContext(d,config[0],EGL_NO_CONTEXT,new int[]{EGL_CONTEXT_CLIENT_VERSION,3,EGL_NONE},0);
            check(ctx!=EGL_NO_CONTEXT,"context");
            surface=eglCreatePbufferSurface(d,config[0],new int[]{EGL_WIDTH,w,EGL_HEIGHT,h,EGL_NONE},0);
            check(surface!=EGL_NO_SURFACE&&eglMakeCurrent(d,surface,surface,ctx),"surface");
            // The pbuffer and target have matching extents for Android emulation.
            // Keep the output in a texture with a guaranteed alpha channel.
            glGenFramebuffers(1,count,0);
            glBindFramebuffer(GL_FRAMEBUFFER,count[0]);
            glGenTextures(1,count,0);
            glBindTexture(GL_TEXTURE_2D,count[0]);
            glTexStorage2D(GL_TEXTURE_2D,1,GL_RGBA8,w,h);
            glFramebufferTexture2D(GL_FRAMEBUFFER,GL_COLOR_ATTACHMENT0,GL_TEXTURE_2D,count[0],0);
            glBindTexture(GL_TEXTURE_2D,0);
            glGenRenderbuffers(1,count,0);
            glBindRenderbuffer(GL_RENDERBUFFER,count[0]);
            glRenderbufferStorage(GL_RENDERBUFFER,GL_DEPTH_COMPONENT24,w,h);
            glFramebufferRenderbuffer(GL_FRAMEBUFFER,GL_DEPTH_ATTACHMENT,GL_RENDERBUFFER,count[0]);
            glDrawBuffers(1,new int[]{GL_COLOR_ATTACHMENT0},0);
            check(glCheckFramebufferStatus(GL_FRAMEBUFFER)==GL_FRAMEBUFFER_COMPLETE,"framebuffer");
            android.util.Log.i("ZamerPlan","P91 compiling");
            int p=glCreateProgram();
            glAttachShader(p,shader(assets,GL_VERTEX_SHADER,"preview.vert"));
            glAttachShader(p,shader(assets,GL_FRAGMENT_SHADER,"preview.frag"));
            glLinkProgram(p);
            glGetProgramiv(p,GL_LINK_STATUS,count,0);
            check(count[0]!=0,glGetProgramInfoLog(p));
            int[] body=scene.upload(scene.body,scene.bodyCount);
            scene.releaseCpuGeometry();
            int maps=scene.textures.upload();
            scene.textures.releasePixels();
            glUseProgram(p);
            set(p,"projectMode",1);set(p,"projectPlanView",1);set(p,"projectTopView",wall?0:1);
            set(p,"projectElevationView",wall?1:0);
            set(p,"gameMaterials",18);set(p,"aoMode",2);
            float[] camera=wall?scene.elevation:scene.topPlan;
            if(wall){
                float[] e=camera;
                glUniform4f(glGetUniformLocation(p,"elevationFrame"),e[0],e[1],e[2],e[3]);
                glUniform4f(glGetUniformLocation(p,"elevationBounds"),e[4],e[5],e[6],e[7]);
                glUniform1f(glGetUniformLocation(p,"elevationDepth"),e[8]+e[9]);
                glUniform3f(glGetUniformLocation(p,"cameraEye"),e[0]+e[6]*e[8],e[5]*.5f,e[1]+e[7]*e[8]);
                glUniform1f(glGetUniformLocation(p,"aspect"),e[4]/e[5]);
                glUniform1f(glGetUniformLocation(p,"projectOrthoHalf"),e[5]*.5f);
            }else{
                glUniform3f(glGetUniformLocation(p,"cameraEye"),camera[0],scene.height+5,camera[1]);
                glUniform1f(glGetUniformLocation(p,"aspect"),camera[2]/camera[3]);
                glUniform1f(glGetUniformLocation(p,"projectOrthoHalf"),camera[3]*.5f);
            }
            // Keep each sampler type on a distinct unit even for inactive lighting paths.
            set(p,"giVolume",1);
            for(String key:new String[]{"referenceBase","referenceNormal","referenceOrm","reflectionMap"})set(p,key,2);
            glActiveTexture(GL_TEXTURE2);
            glBindTexture(GL_TEXTURE_2D_ARRAY,maps);
            set(p,"projectTexturesReady",maps==0?0:1);
            byte[] scan=read(assets,"room_scan.rgba");
            check(scan.length==512*512*4*3,"room scan");
            ByteBuffer data=ByteBuffer.allocateDirect(scan.length);
            data.put(scan).rewind();
            glActiveTexture(GL_TEXTURE3);
            glGenTextures(1,count,0);
            glBindTexture(GL_TEXTURE_2D_ARRAY,count[0]);
            glTexParameteri(GL_TEXTURE_2D_ARRAY,GL_TEXTURE_MIN_FILTER,GL_LINEAR_MIPMAP_LINEAR);
            glTexParameteri(GL_TEXTURE_2D_ARRAY,GL_TEXTURE_MAG_FILTER,GL_LINEAR);
            glTexImage3D(GL_TEXTURE_2D_ARRAY,0,GL_RGBA8,512,512,3,0,GL_RGBA,GL_UNSIGNED_BYTE,data);
            glGenerateMipmap(GL_TEXTURE_2D_ARRAY);
            set(p,"roomMap",3);set(p,"roomMapsReady",1);set(p,"roomScanReady",1);
            glViewport(0,0,w,h);
            glDisable(GL_SCISSOR_TEST);
            glEnable(GL_DEPTH_TEST);
            glDepthFunc(GL_LEQUAL);
            glClearDepthf(1f);
            android.util.Log.i("ZamerPlan","GPU "+glGetString(GL_RENDERER)+" "+w+"x"+h+" vertices "+scene.bodyCount+" camera "+java.util.Arrays.toString(camera));
            glClearColor(0,0,0,0);
            glClear(GL_COLOR_BUFFER_BIT|GL_DEPTH_BUFFER_BIT);
            android.util.Log.i("ZamerPlan","P91 drawing");
            if(wall){
                // Wall, openings and furniture share the same depth buffer.
                ProjectSceneAdapter.drawRange(body,0,scene.bodyCount);
                byte[] frame=new byte[w*h*4];
                copy(ByteBuffer.allocateDirect(32*w*4).order(ByteOrder.nativeOrder()),frame,0,w,h);
                android.util.Log.i("ZamerPlan","P91 elevation "+w+"x"+h);
                return frame;
            }
            // The first layer never contains a movable item. The second is
            // an atlas of isolated P91 renders, in scene object order.
            int[] starts=scene.objectStarts;
            int n=starts.length-1,grid=(int)Math.ceil(Math.sqrt(n));
            int bytes=w*h*4;
            byte[] rgba=new byte[bytes*(n==0?1:2)];
            ByteBuffer pixels=ByteBuffer.allocateDirect(32*w*4).order(ByteOrder.nativeOrder());
            ProjectSceneAdapter.drawRange(body,0,starts[0]);
            ProjectSceneAdapter.drawRange(body,starts[n],scene.bodyCount-starts[n]);
            copy(pixels,rgba,0,w,h);
            if(n>0){
                int tw=w/grid,th=h/grid;
                check(tw>=4&&th>=4,"object atlas");
                glClear(GL_COLOR_BUFFER_BIT|GL_DEPTH_BUFFER_BIT);
                glUniform1f(glGetUniformLocation(p,"aspect"),1f);
                org.json.JSONArray bounds=root.getJSONArray("bounds"),objects=root.getJSONArray("objects");
                double ox=(bounds.getDouble(0)+bounds.getDouble(2))*.5;
                double oz=(bounds.getDouble(1)+bounds.getDouble(3))*.5;
                for(int i=0;i<n;i++){
                    JSONObject o=objects.getJSONObject(i);
                    org.json.JSONArray c=o.getJSONArray("center"),s=o.getJSONArray("size");
                    float half=(float)(Math.hypot(s.getDouble(0),s.getDouble(2))*.00055+.02);
                    glViewport((i%grid)*tw,h-(i/grid+1)*th,tw,th);
                    glUniform3f(glGetUniformLocation(p,"cameraEye"),(float)((c.getDouble(0)-ox)*.001),scene.height+5,(float)((c.getDouble(1)-oz)*.001));
                    glUniform1f(glGetUniformLocation(p,"projectOrthoHalf"),half);
                    ProjectSceneAdapter.drawRange(body,starts[i],starts[i+1]-starts[i]);
                }
                copy(pixels,rgba,bytes,w,h);
            }
            return rgba;
        }finally{
            eglMakeCurrent(d,EGL_NO_SURFACE,EGL_NO_SURFACE,EGL_NO_CONTEXT);
            if(surface!=EGL_NO_SURFACE)eglDestroySurface(d,surface);
            if(ctx!=EGL_NO_CONTEXT)eglDestroyContext(d,ctx);
            eglReleaseThread();
            // The default EGL display is shared with the host. Do not terminate it.
        }
    }
}
