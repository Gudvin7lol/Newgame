package ru.zamer.pathtracer;

import android.content.res.AssetManager;
import android.opengl.GLES30;
import org.json.*;
import java.util.*;
import java.nio.*;
import java.io.*;
import java.nio.charset.StandardCharsets;

/** All state is GL-thread local. Poses are temporary and never edit the floor. */
final class WalkActions {
    static final int STRIDE=16;
    static final class Ray {
        final float[] o,d;
        Ray(float x,float y,float z,float yaw,float pitch,float aspect,float u,float v){
            o=new float[]{x,y,z};
            float c=(float)Math.cos(yaw),s=(float)Math.sin(yaw),cp=(float)Math.cos(pitch),sp=(float)Math.sin(pitch);
            float a=(2*u-1)*.63f*aspect,b=(1-2*v)*.63f;
            float k=1f/(float)Math.sqrt(1+a*a+b*b);
            d=new float[]{(s*(cp-b*sp)+c*a)*k,(sp+cp*b)*k,(-c*(cp-b*sp)+s*a)*k};
        }
        float hit(float[] box,float pad){
            float near=0,far=5;
            for(int i=0;i<3;i++){
                float lo=box[i]-pad-o[i],hi=box[i+3]+pad-o[i];
                if(Math.abs(d[i])<1e-6f){if(lo>0||hi<0)return Float.POSITIVE_INFINITY;continue;}
                float a=lo/d[i],b=hi/d[i];
                near=Math.max(near,Math.min(a,b));far=Math.min(far,Math.max(a,b));
                if(far<near)return Float.POSITIVE_INFINITY;
            }
            return near;
        }
    }
    static final class Track {
        int first,end;
        float px,py,pz,x,y,z,angle;
        Track(int first,int end,float px,float py,float pz,float x,float y,float z,float angle){
            this.first=first;this.end=end;this.px=px;this.py=py;this.pz=pz;
            this.x=x;this.y=y;this.z=z;this.angle=angle;
        }
        void apply(float[] data,int base,float t){
            int a=(first-base)*STRIDE,b=(end-base)*STRIDE;
            if(angle==0){
                for(int i=a;i<b;i+=STRIDE){data[i]+=t*x;data[i+1]+=t*y;data[i+2]+=t*z;}
                return;
            }
            float c=(float)Math.cos(angle*t),s=(float)Math.sin(angle*t);
            for(int j=0;j<=3;j+=3){
                float ox=j==0?px:0,oy=j==0?py:0,oz=j==0?pz:0;
                for(int i=a+j;i<b;i+=STRIDE){
                    float u=data[i]-ox,v=data[i+1]-oy,w=data[i+2]-oz,h=(1-c)*(x*u+y*v+z*w);
                    data[i]=ox+c*u+s*(y*w-z*v)+x*h;
                    data[i+1]=oy+c*v+s*(z*u-x*w)+y*h;
                    data[i+2]=oz+c*w+s*(x*v-y*u)+z*h;
                }
            }
        }
    }
    static final class Part {
        final int first,end;
        final ArrayList<Track> tracks=new ArrayList<>();
        final float[] bounds=new float[6];
        float[] rest;
        Part(int first,int end){this.first=first;this.end=end;}
        void measure(float[] p){
            Arrays.fill(bounds,0,3,Float.MAX_VALUE);Arrays.fill(bounds,3,6,-Float.MAX_VALUE);
            for(int i=0;i<rest.length;i+=STRIDE)for(int j=0;j<3;j++){
                bounds[j]=Math.min(bounds[j],p[i+j]);bounds[j+3]=Math.max(bounds[j+3],p[i+j]);
            }
        }
    }
    static final class Action {
        int owner=-1;
        final ArrayList<Part> parts=new ArrayList<>();
        float t=0;
        boolean target=false;
        Key key;
    }
    static final class Key {
        float x,y,z,nx,nz;
        String group="",name="";
        final Set<String> lamps=new HashSet<>();
        final Action action=new Action();
        Key(){action.key=this;}
    }
    final ArrayList<Action> actions=new ArrayList<>();
    final ArrayList<Key> keys=new ArrayList<>();
    final ArrayList<float[]> walls=new ArrayList<>();
    final Set<Integer> movingObjects=new HashSet<>();
    final ArrayList<String> lamps=new ArrayList<>();
    final HashSet<String> active=new HashSet<>();
    final float[] positions=new float[64],directions=new float[64];
    private float[] work;
    private FloatBuffer upload;
    private long last;
    int visible;
    JSONObject catalog;
    WalkActions(AssetManager assets){
        if(assets!=null)try{catalog=new JSONObject(WalkCatalog.DATA);
        }catch(Exception e){android.util.Log.w("ZAMER_PROJECT","Motion catalog unavailable",e);}
    }

