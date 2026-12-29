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
        float cap=1,yaw;
        boolean slide;
        int blocked;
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
    int visible,kelvin=3200;
    float intensity=1;
    boolean strip;
    final float[] blocker=new float[56],axes=new float[56];
    private int blockerCount;
    private void shadow(Solid o){
        int i=blockerCount++*4;
        blocker[i]=o.x;blocker[i+1]=o.z;blocker[i+2]=o.lo;blocker[i+3]=o.hi;
        axes[i]=o.c;axes[i+1]=o.s;axes[i+2]=o.w;axes[i+3]=o.d;
    }
    boolean outsideRestPose(int owner){
        if(!movingObjects.contains(owner))return false;
        for(Action a:actions)if(a.owner==owner&&a.t>0)return true;
        return false;
    }
    private int blockerPose=-1,blockerLimit=-1,solidCount=-1;
    int shadows(int limit){
        // Solids are immutable within a loaded project. Only moving leaves
        // change their bounds, independently of lamp brightness and tint.
        if(blockerPose==pose&&blockerLimit==limit&&solidCount==solids.size())return blockerCount;
        blockerPose=pose;blockerLimit=limit;solidCount=solids.size();
        blockerCount=0;
        for(Action a:actions)if(a.t>0&&a.key==null)for(Part p:a.parts){
            if(blockerCount>=limit/2)break;
            float[] b=p.bounds;
            if((b[3]-b[0])+(b[5]-b[2])<.28f)continue;
            shadow(new Solid(a.owner,(b[0]+b[3])*.5f,(b[2]+b[5])*.5f,0,b[3]-b[0],b[5]-b[2],b[1],b[4]));
        }
        for(Solid o:solids){
            if(blockerCount>=limit)break;
            if(o.owner<0||o.w*o.d<.03f||o.hi-o.lo<.1f)continue;
            shadow(o);
        }
        return blockerCount;
    }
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
                Action a=new Action();a.owner=owner;a.yaw=yaw;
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
    // Swept volume in metres. SAT on oriented horizontal sections, and
    // separate height intervals for wall-mounted cupboards and low furniture.
    static final class Solid {
        final float x,z,c,s,w,d,lo,hi;
        final int owner;
        Solid(int owner,float x,float z,float yaw,float w,float d,float lo,float hi){
            this.x=x;this.z=z;this.owner=owner;
            this.w=w*.5f;this.d=d*.5f;this.lo=lo;this.hi=hi;
            c=(float)Math.cos(yaw);s=(float)Math.sin(yaw);
        }
        float overlap(Solid other){
            if(hi<=other.lo+.002f||lo>=other.hi-.002f)return 0;
            float dx=x-other.x,dz=z-other.z;
            float a=Math.abs(c*other.c+s*other.s),b=Math.abs(s*other.c-c*other.s);
            float e1=w+a*other.w+b*other.d-Math.abs(dx*c+dz*s);
            float e2=d+b*other.w+a*other.d-Math.abs(dz*c-dx*s);
            float e3=other.w+a*w+b*d-Math.abs(dx*other.c+dz*other.s);
            float e4=other.d+b*w+a*d-Math.abs(dz*other.c-dx*other.s);
            return Math.max(0,Math.min(Math.min(e1,e2),Math.min(e3,e4)));
        }
    }
    final ArrayList<Solid> solids=new ArrayList<>();
    final ArrayList<float[]> mirrors=new ArrayList<>(),strips=new ArrayList<>();
    final ArrayList<float[]> rooms=new ArrayList<>();
    float roomSide(float x,float z,float a,float wall){
        float u=x-(float)Math.sin(a)*(wall*.5f+.18f),v=z+(float)Math.cos(a)*(wall*.5f+.18f);
        for(float[] p:rooms){
            boolean in=false;
            for(int i=0,j=p.length-2;i<p.length;j=i,i+=2){
                if((p[i+1]>v)!=(p[j+1]>v)&&u<(p[j]-p[i])*(v-p[i+1])/(p[j+1]-p[i+1])+p[i])in=!in;
            }
            if(in)return 1;
        }
        return -1;
    }
    int pose;private boolean wasWalking;
    void leaf(int aperture,int first,int end,float x,float z,float angle,float yaw,float dx,float dz){
        if(end<=first)return;
        // Both leaves share one measured frame. Their handle envelopes
        // overlap briefly at the meeting stile, unlike an unrelated door.
        Action a=new Action();a.owner=-2-aperture;a.yaw=yaw;a.slide=angle==0;
        Part p=new Part(first,end);
        p.tracks.add(new Track(first,end,x,0,z,dx,a.slide?0:1,dz,angle));
        a.parts.add(p);actions.add(a);
    }
    private Solid footprint(Action a,Part p,float value){
        System.arraycopy(p.rest,0,work,0,p.rest.length);
        float yaw=a.yaw;
        for(Track tr:p.tracks){
            tr.apply(work,p.first,value);
            yaw-=tr.y*tr.angle*value;
        }
        float c=(float)Math.cos(yaw),s=(float)Math.sin(yaw);
        float lx=1e8f,hx=-lx,lz=lx,hz=hx,low=lx,high=hx;
        for(int i=0;i<p.rest.length;i+=STRIDE){
            float u=c*work[i]+s*work[i+2],v=c*work[i+2]-s*work[i];
            lx=Math.min(lx,u);hx=Math.max(hx,u);lz=Math.min(lz,v);hz=Math.max(hz,v);
            low=Math.min(low,work[i+1]);high=Math.max(high,work[i+1]);
        }
        float u=(lx+hx)*.5f,v=(lz+hz)*.5f;
        return new Solid(a.owner,c*u-s*v,s*u+c*v,yaw,hx-lx,hz-lz,low,high);
    }
    static float ease(float t){return t*t*t*(10+t*(-15+6*t));}
    private void clearance(Action a){
        a.cap=1;a.blocked=0;
        ArrayList<Solid> others=new ArrayList<>(solids);
        for(Action b:actions)if(b!=a&&b.key==null&&(b.owner<0||b.t>0)){
            for(Part p:b.parts)others.add(footprint(b,p,ease(b.t)));
        }
        float peak=0;
        for(Part p:a.parts){
            Solid start=footprint(a,p,0);
            ArrayList<Solid> close=new ArrayList<>();
            for(Solid o:others){
                if(o.owner==a.owner||a.slide&&o.owner==Integer.MIN_VALUE)continue;
                if(Math.abs(o.x-start.x)+Math.abs(o.z-start.z)>6+o.w+o.d+start.w+start.d)continue;
                // The hinge line, rails and recessed handles may already touch.
                if(start.overlap(o)<.003f)close.add(o);
            }
            if(close.isEmpty())continue;
            for(int i=1;i<=96;i++){
                Solid now=footprint(a,p,ease(i/96f));
                for(Solid o:close){
                    float hit=now.overlap(o);
                    if(hit>.0025f){
                        peak=Math.max(peak,hit);a.cap=Math.min(a.cap,(i-1)/96f);
                    }
                }
            }
        }
        a.blocked=Math.round(peak*1000);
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
        if(active.isEmpty()&&!strip)active.addAll(lamps);
        else{active.clear();strip=false;}
        refresh(scene);
    }
    void refresh(ProjectSceneAdapter scene){
        visible=0;
        for(int i=0;i<lamps.size();i++)if(active.contains(lamps.get(i))){
            System.arraycopy(scene.lampPosition,i*4,positions,visible*4,4);
            System.arraycopy(scene.lampDirection,i*4,directions,visible*4,4);
            directions[visible*4+3]=i+1;visible++;
        }
        if(strip)for(float[] s:strips){
            int count=Math.min(3,16-visible);
            for(int j=0;j<count;j++){
                float f=(j+.5f)*2/count-1;
                int i=visible++*4;
                positions[i]=s[0]+s[3]*f;positions[i+1]=s[1];positions[i+2]=s[2]+s[4]*f;positions[i+3]=1.05f/count;
                directions[i]=directions[i+2]=0;directions[i+1]=-1;directions[i+3]=64;
            }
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
        if(found!=null){
            if(!found.target){
                // Finish any other leaf in transit before estimating clearance.
                for(Action b:actions)if(b.key==null&&b!=found&&b.t!=(b.target?b.cap:0))return "Дождись остановки створки";
                clearance(found);
                found.target=found.cap>0;
                if(found.blocked>0)return "Препятствие · пересечение до "+found.blocked+" мм";
            }else{
                found.target=false;found.blocked=0;
            }
            return "";
        }
        return null;
    }
    boolean tick(int vbo,long time,boolean walk){
        float seconds=last==0?0:Math.min(.08f,(time-last)*1e-9f);last=time;
        boolean changed=false,transition=walk!=wasWalking;wasWalking=walk;
        for(Action a:actions){
            float end=a.target?a.cap:0;
            if(a.t==end&&(!transition||a.blocked==0))continue;
            float step=seconds/(a.key!=null?.13f:.62f);
            a.t=!walk?end:end>0?Math.min(end,a.t+step):Math.max(0,a.t-step);
            float t=ease(a.t);pose++;
            if(!changed)GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,vbo);
            changed=true;
            for(Part p:a.parts){
                System.arraycopy(p.rest,0,work,0,p.rest.length);
                if(t>0)for(Track tr:p.tracks)tr.apply(work,p.first,t);
                if(walk&&a.blocked>0&&a.t==a.cap){
                    for(int i=0;i<p.rest.length;i+=STRIDE){
                        work[i+6]=.58f+.4f*work[i+6];work[i+7]*=.28f;work[i+8]*=.2f;
                    }
                }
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
