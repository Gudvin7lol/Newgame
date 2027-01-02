package ru.zamer.pathtracer;

import android.content.res.AssetManager;
import org.json.JSONArray;
import org.json.JSONObject;
import java.nio.*;
import java.util.*;

/** Measured project, not the fixed demo room. X/Z = plan X/Y, Y = height, metres. */
final class ProjectPreviewMesh {
    private static final double EPS=1e-8;
    private final VertexPages pages=new VertexPages(ProjectPreviewMesh.STRIDE);
    private int used;
    static final int STRIDE=16;
    private float finish, moduleX=1,moduleY=1, joint, stagger;
    private double anchorX,anchorZ,offsetX,offsetZ,cos=1,sin;
    private boolean wallUV;
    private float modelU,modelV;
    private double wallStart,wallMirror=1;
    // Signed displacement of the two ends per metre of transverse offset.
    private double joinStart,joinEnd;
    private static final class End {
        final double x,z,half,length,low,high;
        final int index;
        End(double x,double z,double half,double length,double low,double high,int index){
            this.x=x;this.z=z;this.half=half;this.length=length;this.index=index;
            this.low=low;this.high=high;
        }
    }
    // Return the slope for a mitre at a given elevation. Never extend the
    // branch of a T or X across a continuous host wall.
    private static double slope(End a,List<End> joint,double y) {
        End b=null;
        for(End e:joint){
            if(e==a || y<e.low || y>=e.high)continue;
            if(b!=null)return 0;
            b=e;
        }
        if(b==null)return 0;
        double cross=a.x*b.z-a.z*b.x,dot=a.x*b.x+a.z*b.z;
        if(Math.abs(cross)<.15)return 0;
        double da=(dot*a.half+b.half)/cross;
        double reach=Math.hypot(da,a.half);
        if(!Double.isFinite(reach)||reach>8*Math.max(a.half,b.half))return 0;
        return da/a.half;
    }
    // A short pier beside a doorway may be narrower than the inside cut.
    // Limit only the inward displacement so its outer corner stays closed.
    private static double shift(double transverse,double slope,double width,boolean start){
        double delta=transverse*slope;
        return start?Math.min(delta,.48*width):Math.max(delta,-.48*width);
    }
    private static void cuts(TreeSet<Double> levels,List<End> joint,End a){
        for(End e:joint){
            if(e.low>a.low+.01 && e.low<a.high-.01)levels.add(e.low);
            if(e.high>a.low+.01 && e.high<a.high-.01)levels.add(e.high);
        }
    }
    private static void walls(ProjectPreviewMesh body,JSONArray walls,double ox,double oz,int[] starts)throws Exception{
        List<List<End>> links=new ArrayList<>();
        Map<String,List<End>> joints=new HashMap<>();
        End[] ends=new End[walls.length()*2];
        for(int i=0;i<walls.length();i++){
            JSONObject wall=walls.getJSONObject(i);
            JSONArray c=wall.getJSONArray("center");
            double a=wall.getDouble("angleRad"),len=wall.getDouble("length"),half=wall.getDouble("thickness")*.5;
            double low=wall.getDouble("bottom"),high=low+wall.getDouble("height");
            for(int end=0;end<2;end++){
                double dx=Math.cos(a)*(1-2*end),dz=Math.sin(a)*(1-2*end);
                String k=Math.round(c.getDouble(0)-dx*len*.5)+":"+Math.round(c.getDouble(1)-dz*len*.5);
                List<End> joint=joints.computeIfAbsent(k,key->new ArrayList<>());
                int index=2*i+end;
                ends[index]=new End(dx,dz,half,len,low,high,index);
                joint.add(ends[index]);links.add(joint);
            }
        }
        for(int i=0;i<walls.length();i++){
            starts[i]=body.count();
            End a=ends[2*i],b=ends[2*i+1];
            if(a.half<=0||a.length<=0||a.high<=a.low)continue;
            JSONObject w=walls.getJSONObject(i);JSONArray c=w.getJSONArray("center");
            TreeSet<Double> levels=new TreeSet<>();
            levels.add(a.high);
            cuts(levels,links.get(a.index),a);cuts(levels,links.get(b.index),b);
            double low=a.low;
            for(double high:levels){
                double mid=(low+high)*.5;
                body.joinStart=slope(a,links.get(a.index),mid);
                body.joinEnd=slope(b,links.get(b.index),mid);
                body.box(m(c.getDouble(0)-ox),m(c.getDouble(1)-oz),m(low),m(a.length),m(high-low),
                    m(a.half*2),(float)w.getDouble("angleRad"),rgb(finishColor(w,"color",0xffd5c9b8)),w);
                low=high;
            }
        }
    }
    int count(){return used/STRIDE;}
    FloatBuffer buffer(){
        return pages.drain(used);
    }
    private void vertex(float[] p,float[] n,float[] c){
        float[] data=pages.writable(used);int at=used%pages.size;used+=STRIDE;
        for(float x:p)data[at++]=x;for(float x:n)data[at++]=x;for(float x:c)data[at++]=x;
        double dx=p[0]-anchorX,dz=p[2]-anchorZ;
        data[at++]=finish<-1.5f||stagger>1.24f&&stagger<1.27f?modelU:(float)(wallUV?wallMirror*(dx*cos+dz*sin+wallStart+offsetX):dx*cos+dz*sin-offsetX);
        data[at++]=finish<-1.5f||stagger>1.24f&&stagger<1.27f?modelV:(float)(wallUV?p[1]-offsetZ:-dx*sin+dz*cos-offsetZ);
        data[at++]=finish;data[at++]=moduleX;data[at++]=moduleY;data[at++]=joint;data[at++]=stagger;
    }
    // Positive tag below .5 is the scanned plaster/paint family, distinct
    // from tile (1), laminate (2), and GLB materials (negative tags).
    private void architecturalFinish(String material){
        String id=material.toLowerCase(java.util.Locale.ROOT);
        finish=0;
        if(id.contains("plaster")||id.contains("stucco")){finish=.25f;moduleX=1f;}
        else if(id.isEmpty()||id.equals("null")||id.contains("paint")){finish=.25f;moduleX=.32f;}
        if(finish>0){moduleY=1;joint=stagger=0;}
    }
    private static float linear(int c){
        float s=c/255f;return s<=.04045f?s/12.92f:(float)Math.pow((s+.055f)/1.055f,2.4);
    }
    // Legacy snapshots may still contain the unset-color sentinel (zero).
    // Do not mistake explicitly selected opaque black for an unset tint.
    private static int finishColor(JSONObject o,String key,int fallback){
        int c=(int)o.optLong(key,0L);return c==0?fallback:c;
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
            if(wall!=null)u+=(float)shift(w,(i&1)==0?joinStart:joinEnd,width,(i&1)==0);
            v[i]=p(x+ca*u-sa*w,bottom+((i&2)==0?0:height),z+sa*u+ca*w);
        }
        int[][] faces={{0,2,3,1},{4,5,7,6},{0,4,6,2},{1,3,7,5},{0,1,5,4},{2,6,7,3}};
        float[][] normals={{0,0,-1},{0,0,1},{-1,0,0},{1,0,0},{0,-1,0},{0,1,0}};
        for(int i=0;i<6;i++){
            float[] n=normals[i],r=p(ca*n[0]-sa*n[2],n[1],sa*n[0]+ca*n[2]);
            float[] faceColor=color;
            if(wall!=null){architecturalFinish(wall.optString("material",""));}
            if(wall!=null&&i<2){
                JSONObject layer=wallLayer(wall,i==0?-1:1);
                if(layer!=null){
                    architecturalFinish(layer.optString("material",wall.optString("material","")));
                    faceColor=rgb(finishColor(layer,"color",finishColor(wall,"color",0xffd5c9b8)));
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
                            faceColor=rgb(finishColor(layer,"tileTint",finishColor(layer,"color",0xffd5c9b8)));
                        }
                    }
                }
            }
            if(wall!=null && i==5){finish=0;faceColor=rgb(0xff393c40);}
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
        // Tag 3 uses the same rectangular +/-45 degree boards as herringbone_layout.dart.
        if(finish==2&&"herringbone".equals(f.optString("laminatePattern")))finish=3;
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
    private static float clamp(float value,float lo,float hi){return Math.max(lo,Math.min(hi,value));}
    // Transform an opening-local box to world space, using the same X/Z
    // convention as the wall mesh. All arguments here are in metres.
    private void localBox(float x,float z,float angle,float u,float v,float bottom,
                          float width,float height,float depth,float[] color){
        float ca=(float)Math.cos(angle),sa=(float)Math.sin(angle);
        box(x+ca*u-sa*v,z+sa*u+ca*v,bottom,width,height,depth,angle,color);
    }
    private void opening(JSONObject o,double ox,double oz,WalkActions actions,int id)throws Exception{
        String type=o.getString("type");
        boolean window="window".equals(type);
        if(!window&&!"door".equals(type))return;
        JSONArray center=o.getJSONArray("center");
        float x=m(center.getDouble(0)-ox),z=m(center.getDouble(1)-oz);
        float a=(float)o.getDouble("angleRad");
        float w=m(o.getDouble("width")),h=m(o.getDouble("height"));
        float bottom=window?Math.max(0,m(o.getDouble("sillHeight"))):0;
        float wall=m(o.optDouble("thickness",100));
        if(!Float.isFinite(w)||!Float.isFinite(h)||!Float.isFinite(wall)||w<.08f||h<.08f||wall<=0)return;
        // Match the existing Flutter opening metrics without expanding small
        // measured openings. A door leaf rotates about its actual hinge.
        String kind=o.optString("construction","single");
        if(!window&&(kind.equals("passage")||kind.equals("arch")))return;
        float bar=Math.min(clamp(Math.min(w,h)*.055f,.035f,.055f),Math.min(w,h)*.25f);
        float depth=window?Math.min(wall,Math.max(.025f,wall-.012f)):Math.max(.080f,wall+.018f);
        float[] frame=rgb(window?0xffeceff2:0xff907050);
        for(int side:new int[]{-1,1})
            localBox(x,z,a,side*(w-bar)*.5f,0,bottom,bar,h,depth,frame);
        localBox(x,z,a,0,0,bottom+h-bar,w-2*bar,bar,depth,frame);
        float casing=Math.min(clamp(bar*1.45f,.055f,.080f),Math.min(w,h)*.30f);
        float casingDepth=.014f;
        for(int side:new int[]{-1,1}){
            float face=side*(window?Math.max(0,wall*.5f-casingDepth*.5f-.003f):depth*.5f+casingDepth*.5f+.0015f);
            for(int edge:new int[]{-1,1})
                localBox(x,z,a,edge*(w-casing)*.5f,face,bottom,casing,h,casingDepth,frame);
            localBox(x,z,a,0,face,bottom+h-casing,w-2*casing,casing,casingDepth,frame);
            if(window)localBox(x,z,a,0,face,bottom,w-2*casing,casing,casingDepth,frame);
        }
        if(window){
            localBox(x,z,a,0,0,bottom,w-2*bar,bar,depth,frame);
            int panes=Math.max(1,Math.min(4,o.optInt("panes",(int)Math.ceil(w/.9f))));
            for(int i=1;i<panes;i++)localBox(x,z,a,w*((float)i/panes-.5f),0,bottom+bar,Math.min(clamp(bar*.70f,.026f,.038f),w*.20f),
                h-2*bar,Math.min(depth,Math.max(.035f,depth*.62f)),frame);
            // Each sash turns independently within its measured aperture.
            float ca=(float)Math.cos(a),sa=(float)Math.sin(a);
            float leaf=(w-2*bar)/panes;
            for(int j=0;j<panes;j++){
                float mid=leaf*(j+.5f-panes*.5f),edge=j<(panes+1)/2?-1:1;
                float rail=Math.min(.027f,leaf*.12f),inside=leaf-.025f;
                if(inside<.04f||h-2*bar<.08f)continue;
                int first=count();
                for(int dir:new int[]{-1,1}){
                    localBox(x,z,a,mid+dir*(inside-rail)/2,0,bottom+bar,rail,h-2*bar,.038f,frame);
                    localBox(x,z,a,mid,0,bottom+bar+(dir<0?0:h-2*bar-rail),inside-2*rail,rail,.038f,frame);
                }
                float grip=mid-edge*(inside-rail)/2;
                localBox(x,z,a,grip,.033f,bottom+h*.5f,.014f,Math.min(.11f,h*.18f),.03f,rgb(0xff898781));
                float half=(inside-rail)*.5f,dx=ca*half,dz=sa*half;
                float mx=x+ca*mid,mz=z+sa*mid;
                float[] left=p(mx-dx,bottom+bar,z+sa*mid-dz),right=p(mx+dx,bottom+bar,mz+dz);
                float[] lt=p(mx-dx,bottom+h-bar,mz-dz),rt=p(mx+dx,bottom+h-bar,mz+dz);
                float[] axis=p(-sa,0,ca),tint=p(.74f,.86f,.91f);
                finish=-3;moduleX=.09f;moduleY=0;joint=-1;stagger=.065f;
                tri(left,right,rt,axis,tint);tri(left,rt,lt,axis,tint);
                finish=joint=stagger=0;moduleX=moduleY=1;
                float hinge=mid+edge*inside*.5f;
                // Choose the side facing the room using the floor polygons.
                float sign=actions.roomSide(x,z,a,wall);
                actions.leaf(id,first,count(),x+ca*hinge,z+sa*hinge,edge*sign*1.14f,a,0,0);
            }
            return;
        }
        String swing=o.optString("doorSwing","leftIn");
        float sign=swing.startsWith("right")?1:-1;
        if(kind.equals("sliding")||kind.equals("pocket")){
            float offset=kind.equals("pocket")?0:(wall*.5f+.045f)*(swing.endsWith("Out")?-1:1);
            int first=count();
            localBox(x,z,a,0,offset,bottom+.008f,w-2*bar,h-bar-.008f,.042f,rgb(0xffa66e42));
            float travel=sign*(w-2*bar);
            actions.leaf(id,first,count(),x,z,0,a,(float)Math.cos(a)*travel,(float)Math.sin(a)*travel);
            return;
        }
        int leaves=kind.equals("pair")?2:1;
        for(int index=0;index<leaves;index++){
        float hingeSign=index==0?sign:-sign;
        boolean opensIn=!swing.endsWith("Out");
        float ca=(float)Math.cos(a),sa=(float)Math.sin(a);
        float hinge=hingeSign*(w*.5f-bar);
        float hx=x+ca*hinge,hz=z+sa*hinge;
        int first=count();float leafAngle=a;
        float leafW=(w-2*bar)/leaves,leafH=h-bar-.008f,leafD=.042f;
        if(leafW<=.01f||leafH<=.01f)return;
        float u=-hingeSign*leafW*.5f;
        float[] leaf=rgb(0xffa66e42),trim=rgb(0xff80512e),metal=rgb(0xffa0a4a4);
        localBox(hx,hz,leafAngle,u,0,bottom+.008f,leafW,leafH,leafD,leaf);
        for(int side:new int[]{-1,1}){
            float face=side*(leafD*.5f+.004f);
            if(!kind.equals("concealed")&&leafW>.20f&&leafH>.30f){
                localBox(hx,hz,leafAngle,u,face,bottom+.008f+leafH*.48f,leafW*.72f,leafH*.38f,.008f,trim);
                localBox(hx,hz,leafAngle,u,face,bottom+.008f+leafH*.10f,leafW*.72f,leafH*.30f,.008f,trim);
            }
            float latch=-hingeSign*(leafW-Math.min(.105f,leafW*.20f));
            float handleY=bottom+.008f+Math.min(.98f,leafH*.48f);
            localBox(hx,hz,leafAngle,latch,side*.038f,handleY,.025f,.025f,.040f,metal);
            localBox(hx,hz,leafAngle,latch+hingeSign*Math.min(.04f,leafW*.10f),side*.058f,
                handleY,Math.min(.105f,leafW*.25f),.018f,.018f,metal);
        }
        actions.leaf(id,first,count(),hx,hz,(opensIn?1:-1)*hingeSign*1.55f,a,0,0);
        }
    }
    private boolean addModel(ProjectGlb model,float x,float z,float bottom,float w,float h,float d,float a){
        float sx=w/(model.max[0]-model.min[0]),sy=h/(model.max[1]-model.min[1]),sz=d/(model.max[2]-model.min[2]);
        if(!Float.isFinite(sx)||!Float.isFinite(sy)||!Float.isFinite(sz)||sx==0||sy<=0||sz==0)return false;
        float cx=(model.min[0]+model.max[0])*.5f,cz=(model.min[2]+model.max[2])*.5f;
        float ca=(float)Math.cos(a),sa=(float)Math.sin(a);
        float[] point=new float[3],normal=new float[3],color=new float[3];
        int start=used;
        for(int index=0;index<model.count();index++){
            // Reverse reflected triangles without changing animation spans.
            int i=sx*sz<0?index+2-2*(index%3):index;
            float u=(model.get(i,0)-cx)*sx,v=(model.get(i,2)-cz)*sz;
            point[0]=x+ca*u-sa*v;point[1]=bottom+(model.get(i,1)-model.min[1])*sy;point[2]=z+sa*u+ca*v;
            float nx=model.get(i,3)/sx,ny=model.get(i,4)/sy,nz=model.get(i,5)/sz;
            double len=Math.sqrt((double)nx*nx+(double)ny*ny+(double)nz*nz);
            if(!Double.isFinite(len)||len<=0||!Float.isFinite(point[0])||!Float.isFinite(point[1])||!Float.isFinite(point[2])){used=start;return false;}
            normal[0]=(float)((ca*nx-sa*nz)/len);normal[1]=(float)(ny/len);normal[2]=(float)((sa*nx+ca*nz)/len);
            for(int j=0;j<3;j++)color[j]=model.get(i,6+j);
            // Negative finish tag is GLB PBR; Y/Z carry scalar factors instead of tile dimensions.
            float layer=model.get(i,13);
            finish=layer>=0?-2:-1;moduleX=model.get(i,9);moduleY=model.get(i,10);
            modelU=model.get(i,11);modelV=model.get(i,12);joint=layer;
            // Row stagger is unused on GLBs. Carry textile sheen in that slot.
            stagger=model.get(i,14);
            // Metre-based local UVs stay on an untextured drawer or leaf as it moves.
            // Authored texture coordinates and normal maps are never overwritten.
            if(layer<0&&stagger>1.24f&&stagger<1.27f){
                boolean top=Math.abs(ny)>Math.max(Math.abs(nx),Math.abs(nz));
                float along=Math.abs(nx)>Math.abs(nz)?v:u;
                float rise=point[1]-bottom;
                boolean horizontal=stagger>1.255f;
                modelU=top?u:horizontal?along:rise;
                modelV=top?v:horizontal?rise:along;
            }
            if(model.get(i,15)<1){finish=-3;stagger=model.get(i,15);}
            vertex(point,normal,color);
            finish=0;moduleX=moduleY=1;joint=stagger=0;
        }
        return true;
    }
    static final class Scene {
        final ProjectPreviewMesh body,roof;final float radius,height;
        WalkActions actions;
        final int floorEnd,wallEnd;
        int[] objectStarts,openingStarts,wallStarts;
        int ceilingEnd;
        final ProjectTextureBank textures;
        Scene(ProjectPreviewMesh body,ProjectPreviewMesh roof,float radius,float height,ProjectTextureBank textures,int floorEnd,int wallEnd){
            this.body=body;this.roof=roof;this.radius=radius;this.height=height;this.textures=textures;this.floorEnd=floorEnd;this.wallEnd=wallEnd;
        }
    }

    // The sill belongs to the fixed reveal, never to the animated sash.
    private void reveal(JSONObject o,double ox,double oz,WalkActions actions)throws Exception{
        float sill=m(o.optDouble("sillHeight",0));
        if(!"window".equals(o.optString("type"))||sill<.07f)return;
        JSONArray center=o.getJSONArray("center");
        float x=m(center.getDouble(0)-ox),z=m(center.getDouble(1)-oz);
        float a=(float)o.getDouble("angleRad"),wall=m(o.optDouble("thickness",100));
        float w=m(o.getDouble("width")),side=actions.roomSide(x,z,a,wall);
        if(w<.08f||wall<=0)return;
        float reach=wall*.5f+.075f,front=reach*side;
        // White mineral slab with 45 mm horns, a stepped edge and underside shadow line.
        localBox(x,z,a,0,(reach-.003f)*side*.5f,sill-.022f,w+.09f,.026f,reach-.003f,rgb(0xffe6e2d9));
        localBox(x,z,a,0,front-.002f*side,sill-.020f,w+.086f,.022f,.004f,rgb(0xffddd8cf));
        localBox(x,z,a,0,front-.045f*side,sill-.025f,w+.07f,.003f,.052f,rgb(0xffb7afa3));
        actions.solids.add(new WalkActions.Solid(Integer.MIN_VALUE,
            x-(float)Math.sin(a)*front*.5f,z+(float)Math.cos(a)*front*.5f,a,w+.09f,reach,sill-.025f,sill+.004f));
    }

    // Only the walk/photographic shell extends past an exterior doorway.
    // No floor polygon, measurement, plan object or room is added.
    private void landing(JSONObject o,double ox,double oz,WalkActions actions)throws Exception{
        if(!"door".equals(o.optString("type")))return;
        boolean entry=o.optString("modelAsset","").endsWith("zm_d05.glb");
        if(!entry&&!o.optBoolean("exterior",false))return;
        JSONArray c=o.getJSONArray("center");
        float x=m(c.getDouble(0)-ox),z=m(c.getDouble(1)-oz);
        float angle=(float)o.getDouble("angleRad"),wall=m(o.optDouble("thickness",100));
        float w=m(o.getDouble("width")),h=m(o.getDouble("height"));
        float inside=actions.roomSide(x,z,angle,wall);
        // Reject internal doors even if a partition was labelled as exterior.
        float reverse=actions.roomSide(x,z,angle+(float)Math.PI,wall);
        if(inside==reverse&&!actions.rooms.isEmpty())return;
        float a=angle+(inside>0?(float)Math.PI:0f);
        float lip=wall*.5f-.004f,depth=2.40f,end=lip+depth,mid=lip+depth*.5f;
        float width=Math.max(2.4f,w+.85f),height=Math.max(2.60f,h+.20f);
        float[] stone=rgb(0xff807b73),paint=rgb(0xffe6ded0),trim=rgb(0xff484542);
        // A small baked ambient term local to the landing, separate from apartment switches.
        finish=-1;moduleX=.72f;moduleY=0;joint=-1;stagger=-65;
        localBox(x,z,a,0,mid,-.055f,width,.046f,depth,stone);
        for(int i=0;i<4;i++)for(int j=0;j<4;j++)
            localBox(x,z,a,(i-1.5f)*width*.25f,lip+(j+.5f)*depth*.25f,-.009f,width*.25f-.003f,.007f,depth*.25f-.003f,
                rgb(((i*3+j)%5<2)?0xffada89f:0xffb4aea4));
        localBox(x,z,a,0,mid,height,width,.04f,depth,paint);
        localBox(x,z,a,0,end+.024f,0,width,height,.05f,paint);
        for(int s:new int[]{-1,1}){
            localBox(x,z,a,s*(width*.5f+.023f),mid,-.012f,.05f,height+.02f,depth,paint);
            localBox(x,z,a,s*(width*.5f-.006f),mid,-.003f,.018f,.095f,depth,trim);
            localBox(x,z,a,s*(width+.99f)*.25f,end-.007f,0,(width-.99f)*.5f,.092f,.018f,trim);
        }
        localBox(x,z,a,0,end-.025f,0,1.05f,2.18f,.06f,trim);
        localBox(x,z,a,0,end-.056f,.008f,.941f,2.11f,.018f,rgb(0xff645748));
        for(int i=1;i<=3;i++)localBox(x,z,a,0,end-.066f,i*.525f,.94f,.005f,.003f,trim);
        localBox(x,z,a,.348f,end-.084f,.89f,.033f,.265f,.044f,trim);
        localBox(x,z,a,.296f,end-.115f,1.01f,.14f,.02f,.032f,rgb(0xffc7bba5));
        localBox(x,z,a,0,end-.081f,1.47f,.025f,.025f,.04f,trim);
        localBox(x,z,a,-.72f,end-.024f,1.41f,.105f,.215f,.052f,trim);
        localBox(x,z,a,0,mid,height-.049f,1.28f,.05f,.115f,trim);
        stagger=-66;
        localBox(x,z,a,0,mid,height-.055f,1.24f,.008f,.092f,rgb(0xffffebce));
        localBox(x,z,a,-.72f,end-.051f,1.42f,.077f,.195f,.008f,rgb(0xffffebce));
        finish=joint=stagger=0;moduleX=moduleY=1;
    }
    private boolean mount(JSONObject o,double ox,double oz,WalkActions actions,int id,
            AssetManager assets,ProjectTextureBank textures,Map<String,ProjectGlb> models)throws Exception{
        String path=o.optString("modelAsset","");
        if(assets==null||path.isEmpty())return false;
        ProjectGlb model=models.get(path);
        if(model==null){
            models.clear();
            try{model=ProjectGlb.load(assets,path,textures);}finally{textures.releaseDecoded();}
            models.put(path,model);
        }
        JSONArray center=o.getJSONArray("center");
        float x=m(center.getDouble(0)-ox),z=m(center.getDouble(1)-oz);
        float a=(float)o.getDouble("angleRad"),wall=m(o.optDouble("thickness",100));
        float w=m(o.getDouble("width")),h=m(o.getDouble("height"));
        boolean window="window".equals(o.optString("type"));
        float bottom=window?Math.max(0,m(o.getDouble("sillHeight"))):0;
        String swing=o.optString("doorSwing","leftIn");
        float side=window?actions.roomSide(x,z,a,wall):swing.endsWith("Out")?-1:1;
        float hand=!window&&swing.startsWith("right")?-1:1;
        float d=model.max[2]-model.min[2];
        if(!window&&!path.endsWith("zm_d07.glb")){
            float jamb=path.endsWith("zm_d05.glb")?.2f:.12f;
            d+=wall-jamb;
            d=Math.max(.04f,d);
        }
        if(path.endsWith("zm_d03.glb")){
            // The authored pocket is outside the clear measured aperture.
            hand=-hand;
            float shift=hand*w*.485f;
            x+=shift*(float)Math.cos(a);z+=shift*(float)Math.sin(a);w*=1.97f;
        }
        int first=count();
        if(!addModel(model,x,z,bottom,hand*w,h,side*d,a))return false;
        actions.model(-2-id,path,model,first,x,bottom,z,hand*w,h,side*d,a);
        actions.labels.put(-2-id,window?"Окно":"Дверь");
        return true;
    }
    private void lampBox(float x,float z,float bottom,float w,float h,float d,float a,int tag){
        finish=-1;moduleX=.5f;moduleY=0;joint=-1;stagger=-tag;
        box(x,z,bottom,w,h,d,a,rgb(tag>100?0xff64605b:0xffe6e2d9));
        finish=joint=stagger=0;moduleX=moduleY=1;
    }
    private void disc(float x,float y,float z,float a,float side,float radius,float height,int color){
        float ca=(float)Math.cos(a),sa=(float)Math.sin(a);
        float[] n=p(-sa*side,0,ca*side),c=rgb(color);
        float[] center=p(x+n[0]*height,y,z+n[2]*height),prev=null;
        for(int i=0;i<=24;i++){
            double t=i*Math.PI/12;float u=(float)Math.cos(t)*radius;
            float[] pt=p(center[0]+ca*u,y+radius*(float)Math.sin(t),center[2]+sa*u);
            if(i>0){if(side>0)tri(center,prev,pt,n,c);else tri(center,pt,prev,n,c);}
            prev=pt;
        }
    }
    private void details(WalkActions actions,String path,ProjectGlb glb,int start,float x,float y,float z,float w,float h,float d,float a)throws Exception{
        String key=path.substring(path.lastIndexOf('/')+1);
        float ca=(float)Math.cos(a),sa=(float)Math.sin(a);
        boolean fridge=key.equals("zm_k05.glb"),oven=key.equals("zm_k03.glb");
        JSONArray meta=actions.catalog==null?null:actions.catalog.optJSONArray(key);
        if(meta!=null&&glb.count()==meta.optInt(0)&&meta.length()>2){
            JSONArray zones=meta.getJSONArray(2);
            // Move flat shadow inserts and solid appliance infill into the rear liner.
            for(int i=0;i<zones.length();i++){
                JSONArray q=zones.getJSONArray(i);
                for(int j=q.getInt(0);j<q.getInt(1);j++){
                    int k=(start+j)*STRIDE;float px=pages.get(k),pz=pages.get(k+2);
                    float v=ca*(pz-z)-sa*(px-x);
                    float diff=(-.485f*d+.042f*(v+d*.5f))-v;
                    pages.writable(k)[k%pages.size]-=sa*diff;
                    pages.writable(k+2)[(k+2)%pages.size]+=ca*diff;
                }
            }
        }
        if(fridge||oven){
            float bottom=y+h*(fridge?.025f:.29f),height=h*(fridge?.965f:.65f);
            float[] trim=rgb(fridge?0xffdbdedc:0xff333534);
            float[] lining=rgb(fridge?0xffeef0ea:0xff242629);
            float inner=w*.858f,depth=d*.83f;
            for(int side:new int[]{-1,1}){
                localBox(x,z,a,side*w*.462f,-d*.044f,bottom,w*.067f,height,depth,trim);
                localBox(x,z,a,0,-d*.044f,bottom+(side>0?height-.028f:0),inner,.028f,depth,trim);
            }
            localBox(x,z,a,0,-d*.424f,bottom,inner,height,.014f,lining);
            if(fridge){
                for(float f:new float[]{.12f,.235f,.365f,.499f,.633f,.767f,.898f}){
                    float sy=y+h*f;
                    localBox(x,z,a,0,-.07f*d,sy,inner,.012f,depth*.79f,lining);
                    localBox(x,z,a,0,.26f*d,sy-.002f,inner,.017f,.012f,rgb(0xff94abae));
                    if(f<.5f){
                        localBox(x,z,a,0,.23f*d,sy+.015f,inner*.95f,.074f,.01f,rgb(0xffc7dadb));
                        localBox(x,z,a,0,.24f*d,sy+.065f,inner*.3f,.013f,.02f,trim);
                    }
                }
            }else{
                localBox(x,z,a,0,.398f*d,bottom+h*.525f,inner,h*.10f,.025f,lining);
                for(float f:new float[]{.415f,.562f,.697f}){
                    for(int j=-7;j<=7;j++)localBox(x,z,a,j*w*.053f,-.04f*d,y+f*h,.005f,.006f,depth*.84f,rgb(0xff949799));
                    for(int j:new int[]{-1,1})localBox(x,z,a,0,-.04f*d+j*depth*.42f,y+f*h,inner,.008f,.008f,rgb(0xffabacaa));
                }
            }
        }
        if(key.equals("zm_b04.glb")||key.equals("zm_b07.glb")||key.equals("zm_b25.glb")){
            boolean compact=key.contains("b25");
            float depth=d*(compact?.398f:.43f),cy=y+h*(compact?.482f:.464f);
            for(int j=0;j<4;j++)disc(x,cy,z,a,1,w*(.325f-j*.024f),depth+j*.001f,new int[]{0xff303336,0xff888a89,0xff4b4d50,0xff15171a}[j]);
            for(int j=0;j<42;j++){
                float u=(float)Math.sin(j*Math.PI/21)*w*.228f;
                disc(x+ca*u,cy+(float)Math.cos(j*Math.PI/21)*w*.228f,z+sa*u,a,1,.003f,depth+.005f,0xff515456);
            }
        }
        if(key.startsWith("zm_b09")){
            float v=.465f*d;
            actions.mirrors.add(new float[]{x-sa*v,y+h*.5f,z+ca*v,-sa,ca,w,h});
        }
        if((key.equals("zm_k04.glb")||key.equals("zm_k12.glb")||key.equals("zm_k20.glb"))&&y>.8f){
            float v=d*.29f;
            localBox(x,z,a,0,v,y-.012f,w*.94f,.012f,.026f,rgb(0xff878780));
            finish=-1;moduleX=.35f;moduleY=0;joint=-1;stagger=-64;
            localBox(x,z,a,0,v,y-.015f,w*.92f,.004f,.019f,rgb(0xfffdf2d6));
            finish=joint=stagger=0;moduleX=moduleY=1;
            actions.strips.add(new float[]{x-sa*v,y-.035f,z+ca*v,w*.46f*ca,w*.46f*sa});
        }
    }
    static Scene fromJson(JSONObject root)throws Exception{return fromJson(root,null);}
    static Scene fromJson(JSONObject root,AssetManager assets)throws Exception{
        return fromJson(root,assets,null);
    }
    static Scene fromJson(JSONObject root,AssetManager assets,java.io.File cache)throws Exception{
        return fromJson(root,assets,cache,false);
    }
    static Scene fromJson(JSONObject root,AssetManager assets,java.io.File cache,boolean interactive)throws Exception{
        try(VertexPages.Staging staging=new VertexPages.Staging(cache)){
            Scene result=assemble(root,assets,staging,interactive);
            staging.finish(result.body.pages,result.body.used);
            return result;
        }
    }
    private static Scene assemble(JSONObject root,AssetManager assets,VertexPages.Staging staging,boolean interactive)throws Exception{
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
            body.floor(f.getJSONArray("polygon"),ox,oz,0,rgb(finishColor(f,"tint",0xffb49a7b)),false);
            body.finish=0;
            roof.architecturalFinish(f.optString("ceilingMaterial",""));
            roof.floor(f.getJSONArray("polygon"),ox,oz,h,rgb(finishColor(f,"ceilingColor",0xffeeeeee)),true);
            roof.finish=0;
        }
        int floorEnd=body.count();
        JSONArray walls=root.getJSONArray("walls");
        int[] wallStarts=new int[walls.length()+1];
        walls(body,walls,ox,oz,wallStarts);
        wallStarts[walls.length()]=body.count();
        for(int i=0;i<walls.length();i++){
            JSONObject w=walls.getJSONObject(i);
            height=Math.max(height,m(w.getDouble("bottom")+w.getDouble("height")));
        }
        WalkActions actions=new WalkActions(assets);
        for(int i=0;i<floors.length();i++){
            JSONArray poly=floors.getJSONObject(i).getJSONArray("polygon");float[] points=new float[poly.length()*2];
            for(int j=0;j<poly.length();j++){
                JSONArray pt=poly.getJSONArray(j);points[2*j]=m(pt.getDouble(0)-ox);points[2*j+1]=m(pt.getDouble(1)-oz);
            }
            actions.rooms.add(points);
        }
        JSONArray openings=root.optJSONArray("openings");
        ProjectTextureBank textures=new ProjectTextureBank();
        Map<String,ProjectGlb> models=new LinkedHashMap<>();
        int[] openingStarts=new int[1+(openings==null?0:openings.length())];
        int ceilingEnd=roof.count();
        if(openings!=null)for(int i=0;i<openings.length();i++){
            openingStarts[i]=body.count();
            staging.commit(body.pages,body.used);
            JSONObject opening=openings.getJSONObject(i);
            body.reveal(opening,ox,oz,actions);
            roof.landing(opening,ox,oz,actions);
            try{
                if(body.mount(opening,ox,oz,actions,i,assets,textures,models))continue;
            }catch(Exception e){android.util.Log.w("ZAMER_PROJECT","Opening fallback",e);}
            body.opening(opening,ox,oz,actions,i);
            actions.labels.put(-2-i,"window".equals(opening.optString("type"))?"Окно":"Дверь");
        }
        int wallEnd=body.count();openingStarts[openingStarts.length-1]=wallEnd;
        Set<String> failedModels=new HashSet<>();
        JSONArray objects=root.getJSONArray("objects");
        textures.closeUp=objects.length()<=3;

        int fixtureIndex=0;
        int[] objectStarts=new int[objects.length()+1];
        for(int i=0;i<objects.length();i++){
            staging.commit(body.pages,body.used);
            objectStarts[i]=body.count();
            JSONObject o=objects.getJSONObject(i);JSONArray c=o.getJSONArray("center"),s=o.getJSONArray("size");
            float bottom=m(o.getDouble("elevation")),h=m(s.getDouble(1));height=Math.max(height,bottom+h);
            float x=m(c.getDouble(0)-ox),z=m(c.getDouble(1)-oz),w=m(s.getDouble(0)),d=m(s.getDouble(2)),angle=(float)o.getDouble("angleRad");
            String path=o.optString("modelAsset","");
            int lampTag="lighting".equals(o.optString("type"))?++fixtureIndex:0;
            if("architecture.1".equals(o.optString("catalogId",""))){
                float[] color=rgb(0xffb7afa4);
                for(int j=0;j<32;j++){
                    double aa=j*Math.PI/16,bb=(j+1)*Math.PI/16;
                    float[] lo=p(x+w*.5f*(float)Math.cos(aa),bottom,z+w*.5f*(float)Math.sin(aa));
                    float[] hi=p(x+w*.5f*(float)Math.cos(bb),bottom,z+w*.5f*(float)Math.sin(bb));
                    float[] t=p(lo[0],bottom+h,lo[2]),u=p(hi[0],bottom+h,hi[2]);
                    float[] norm=p((float)Math.cos((aa+bb)/2),0,(float)Math.sin((aa+bb)/2));
                    body.tri(lo,t,hi,norm,color);body.tri(t,u,hi,norm,color);
                    body.tri(p(x,bottom+h,z),u,t,p(0,1,0),color);
                    body.tri(p(x,bottom,z),lo,hi,p(0,-1,0),color);
                }
                continue;
            }
            boolean imported=false;
            if(assets!=null&&!path.isEmpty()&&!failedModels.contains(path)){
                try{
                    ProjectGlb model=models.get(path);
                    if(model==null){
                        models.clear();
                        // Static upholstery only. Moving leaves, hardware, lamps and
                        // offline rendering retain authored vertex ranges.
                        int level=0;
                        if(interactive && objects.length()>=16 &&
                                path.matches(".*/zm_l(01|05|06|11|17|19|22|25|39)[.]glb")){
                            level=objects.length()>=40?2:1;
                        }
                        try{model=ProjectGlb.load(assets,path,textures,level);}
                        finally{textures.releaseDecoded();}
                        models.put(path,model);
                    }
                    float yaw=angle-(float)o.optDouble("modelYaw",0);
                    imported=body.addModel(model,x,z,bottom,w,h,d,yaw);
                    if(imported){
                        actions.model(i,path,model,objectStarts[i],x,bottom,z,w,h,d,yaw);
                        body.details(actions,path,model,objectStarts[i],x,bottom,z,w,h,d,yaw);
                        // Preserve the emitter ID in the existing negative sheen tag.
                        if(lampTag>0)for(int j=objectStarts[i]*STRIDE+15;j<body.used;j+=STRIDE){
                            // Lens and housing have distinct IDs. Both follow the
                            // same switch, but only the lens emits light.
                            body.pages.writable(j)[j%body.pages.size]=body.pages.get(j)<0?-lampTag:-100-lampTag;
                        }
                    }
                }catch(Exception e){
                    failedModels.add(path);
                    android.util.Log.w("ZAMER_PROJECT","GLB fallback: "+path,e);
                }
            }
            if(!imported)body.box(x,z,bottom,w,h,d,angle,rgb(0xffa58d76));
        }
        models.clear();
        staging.commit(body.pages,body.used);
        objectStarts[objects.length()]=body.count();
        // Electrical points not already represented by catalog fixtures.
        JSONArray links=root.optJSONArray("switchKeys");
        JSONArray electrical=root.optJSONArray("electrical");
        if(electrical!=null)for(int i=0;i<electrical.length();i++){
            JSONObject e=electrical.getJSONObject(i);String type=e.optString("type");
            if(!type.equals("ceilingLight")&&!type.equals("wallLight")&&e.isNull("wallId"))continue;
            JSONArray c=e.getJSONArray("center");float x=m(c.getDouble(0)-ox),z=m(c.getDouble(1)-oz),y=m(e.getDouble("height"));
            float angle=(float)e.optDouble("angleRad",0);
            if(type.equals("ceilingLight")){
                body.lampBox(x,z,y-.039f,.16f,.039f,.16f,0,100+(++fixtureIndex));
                body.lampBox(x,z,y-.045f,.133f,.006f,.133f,0,fixtureIndex);
            }
            else{
                float side=e.optInt("wallSide",1)==-1?-1:1;
                float nx=-(float)Math.sin(angle)*side,nz=(float)Math.cos(angle)*side;
                if(type.equals("wallLight")){
                    float offset=m(e.optDouble("thickness",100))*.5f+.051f;
                    body.lampBox(x+nx*offset,z+nz*offset,y-.06f,.14f,.12f,.09f,angle,100+(++fixtureIndex));
                    offset+=.048f;
                    body.lampBox(x+nx*offset,z+nz*offset,y-.046f,.112f,.092f,.006f,angle,fixtureIndex);
                }else{
                    // Keep the frame aligned with the elevation's module count
                    // and pitch. Device geometry is a simple physical proxy.
                    JSONArray modules=e.optJSONArray("modules");
                    int count=Math.max(1,Math.min(5,modules==null?1:modules.length()));
                    float pitch=Math.max(.045f,Math.min(.12f,m(e.optDouble("modulePitch",71))));
                    boolean vertical=e.optBoolean("frameVertical",false);
                    float span=.082f+(count-1)*pitch,w=vertical?.082f:span,h=vertical?span:.082f;
                    if(type.equals("panel")){w=.32f;h=.40f;}
                    float depth=type.equals("panel")?.07f:.011f;
                    float offset=m(e.optDouble("thickness",100))*.5f+depth*.5f+.001f;
                    body.box(x+nx*offset,z+nz*offset,y-h*.5f,w,h,depth,angle,rgb(0xffeeeae1));
                    if(!type.equals("panel"))for(int k=0;k<count;k++){
                        float pos=(k-(count-1)*.5f)*pitch*(vertical?-1:side);
                        float xx=x+nx*(offset+depth*.5f+.002f)+(vertical?0:(float)Math.cos(angle)*pos);
                        float zz=z+nz*(offset+depth*.5f+.002f)+(vertical?0:(float)Math.sin(angle)*pos);
                        float yy=y+(vertical?pos:0);
                        String id=e.optString("id"),kind=modules==null?"":modules.optString(k);
                        int channels=kind.equals("switch2")?2:kind.equals("switch1")||type.equals("switchPoint")&&count==1?1:0;
                        if(links!=null)for(int j=0;j<links.length();j++){
                            JSONObject link=links.getJSONObject(j);
                            if(id.equals(link.optString("point"))&&k==link.optInt("slot"))
                                channels=Math.min(3,Math.max(channels,link.optInt("channel")));
                        }
                        if(channels==0){
                            if(kind.equals("socket220")||type.equals("socket")&&count==1){
                                body.disc(xx,yy,zz,angle,side,.028f,.003f,0xff9b988e);
                                body.disc(xx,yy,zz,angle,side,.024f,.0036f,0xfff6f3eb);
                                for(int edge:new int[]{-1,1}){
                                    body.disc(xx+nz*.0095f*edge,yy,zz-nx*.0095f*edge,angle,side,.003f,.004f,0xff302e2a);
                                    body.box(xx+nx*.004f,zz+nz*.004f,yy+edge*.019f-.002f,.009f,.004f,.003f,angle,rgb(0xff898982));
                                }
                            }else body.box(xx,zz,yy-.026f,.052f,.052f,.004f,angle,rgb(0xffd5d0c7));
                            continue;
                        }
                        body.box(xx,zz,yy-.030f,.060f,.060f,.004f,angle,rgb(0xff363433));
                        float cw=.056f/channels;
                        for(int ch=1;ch<=channels;ch++){
                            float u=(ch-(channels+1)*.5f)*cw;
                            float kx=xx+nz*u+nx*.005f,kz=zz-nx*u+nz*.005f;
                            int first=body.count();
                            body.box(kx,kz,yy-.028f,cw-.0015f,.056f,.008f,angle,rgb(0xfffaf7ef));
                            body.box(kx+nx*.0045f,kz+nz*.0045f,yy-.018f,.010f,.0028f,.001f,angle,rgb(0xff514943));
                            actions.key(links,id,k,ch,first,body.count(),kx,yy,kz,nx,nz);
                        }
                    }
                }
            }
        }
        if(body.count()==0)throw new IllegalArgumentException("Пустая сцена");
        Scene result=new Scene(body,roof,Math.max(radius,height*.5f),height,textures,floorEnd,wallEnd);
        result.wallStarts=wallStarts;result.actions=actions;result.objectStarts=objectStarts;
        result.openingStarts=openingStarts;result.ceilingEnd=ceilingEnd;
        return result;
    }
}
