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
            this(x,y,z,yaw,pitch,aspect,u,v,.63f);
        }
        Ray(float x,float y,float z,float yaw,float pitch,float aspect,float u,float v,float tanHalf){
            o=new float[]{x,y,z};
            float c=(float)Math.cos(yaw),s=(float)Math.sin(yaw),cp=(float)Math.cos(pitch),sp=(float)Math.sin(pitch);
            float a=(2*u-1)*tanHalf*aspect,b=(1-2*v)*tanHalf;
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
        Solid closedBox;
        List<Solid> closedSections;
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
        int blocked;String obstacle="";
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
                    else if(sx<0||sz<0){
                        // Under reflection the rotation axis is an axial vector.
                        dx*=Math.signum(sz);dy*=Math.signum(sx*sz);dz*=Math.signum(sx);
                    }
                    if(owner<0&&path.endsWith("zm_d03.glb"))a.slide=true;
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
        a.parts.add(p);actions.add(a);movingObjects.add(a.owner);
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
    // A broad box is useful for culling but bridges voids under desks,
    // between chair legs and around handles. Keep separate occupied cells.
    final Map<Integer,String> labels=new HashMap<>();
    final Set<Integer> rugs=new HashSet<>();
    final Map<Integer,List<Solid>> bodies=new HashMap<>();
    private static int cell(float pos,float extent){
        return Math.max(0,Math.min(7,(int)(4+4*pos/Math.max(.0001f,extent))));
    }
    private static List<Solid> sections(Solid box,FloatBuffer data,int first,int end,List<Part> exclude){
        float[][] cells=new float[512][];
        for(int i=first;i+2<end;i+=3){
            boolean skip=false;
            for(Part p:exclude)if(i>=p.first&&i<p.end){skip=true;break;}
            if(skip)continue;
            float l=1e8f,r=-l,b=l,t=-l,n=l,f=-l;
            for(int j=i;j<i+3;j++){
                int k=j*STRIDE;
                float x=data.get(k)-box.x,z=data.get(k+2)-box.z,y=data.get(k+1);
                float u=box.c*x+box.s*z,v=box.c*z-box.s*x;
                l=Math.min(l,u);r=Math.max(r,u);n=Math.min(n,v);f=Math.max(f,v);
                b=Math.min(b,y);t=Math.max(t,y);
            }
            int key=cell((l+r)*.5f,box.w)+8*cell((n+f)*.5f,box.d)+64*cell(b+t-box.hi-box.lo,box.hi-box.lo);
            float[] q=cells[key];
            if(q==null)cells[key]=new float[]{l,r,n,f,b,t};
            else{
                q[0]=Math.min(q[0],l);q[1]=Math.max(q[1],r);
                q[2]=Math.min(q[2],n);q[3]=Math.max(q[3],f);
                q[4]=Math.min(q[4],b);q[5]=Math.max(q[5],t);
            }
        }
        List<Solid> out=new ArrayList<>();
        float yaw=(float)Math.atan2(box.s,box.c);
        for(float[] q:cells)if(q!=null){
            float u=(q[0]+q[1])*.5f,v=(q[2]+q[3])*.5f;
            out.add(new Solid(box.owner,box.x+box.c*u-box.s*v,box.z+box.s*u+box.c*v,
                yaw,q[1]-q[0],q[3]-q[2],q[4],q[5]));
        }
        return out;
    }
    void bodySections(Solid box,FloatBuffer data,int first,int end){
        List<Part> moving=new ArrayList<>();
        for(Action a:actions)if(a.owner==box.owner)moving.addAll(a.parts);
        bodies.put(box.owner,sections(box,data,first,end,moving));
    }
    private List<Solid> movingSections(Part part,Solid now){
        return sections(now,FloatBuffer.wrap(work),0,part.end-part.first,Collections.emptyList());
    }
    private float contact(Solid box,Solid o){
        float vertical=Math.min(box.hi-o.lo,o.hi-box.lo);
        if(vertical<=(rugs.contains(o.owner)?.006f:.0025f))return 0;
        return Math.min(vertical,box.overlap(o));
    }
    private void clearance(Action a){
        a.cap=1;a.blocked=0;a.obstacle="";
        // Each candidate carries its own narrow phase, including closed
        // neighbouring leaves. Never fill in the original pose of an open one.
        Map<Solid,List<Solid>> others=new LinkedHashMap<>();
        for(Solid o:solids)if(o.owner!=a.owner){
            List<Solid> parts=bodies.get(o.owner);
            others.put(o,parts!=null?parts:Collections.singletonList(o));
        }
        for(Action b:actions)if(b!=a&&b.key==null&&(b.owner!=a.owner||a.owner>=0)){
            for(Part p:b.parts){
                // Cached only for the immutable closed pose. An open part
                // always contributes its actual current position.
                if(b.t==0&&p.closedBox!=null){
                    others.put(p.closedBox,p.closedSections);
                }else{
                    Solid box=footprint(b,p,ease(b.t));
                    List<Solid> pieces=movingSections(p,box);
                    others.put(box,pieces);
                    if(b.t==0){p.closedBox=box;p.closedSections=pieces;}
                }
            }
        }
        float peak=0;
        for(Part p:a.parts){
            Solid start=footprint(a,p,0);
            List<Solid> rest=movingSections(p,start);
            Map<Solid,Float> baseline=new IdentityHashMap<>();
            ArrayList<Solid> close=new ArrayList<>();
            for(Solid o:others.keySet()){
                if(a.slide&&o.owner==Integer.MIN_VALUE&&Math.abs(start.c*o.s-start.s*o.c)<.001f&&
                   Math.abs((o.z-start.z)*o.c-(o.x-start.x)*o.s)<o.d+.06f)continue;
                if(Math.abs(o.x-start.x)+Math.abs(o.z-start.z)>6+o.w+o.d+start.w+start.d)continue;
                close.add(o);
                if(contact(start,o)>0)for(Solid part:others.get(o)){
                    float overlap=0;
                    for(Solid b:rest)overlap=Math.max(overlap,contact(b,part));
                    if(overlap>0)baseline.put(part,overlap);
                }
            }
            for(int i=1;i<=96&&!close.isEmpty();i++){
                Solid now=footprint(a,p,ease(i/96f));
                List<Solid> moving=null;
                for(Solid o:close){
                    if(contact(now,o)<=.0025f)continue;
                    if(moving==null)moving=movingSections(p,now);
                    for(Solid part:others.get(o)){
                        if(contact(now,part)<=.0025f)continue;
                        float initial=baseline.getOrDefault(part,0f);
                        for(Solid b:moving){
                            float hit=contact(b,part);
                            if(hit<=initial+.0025f)continue;
                            float cap=(i-1)/96f;
                            if(cap<a.cap){
                                a.cap=cap;a.obstacle=labels.getOrDefault(o.owner,o.owner==Integer.MIN_VALUE?"Стена":o.owner<0?"Створка":"Мебель");
                                peak=0;
                            }
                            if(cap==a.cap)peak=Math.max(peak,hit);
                        }
                    }
                }
                if(a.cap<1&&i/96f>a.cap)break;
            }
        }
        a.blocked=Math.round(peak*1000);
    }
    void capture(FloatBuffer body){
        int capacity=0;
        for(Action a:actions)for(Part p:a.parts){
            p.closedBox=null;p.closedSections=null;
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
            if(directions[visible*4+3]==0)directions[visible*4+3]=i+1;
            visible++;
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
                if(found.blocked>0)return "Препятствие · "+found.obstacle+" · открыто на "+Math.round(ease(found.cap)*100)+"%";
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
