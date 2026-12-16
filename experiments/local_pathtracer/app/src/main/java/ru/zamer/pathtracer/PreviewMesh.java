package ru.zamer.pathtracer;

import android.opengl.GLES30;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.FloatBuffer;
import java.util.ArrayList;

/** Rasterizes the exact packed GLB triangles and the analytic room shell. */
final class PreviewMesh {
    private static final float[] WALL={.75f,.68f,.58f}, OAK={.40f,.23f,.11f}, FABRIC={.48f,.35f,.23f};
    int vao,vbo,count,boxVao,boxVbo,boxCount,hdVao,hdVbo,hdCount,hdTriangles;
    int refVao,refVbo,refCount,refTriangles;
    int detailVao,detailVbo,detailCount;
    private static final int STRIDE=11;
    private static final int BATCH=384; // P87: 128 complete triangles, finer conservative culling
    private float[][] hdBounds,refBounds,normalBounds;
    int submittedTriangles,culledTriangles,drawCalls;
    private static float[][] bounds(FloatBuffer f,int stride,int count){
        float[][] result=new float[(count+BATCH-1)/BATCH][6];
        for(int i=0;i<result.length;i++){
            float[] b=result[i];
            java.util.Arrays.fill(b,0,3,Float.POSITIVE_INFINITY);
            java.util.Arrays.fill(b,3,6,Float.NEGATIVE_INFINITY);
            for(int v=i*BATCH;v<Math.min(count,(i+1)*BATCH);v++){
                for(int k=0;k<3;k++){
                    float value=f.get(v*stride+k);
                    b[k]=Math.min(b[k],value);b[k+3]=Math.max(b[k+3],value);
                }
            }
        }
        return result;
    }
    void drawVisible(boolean reference,FrustumCull frustum){
        drawBatches(reference?refVao:hdVao,reference?refCount:hdCount,reference?refBounds:hdBounds,frustum);
    }
    void drawNormalVisible(FrustumCull frustum){
        drawBatches(vao,count,normalBounds,frustum);
    }
    private void drawBatches(int handle,int n,float[][] groups,FrustumCull frustum){
        submittedTriangles=culledTriangles=drawCalls=0;
        GLES30.glBindVertexArray(handle);
        if(groups==null){
            GLES30.glDrawArrays(GLES30.GL_TRIANGLES,0,n);
            submittedTriangles=n/3;drawCalls=1;
        }else{
            int start=-1;
            for(int i=0;i<=groups.length;i++){
                boolean visible=i<groups.length&&frustum.visible(groups[i]);
                if(visible){if(start<0)start=i*BATCH;}
                else if(start>=0){
                    int end=Math.min(n,i*BATCH);
                    GLES30.glDrawArrays(GLES30.GL_TRIANGLES,start,end-start);
                    submittedTriangles+=(end-start)/3;drawCalls++;
                    start=-1;
                }
            }
            culledTriangles=n/3-submittedTriangles;
        }
        GLES30.glBindVertexArray(0);
    }
    private static void vertex(ArrayList<Float> dst,float[] p,float[] n,float[] c,float id){
        for(float x:p)dst.add(x);
        for(float x:n)dst.add(x);
        for(float x:c)dst.add(x);
        dst.add(id);
        dst.add(id);
    }
    private static void box(ArrayList<Float> dst,float x,float y,float z,float X,float Y,float Z,float[] c,float id){
        float[][] p={{x,y,z},{X,y,z},{X,Y,z},{x,Y,z},{x,y,Z},{X,y,Z},{X,Y,Z},{x,Y,Z}};
        int[][] faces={{0,3,2,1},{4,5,6,7},{0,4,7,3},{1,2,6,5},{0,1,5,4},{3,7,6,2}};
        float[][] ns={{0,0,-1},{0,0,1},{-1,0,0},{1,0,0},{0,-1,0},{0,1,0}};
        for(int i=0;i<6;i++)for(int k:new int[]{0,1,2,0,2,3})vertex(dst,p[faces[i][k]],ns[i],c,id);
    }
    private static float[] col(float a,float b,float c){return new float[]{a,b,c};}
    private static float[] scale(float[] c,float a){return col(c[0]*a,c[1]*a,c[2]*a);}
    private static void room(ArrayList<Float> d){
        box(d,-2.6f,-.12f,-2.1f,2.6f,0,2.1f,OAK,1);
        box(d,-2.6f,2.7f,-2.1f,2.6f,2.82f,2.1f,col(.82f,.82f,.82f),2);
        box(d,-2.6f,0,-2.1f,-2.5f,2.7f,2.1f,WALL,2);
        box(d,2.5f,0,-2.1f,2.6f,2.7f,2.1f,WALL,2);
        box(d,-2.5f,0,2,2.5f,2.7f,2.1f,WALL,2);
        box(d,-2.5f,0,-2.1f,-.9f,2.7f,-2,WALL,2);
        box(d,.9f,0,-2.1f,2.5f,2.7f,-2,WALL,2);
        box(d,-.9f,0,-2.1f,.9f,.85f,-2,WALL,2);
        box(d,-.9f,2.25f,-2.1f,.9f,2.7f,-2,WALL,2);
        box(d,-.025f,.85f,-2.07f,.025f,2.25f,-1.98f,col(.12f,.12f,.12f),2);
        box(d,-.9f,1.52f,-2.07f,.9f,1.57f,-1.98f,col(.12f,.12f,.12f),2);
        box(d,-1.95f,.002f,-.82f,.65f,.015f,1.03f,col(.53f,.49f,.42f),4);
    }
    private static void furniture(ArrayList<Float> d){
        box(d,-2.1f,.10f,-1.8f,.35f,.38f,-.88f,FABRIC,3);
        box(d,-2.1f,.38f,-1.8f,-1.88f,.75f,-.88f,FABRIC,3);
        box(d,.13f,.38f,-1.8f,.35f,.75f,-.88f,FABRIC,3);
        for(int i=0;i<3;i++){
            float x=-1.87f+i*.67f;
            box(d,x,.38f,-1.56f,x+.65f,.52f,-.9f,scale(FABRIC,1.14f),3);
            box(d,x,.52f,-1.78f,x+.65f,.88f,-1.56f,scale(FABRIC,1.08f),3);
        }
        box(d,-1.55f,.43f,-.46f,.05f,.49f,.40f,OAK,5);
        for(int i=0;i<4;i++){
            float x=i%2==0?-1.48f:-.10f,z=i<2?-.39f:.30f;
            box(d,x,.015f,z,x+.045f,.43f,z+.045f,col(.035f,.035f,.035f),5);
        }
        box(d,1.45f,.09f,-1.90f,2.37f,1.06f,-.95f,col(.46f,.29f,.15f),5);
        box(d,1.42f,1.06f,-1.94f,2.40f,1.12f,-.91f,col(.14f,.12f,.10f),5);
        box(d,1.45f,.25f,-.95f,2.37f,.96f,-.93f,col(.56f,.42f,.26f),5);
        box(d,1.88f,.65f,-.93f,1.94f,.83f,-.90f,col(.06f,.06f,.06f),5);
    }
    void load(ByteBuffer packed,int triangles){
        ArrayList<Float> shell=new ArrayList<>();room(shell);
        ArrayList<Float> boxes=new ArrayList<>(shell);furniture(boxes);
        int[] boxIds=upload(boxes, null,0,6);
        boxVao=boxIds[0];boxVbo=boxIds[1];boxCount=boxIds[2];
        int[] ids=upload(shell,packed,triangles,6);
        vao=ids[0];vbo=ids[1];count=ids[2];
    }
    void loadHd(ByteBuffer packed,int triangles){
        ArrayList<Float> shell=new ArrayList<>();room(shell);
        int[] ids=upload(shell,packed,triangles,9);
        hdVao=ids[0];hdVbo=ids[1];hdCount=ids[2];hdTriangles=triangles;
    }
    void drawHd(){
        GLES30.glBindVertexArray(hdVao);
        GLES30.glDrawArrays(GLES30.GL_TRIANGLES,0,hdCount);
        GLES30.glBindVertexArray(0);
    }
    void loadReference(ByteBuffer packed,int triangles){
        ArrayList<Float> shell=new ArrayList<>();room(shell);
        // Keep a simple coffee table for context; reference assets are sofa and cabinet.
        box(shell,-1.35f,.445f,-.15f,.05f,.51f,.65f,OAK,5);
        for(int i=0;i<4;i++){
            float x=i%2==0?-1.27f:-.06f,z=i<2?-.08f:.53f;
            box(shell,x,.015f,z,x+.055f,.445f,z+.055f,col(.045f,.045f,.045f),7);
        }
        int stride=13,size=(shell.size()/STRIDE+triangles*3)*stride;
        FloatBuffer f=ByteBuffer.allocateDirect(size*4).order(ByteOrder.nativeOrder()).asFloatBuffer();
        for(int i=0;i<shell.size();i+=STRIDE){
            for(int k=0;k<STRIDE;k++)f.put(shell.get(i+k));
            f.put(0).put(0);
        }
        for(int i=0;i<triangles*3*stride;i++)f.put(packed.getFloat());
        f.flip();
        refBounds=bounds(f,stride,size/stride);
        int[] va=new int[1],vb=new int[1];
        GLES30.glGenVertexArrays(1,va,0);GLES30.glGenBuffers(1,vb,0);
        GLES30.glBindVertexArray(va[0]);GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,vb[0]);
        GLES30.glBufferData(GLES30.GL_ARRAY_BUFFER,size*4,f,GLES30.GL_STATIC_DRAW);
        for(int i=0;i<6;i++){
            GLES30.glEnableVertexAttribArray(i);
            GLES30.glVertexAttribPointer(i,i<3?3:i==5?2:1,GLES30.GL_FLOAT,false,stride*4,i==5?44:i==4?40:i*12);
        }
        GLES30.glBindVertexArray(0);GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,0);
        int err=GLES30.glGetError();
        if(err!=0){GLES30.glDeleteVertexArrays(1,va,0);GLES30.glDeleteBuffers(1,vb,0);throw new IllegalStateException("Reference VBO "+err);}
        refVao=va[0];refVbo=vb[0];refCount=size/stride;refTriangles=triangles;
    }
    void loadRoomDetails(String source){
        ArrayList<Float> vertices=new ArrayList<>();
        int count=0;
        for(String line:source.split("\\r?\\n")){
            line=line.trim();
            if(line.isEmpty()||line.startsWith("#"))continue;
            String[] v=line.split(",");
            if(v.length!=11)throw new IllegalArgumentException("Room detail columns");
            float[] a=new float[10];
            for(int i=0;i<10;i++){
                a[i]=Float.parseFloat(v[i+1]);
                if(!Float.isFinite(a[i]))throw new IllegalArgumentException("Room detail finite");
            }
            if(a[0]>=a[3]||a[1]>=a[4]||a[2]>=a[5])throw new IllegalArgumentException("Room detail bounds");
            box(vertices,a[0],a[1],a[2],a[3],a[4],a[5],col(a[6],a[7],a[8]),a[9]);
            count++;
        }
        if(count==0||count>128)throw new IllegalArgumentException("Room detail count");
        int[] ids=upload(vertices,null,0,0);
        detailVao=ids[0];detailVbo=ids[1];detailCount=ids[2];
    }
    void drawRoomDetails(){
        if(detailVao==0)return;
        GLES30.glBindVertexArray(detailVao);
        GLES30.glDrawArrays(GLES30.GL_TRIANGLES,0,detailCount);
        GLES30.glBindVertexArray(0);
    }
    void drawReference(){
        GLES30.glBindVertexArray(refVao);
        GLES30.glDrawArrays(GLES30.GL_TRIANGLES,0,refCount);
        GLES30.glBindVertexArray(0);
    }
    private static float[] vec(ByteBuffer b,int off){
        return col(b.getFloat(off),b.getFloat(off+4),b.getFloat(off+8));
    }
    private static float[] add(float[] a,float[] b){return col(a[0]+b[0],a[1]+b[1],a[2]+b[2]);}
    private int[] upload(ArrayList<Float> prefix,ByteBuffer mesh,int triangles,int surfaceKind){
        int size=prefix.size()+triangles*3*STRIDE;
        FloatBuffer f=ByteBuffer.allocateDirect(size*4).order(ByteOrder.nativeOrder()).asFloatBuffer();
        for(float value:prefix)f.put(value);
        if(mesh!=null)for(int i=0;i<triangles;i++){
            int off=i*7*16;
            float[] a=vec(mesh,off),b=add(a,vec(mesh,off+16)),c=add(a,vec(mesh,off+32));
            float[][] p={a,b,c};float[] rgb=vec(mesh,off+96);
            for(int j=0;j<3;j++){
                f.put(p[j]);f.put(vec(mesh,off+(3+j)*16));f.put(rgb);f.put(surfaceKind);f.put(mesh.getFloat(off+108));
            }
        }
        f.flip();
        if(surfaceKind==9)hdBounds=bounds(f,STRIDE,size/STRIDE);
        else if(surfaceKind==6&&mesh!=null)normalBounds=bounds(f,STRIDE,size/STRIDE);
        int[] va=new int[1],vb=new int[1];
        GLES30.glGenVertexArrays(1,va,0);GLES30.glGenBuffers(1,vb,0);
        GLES30.glBindVertexArray(va[0]);
        GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,vb[0]);
        GLES30.glBufferData(GLES30.GL_ARRAY_BUFFER,size*4,f,GLES30.GL_STATIC_DRAW);
        for(int i=0;i<5;i++){
            GLES30.glEnableVertexAttribArray(i);
            GLES30.glVertexAttribPointer(i,i>=3?1:3,GLES30.GL_FLOAT,false,STRIDE*4,i==4?40:i*12);
        }
        GLES30.glBindVertexArray(0);GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,0);
        int err=GLES30.glGetError();
        if(err!=GLES30.GL_NO_ERROR)throw new IllegalStateException("Preview GL 0x"+Integer.toHexString(err));
        return new int[]{va[0],vb[0],size/STRIDE};
    }
    void draw(boolean glb){
        GLES30.glBindVertexArray(glb?vao:boxVao);
        GLES30.glDrawArrays(GLES30.GL_TRIANGLES,0,glb?count:boxCount);
        GLES30.glBindVertexArray(0);
    }
}
