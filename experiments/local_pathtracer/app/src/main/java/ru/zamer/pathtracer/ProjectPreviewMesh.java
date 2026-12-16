package ru.zamer.pathtracer;

import org.json.JSONArray;
import org.json.JSONObject;
import java.nio.*;
import java.util.*;

/** Measured project, not the fixed demo room. X/Z = plan X/Y, Y = height, metres. */
final class ProjectPreviewMesh {
    private static final int MAX=600000;
    private static final double EPS=1e-8;
    private float[] data=new float[4096];
    private int used;
    static final int STRIDE=16;
    private float finish, moduleX=1,moduleY=1, joint, stagger;
    private double anchorX,anchorZ,offsetX,offsetZ,cos=1,sin;
    private boolean wallUV;
    private double wallStart,wallMirror=1;
    int count(){return used/STRIDE;}
    FloatBuffer buffer(){
        FloatBuffer f=ByteBuffer.allocateDirect(used*4).order(ByteOrder.nativeOrder()).asFloatBuffer();
        f.put(data,0,used);f.flip();return f;
    }
    private void vertex(float[] p,float[] n,float[] c){
        if(count()>=MAX)throw new IllegalArgumentException("Слишком сложная сцена");
        if(used+STRIDE>data.length)data=Arrays.copyOf(data,Math.min(MAX*STRIDE,data.length*2));
        for(float x:p)data[used++]=x;for(float x:n)data[used++]=x;for(float x:c)data[used++]=x;
        double dx=p[0]-anchorX,dz=p[2]-anchorZ;
        data[used++]=(float)(wallUV?wallMirror*(dx*cos+dz*sin+wallStart+offsetX):dx*cos+dz*sin-offsetX);
        data[used++]=(float)(wallUV?p[1]-offsetZ:-dx*sin+dz*cos-offsetZ);
        data[used++]=finish;data[used++]=moduleX;data[used++]=moduleY;data[used++]=joint;data[used++]=stagger;
    }
    private static float linear(int c){
        float s=c/255f;return s<=.04045f?s/12.92f:(float)Math.pow((s+.055f)/1.055f,2.4);
    }
    private static float[] rgb(int c){return new float[]{linear((c>>>16)&255),linear((c>>>8)&255),linear(c&255)};}
    private static float m(double v){return (float)(v*.001);}
    private static float[] p(float x,float y,float z){return new float[]{x,y,z};}
    private void tri(float[] a,float[] b,float[] c,float[] n,float[] color){
        vertex(a,n,color);vertex(b,n,color);vertex(c,n,color);
    }
    private void box(float x,float z,float bottom,float width,float height,float depth,float angle,float[] color){
        box(x,z,bottom,width,height,depth,angle,color,null);
    }
    private void box(float x,float z,float bottom,float width,float height,float depth,float angle,float[] color,JSONObject wall){
        float ca=(float)Math.cos(angle),sa=(float)Math.sin(angle);
        float[][] v=new float[8][];
        for(int i=0;i<8;i++){
            float u=(i&1)==0?-width/2:width/2,w=(i&4)==0?-depth/2:depth/2;
            v[i]=p(x+ca*u-sa*w,bottom+((i&2)==0?0:height),z+sa*u+ca*w);
        }
        int[][] faces={{0,2,3,1},{4,5,7,6},{0,4,6,2},{1,3,7,5},{0,1,5,4},{2,6,7,3}};
        float[][] normals={{0,0,-1},{0,0,1},{-1,0,0},{1,0,0},{0,-1,0},{0,1,0}};
        for(int i=0;i<6;i++){
            float[] n=normals[i],r=p(ca*n[0]-sa*n[2],n[1],sa*n[0]+ca*n[2]);
            float[] faceColor=color;
            if(wall!=null&&i<2){
                JSONObject layer=wallLayer(wall,i==0?-1:1);
                if(layer!=null){
                    faceColor=rgb((int)layer.optLong("color",wall.optLong("color",0xffd5c9b8L)));
                    if(layer.optBoolean("tileEnabled",false)){
                        JSONArray size=layer.optJSONArray("tileSize"),offset=layer.optJSONArray("tileOffset");
                        if(size!=null&&size.length()==2&&offset!=null&&offset.length()==2){
                            boolean rotated=layer.optBoolean("tileRotated",false);
                            moduleX=Math.max(.020f,m(size.optDouble(rotated?1:0,300)));
                            moduleY=Math.max(.020f,m(size.optDouble(rotated?0:1,300)));
                            joint=Math.max(0,Math.min(Math.min(moduleX,moduleY)*.3f,m(layer.optDouble("grout",2))));
                            anchorX=x;anchorZ=z;cos=ca;sin=sa;
                            wallStart=wall.optDouble("textureStart",0)*.001+width*.5;
                            offsetX=offset.optDouble(0,0)*.001;offsetZ=offset.optDouble(1,0)*.001;
                            wallMirror=layer.optBoolean("tileMirrored",false)?-1:1;
                            wallUV=true;finish=1;stagger=0;
                            faceColor=rgb((int)layer.optLong("tileTint",layer.optLong("color",0xffd5c9b8L)));
                        }
                    }
                }
            }
            int[] f=faces[i];tri(v[f[0]],v[f[1]],v[f[2]],r,faceColor);tri(v[f[0]],v[f[2]],v[f[3]],r,faceColor);
            if(wall!=null){wallUV=false;finish=0;}
        }
    }
    // Dart sideSign is the cross product of wall direction and room offset:
    // +1 corresponds to local +Z, -1 to local -Z. Never copy a room finish
    // onto an opposite face with no matching room layer.
    private static JSONObject wallLayer(JSONObject wall,int side){
        JSONArray layers=wall.optJSONArray("finishes");
        if(layers==null)return null;
        for(int i=0;i<layers.length();i++){
            JSONObject layer=layers.optJSONObject(i);
            if(layer!=null&&layer.optInt("side",0)==side)return layer;
        }
        return null;
    }
    private static double cross(float[] a,float[] b,float[] c){
        return ((double)b[0]-a[0])*(c[2]-a[2])-((double)b[2]-a[2])*(c[0]-a[0]);
    }
    private static boolean inside(float[] p,float[] a,float[] b,float[] c){
        return cross(a,b,p)>=-EPS&&cross(b,c,p)>=-EPS&&cross(c,a,p)>=-EPS;
    }
    private static boolean same(float[] a,float[] b){return Math.abs(a[0]-b[0])<1e-6&&Math.abs(a[2]-b[2])<1e-6;}
    /** Ear clipping supports concave simple polygons and either winding. */
    private void floor(JSONArray polygon,double ox,double oz,float y,float[] color,boolean ceiling)throws Exception{
        if(polygon.length()>512)throw new IllegalArgumentException("Контур превышает 512 вершин");
        ArrayList<float[]> pts=new ArrayList<>();
        for(int i=0;i<polygon.length();i++){
            JSONArray q=polygon.getJSONArray(i);float[] v=p(m(q.getDouble(0)-ox),y,m(q.getDouble(1)-oz));
            if(pts.isEmpty()||!same(pts.get(pts.size()-1),v))pts.add(v);
        }
        if(pts.size()>1&&same(pts.get(0),pts.get(pts.size()-1)))pts.remove(pts.size()-1);
        boolean removed=true;
        while(removed&&pts.size()>3){
            removed=false;
            for(int i=0;i<pts.size();i++)if(Math.abs(cross(pts.get((i+pts.size()-1)%pts.size()),pts.get(i),pts.get((i+1)%pts.size())))<=EPS){
                pts.remove(i);removed=true;break;
            }
        }
        if(pts.size()<3)throw new IllegalArgumentException("Вырожденный контур");
        double area=0;for(int i=0;i<pts.size();i++){float[] a=pts.get(i),b=pts.get((i+1)%pts.size());area+=(double)a[0]*b[2]-(double)a[2]*b[0];}
        if(Math.abs(area)<=EPS)throw new IllegalArgumentException("Нулевая площадь");
        if(area<0)Collections.reverse(pts);
        float[] n=p(0,ceiling?-1:1,0);
        while(pts.size()>3){
            boolean ear=false;
            for(int i=0;i<pts.size();i++){
                int prev=(i+pts.size()-1)%pts.size(),next=(i+1)%pts.size();
                float[] a=pts.get(prev),b=pts.get(i),c=pts.get(next);
                if(cross(a,b,c)<=EPS)continue;
                boolean hit=false;
                for(int j=0;j<pts.size();j++)if(j!=prev&&j!=i&&j!=next&&inside(pts.get(j),a,b,c)){hit=true;break;}
                if(hit)continue;
                if(ceiling)tri(a,b,c,n,color);else tri(a,c,b,n,color);
                pts.remove(i);ear=true;break;
            }
            if(!ear)throw new IllegalArgumentException("Не удалось разбить контур");
        }
        if(ceiling)tri(pts.get(0),pts.get(1),pts.get(2),n,color);
        else tri(pts.get(0),pts.get(2),pts.get(1),n,color);
    }
    private void floorFinish(JSONObject f,double ox,double oz)throws Exception{
        String mode=f.optString("mode","none");
        finish="tile".equals(mode)?1:"laminate".equals(mode)?2:0;
        // The herringbone layout is not a rectangular grid. Do not invent seams.
        if(finish==2&&"herringbone".equals(f.optString("laminatePattern")))finish=0;
        if(finish==0)return;
        boolean tile=finish==1;
        JSONArray anchor=f.getJSONArray("anchor"),size=f.getJSONArray(tile?"tileSize":"plankSize");
        JSONArray offset=f.getJSONArray(tile?"tileOffset":"laminateOffset");
        anchorX=(anchor.getDouble(0)-ox)*.001;anchorZ=(anchor.getDouble(1)-oz)*.001;
        moduleX=Math.max(.005f,m(size.getDouble(0)));moduleY=Math.max(.005f,m(size.getDouble(1)));
        offsetX=offset.getDouble(0)*.001;offsetZ=offset.getDouble(1)*.001;
        double angle=Math.toRadians(f.optDouble("directionDeg",0)+(tile&&"diagonal".equals(f.optString("tilePattern"))?45:0));
        cos=Math.cos(angle);sin=Math.sin(angle);
        joint=tile?Math.max(0,Math.min(Math.min(moduleX,moduleY)*.3f,m(f.optDouble("grout",2)))):.0012f;
        String layout=f.optString("laminateOffsetMode");
        stagger=tile?0:"half".equals(layout)?.5f:"third".equals(layout)?1f/3f:0;
    }
    static final class Scene {
        final ProjectPreviewMesh body,roof;final float radius,height;
        Scene(ProjectPreviewMesh body,ProjectPreviewMesh roof,float radius,float height){
            this.body=body;this.roof=roof;this.radius=radius;this.height=height;
        }
    }
    static Scene fromJson(JSONObject root)throws Exception{
        if(root.getInt("version")!=1||!"mm".equals(root.getString("units"))||
           !"planXZ_heightY".equals(root.getString("axes")))throw new IllegalArgumentException("Неверная версия сцены");
        JSONArray bounds=root.getJSONArray("bounds");
        double ox=(bounds.getDouble(0)+bounds.getDouble(2))/2,oz=(bounds.getDouble(1)+bounds.getDouble(3))/2;
        float radius=Math.max(1,m(Math.hypot(bounds.getDouble(2)-bounds.getDouble(0),bounds.getDouble(3)-bounds.getDouble(1))*.5));
        ProjectPreviewMesh body=new ProjectPreviewMesh(),roof=new ProjectPreviewMesh();
        float height=1;
        JSONArray floors=root.getJSONArray("floors");
        for(int i=0;i<floors.length();i++){
            JSONObject f=floors.getJSONObject(i);
            float h=m(f.getDouble("ceilingHeight"));height=Math.max(height,h);
            body.floorFinish(f,ox,oz);
            body.floor(f.getJSONArray("polygon"),ox,oz,0,rgb((int)f.optLong("tint",0xffb49a7bL)),false);
            body.finish=0;
            roof.floor(f.getJSONArray("polygon"),ox,oz,h,rgb((int)f.optLong("ceilingColor",0xffeeeeeeL)),true);
        }
        JSONArray walls=root.getJSONArray("walls");
        for(int i=0;i<walls.length();i++){
            JSONObject w=walls.getJSONObject(i);JSONArray c=w.getJSONArray("center");
            float bottom=m(w.getDouble("bottom")),h=m(w.getDouble("height"));height=Math.max(height,bottom+h);
            body.box(m(c.getDouble(0)-ox),m(c.getDouble(1)-oz),bottom,m(w.getDouble("length")),h,
                m(w.getDouble("thickness")),(float)w.getDouble("angleRad"),rgb((int)w.optLong("color",0xffd5c9b8L)),w);
        }
        JSONArray objects=root.getJSONArray("objects");
        for(int i=0;i<objects.length();i++){
            JSONObject o=objects.getJSONObject(i);JSONArray c=o.getJSONArray("center"),s=o.getJSONArray("size");
            float bottom=m(o.getDouble("elevation")),h=m(s.getDouble(1));height=Math.max(height,bottom+h);
            body.box(m(c.getDouble(0)-ox),m(c.getDouble(1)-oz),bottom,m(s.getDouble(0)),h,m(s.getDouble(2)),
                (float)o.getDouble("angleRad"),rgb(0xffa58d76));
        }
        if(body.count()==0)throw new IllegalArgumentException("Пустая сцена");
        return new Scene(body,roof,Math.max(radius,height*.5f),height);
    }
}