    void model(int owner,String path,ProjectGlb glb,int start,float x,float y,float z,float w,float h,float d,float yaw){
        if(catalog==null)return;
        JSONArray meta=catalog.optJSONArray(path.substring(path.lastIndexOf('/')+1));
        if(meta==null||meta.optInt(0)!=glb.count())return;
        try{
            float sx=w/(glb.max[0]-glb.min[0]),sy=h/(glb.max[1]-glb.min[1]),sz=d/(glb.max[2]-glb.min[2]);
            float ca=(float)Math.cos(yaw),sa=(float)Math.sin(yaw);
            JSONArray groups=meta.getJSONArray(1);
            for(int j=0;j<groups.length();j++){
                Action a=new Action();a.owner=owner;
                JSONArray tracks=groups.getJSONArray(j);
                for(int k=0;k<tracks.length();k++){
                    JSONArray r=tracks.getJSONArray(k);
                    int lo=start+r.getInt(0),hi=start+r.getInt(1);
                    if(lo<start||lo>=hi||hi>start+glb.count())throw new IOException("Track range");
                    float u=((float)r.getDouble(2)-(glb.min[0]+glb.max[0])*.5f)*sx;
                    float v=((float)r.getDouble(4)-(glb.min[2]+glb.max[2])*.5f)*sz;
                    float cy=y+((float)r.getDouble(3)-glb.min[1])*sy;
                    float dx=(float)r.getDouble(5),dy=(float)r.getDouble(6),dz=(float)r.getDouble(7),angle=(float)r.getDouble(8);
                    if(angle==0){dx*=sx;dy*=sy;dz*=sz;}
                    Part part=null;
                    for(Part p:a.parts)if(p.first<=lo&&p.end>=hi)part=p;
                    if(part==null){part=new Part(lo,hi);a.parts.add(part);}
                    // Nested leaves rotate about their own hinge before the parent.
                    part.tracks.add(0,new Track(lo,hi,x+ca*u-sa*v,cy,z+sa*u+ca*v,ca*dx-sa*dz,dy,sa*dx+ca*dz,angle));
                }
                actions.add(a);movingObjects.add(owner);
            }
        }catch(Exception e){android.util.Log.w("ZAMER_PROJECT","Bad motion "+path,e);}
    }
    void capture(FloatBuffer body){
        int capacity=0;
        for(Action a:actions)for(Part p:a.parts){
            p.rest=new float[(p.end-p.first)*STRIDE];
            body.position(p.first*STRIDE);body.get(p.rest);p.measure(p.rest);
            capacity=Math.max(capacity,p.rest.length);
        }
        body.rewind();
        if(capacity>0){
            work=new float[capacity];
            upload=ByteBuffer.allocateDirect(capacity*4).order(ByteOrder.nativeOrder()).asFloatBuffer();
        }
    }
    void key(JSONArray links,String id,int slot,int channel,int first,int end,float x,float y,float z,float nx,float nz)throws Exception{
        Key k=new Key();k.x=x;k.y=y;k.z=z;k.nx=nx;k.nz=nz;
        if(links!=null)for(int i=0;i<links.length();i++){
            JSONObject row=links.getJSONObject(i);
            if(!id.equals(row.optString("point"))||row.optInt("slot")!=slot||row.optInt("channel")!=channel)continue;
            k.group=row.optString("group");k.name=row.optString("name");
            JSONArray list=row.getJSONArray("lamps");
            for(int l=0;l<list.length();l++)k.lamps.add(list.getString(l));
        }
        Part p=new Part(first,end);
        p.tracks.add(new Track(first,end,x,y,z,nz,0,-nx,-.14f));
        k.action.parts.add(p);actions.add(k.action);keys.add(k);
    }
    void initialize(ProjectSceneAdapter scene){
        active.addAll(lamps);
        for(Key k:keys)active.removeAll(k.lamps);
        refresh(scene);
    }
    void all(ProjectSceneAdapter scene){
        if(active.isEmpty())active.addAll(lamps);else active.clear();
        refresh(scene);
    }
    void refresh(ProjectSceneAdapter scene){
        visible=0;
        for(int i=0;i<lamps.size();i++)if(active.contains(lamps.get(i))){
            System.arraycopy(scene.lampPosition,i*4,positions,visible*4,4);
            System.arraycopy(scene.lampDirection,i*4,directions,visible*4,4);
            directions[visible*4+3]=i+1;visible++;
        }
        for(Key k:keys)k.action.target=!Collections.disjoint(active,k.lamps);
    }
    private float stop(Ray r){
        float stop=5;
        for(float[] w:walls){
            float den=r.d[0]*w[3]-r.d[2]*w[2];
            if(Math.abs(den)<1e-7f)continue;
            float x=w[0]-r.o[0],z=w[1]-r.o[2],t=(x*w[3]-z*w[2])/den,u=(x*r.d[2]-z*r.d[0])/den;
            float y=r.o[1]+r.d[1]*t;
            if(t>.001f&&u>=0&&u<=1&&y>=w[4]&&y<=w[5])stop=Math.min(stop,t);
        }
        return stop;
    }
    String tap(Ray ray,ProjectSceneAdapter scene,float[][] boxes){
        float limit=stop(ray);
        int object=-1;
        for(int i=0;i<boxes.length;i++)if(boxes[i]!=null){
            float d=ray.hit(boxes[i],0);
            if(d>.001f&&d<limit){object=i;limit=d;}
        }
        Key hit=null;float best=Float.POSITIVE_INFINITY;
        for(Key k:keys){
            float facing=k.nx*ray.d[0]+k.nz*ray.d[2];
            if(facing>=-.1f)continue;
            float d=((k.x-ray.o[0])*k.nx+(k.z-ray.o[2])*k.nz)/facing;
            if(d<=0||d>limit+.008f||d>3.5f)continue;
            float dx=ray.o[0]+ray.d[0]*d-k.x,dy=ray.o[1]+ray.d[1]*d-k.y,dz=ray.o[2]+ray.d[2]*d-k.z;
            float distance=(float)Math.sqrt(dx*dx+dy*dy+dz*dz);
            if(distance<Math.max(.048f,d*.036f)&&distance<best){best=distance;hit=k;}
        }
        if(hit!=null){
            if(hit.lamps.isEmpty())return "Назначь светильник в разделе «Электрика»";
            if(Collections.disjoint(lamps,hit.lamps))return "Светильник недоступен в 3D";
            if(Collections.disjoint(active,hit.lamps))active.addAll(hit.lamps);
            else active.removeAll(hit.lamps);
            active.retainAll(lamps);refresh(scene);
            return (hit.name.isEmpty()?"Свет":hit.name)+(hit.action.target?" · включён":" · выключен");
        }
        Action found=null;float near=stop(ray);
        if(object>=0&&!movingObjects.contains(object))near=limit;
        for(Action a:actions)if(a.key==null){
            for(Part p:a.parts){
                float d=ray.hit(p.bounds,.004f);
                if(d<near&&(a.owner==object||d<=limit+.005f)){near=d;found=a;}
            }
        }
        if(found==null&&object>=0){
            // Tap on the cabinet body closes an extended leaf or drawer.
            for(Action a:actions)if(a.owner==object){
                if(a.target){found=a;break;}
                if(found==null)found=a;
            }
        }
        if(found!=null){found.target=!found.target;return "";}
        return null;
    }
    boolean tick(int vbo,long time,boolean walk){
        float seconds=last==0?0:Math.min(.08f,(time-last)*1e-9f);last=time;
        boolean changed=false;
        for(Action a:actions){
            if(!walk&&a.key==null)a.target=false;
            float end=a.target?1:0;
            if(a.t==end)continue;
            float step=seconds/(a.key!=null?.13f:.62f);
            a.t=!walk?end:end>0?Math.min(1,a.t+step):Math.max(0,a.t-step);
            float t=a.t*a.t*(3-2*a.t);
            if(!changed)GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,vbo);
            changed=true;
            for(Part p:a.parts){
                System.arraycopy(p.rest,0,work,0,p.rest.length);
                if(t>0)for(Track tr:p.tracks)tr.apply(work,p.first,t);
                if(a.key!=null&&t>0){
                    for(int i=p.rest.length-36*STRIDE;i<p.rest.length;i+=STRIDE){
                        work[i+6]+=.92f*t;work[i+7]+=.39f*t;work[i+8]+=.09f*t;
                    }
                }
                p.measure(work);upload.clear();upload.put(work,0,p.rest.length);upload.flip();
                GLES30.glBufferSubData(GLES30.GL_ARRAY_BUFFER,p.first*STRIDE*4,p.rest.length*4,upload);
            }
        }
        if(changed)GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,0);
        return changed;
    }
}
