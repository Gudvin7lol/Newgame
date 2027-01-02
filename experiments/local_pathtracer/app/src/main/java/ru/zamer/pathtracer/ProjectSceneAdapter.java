package ru.zamer.pathtracer;

import android.content.res.AssetManager;
import android.opengl.GLES30;
import org.json.*;
import java.nio.*;
import java.util.*;

/** One project geometry source for P82 raster, BVH and camera navigation. */
final class ProjectSceneAdapter implements WalkCamera.Navigation {
    // CPU vertex storage is needed only during initial GPU upload and BVH packing.
    FloatBuffer body,roof;
    final int bodyCount,roofCount,triangles,floorEnd,wallEnd;
    final int[] objectStarts,openingStarts,wallStarts;
    final String[] wallKeys,openingKeys;
    final java.util.Set<String> cut=new java.util.HashSet<>();
    void drawCut(int[] gpu){
        int next=0;
        for(int pass=0;pass<2;pass++){
            int[] starts=pass==0?wallStarts:openingStarts;
            String[] ids=pass==0?wallKeys:openingKeys;
            for(int i=0;i<ids.length;i++)if(cut.contains(ids[i])){
                if(next<starts[i])opaque(gpu,next,starts[i]);
                next=starts[i+1];
            }
        }
        if(next<bodyCount)opaque(gpu,next,bodyCount);
    }
    boolean hiddenPane(int first){
        if(first>=wallEnd||cut.isEmpty())return false;
        for(int i=0;i<openingKeys.length;i++)
            if(first>=openingStarts[i]&&first<openingStarts[i+1])return cut.contains(openingKeys[i]);
        return false;
    }
    final int ceilingEnd;
    // Keep the original vertex order for BVH packing and object picking.
    static final class Sheet {
        final int first,end;final float x,y,z;float distance;int stamp;
        Sheet(int a,int b,float x,float y,float z){first=a;end=b;this.x=x;this.y=y;this.z=z;}
    }
    private final ArrayList<Sheet> panes=new ArrayList<>(),sorted=new ArrayList<>();
    private float[][] objectBoxes,openingBoxes;
    final WalkActions actions;
    String tap(WalkActions.Ray ray){return actions.tap(ray,this,objectBoxes);}
    // Bounds come from the transformed vertices, including edge trim.
    private float[][] boundsFor(int[] starts){
        float[][] boxes=new float[starts.length-1][];
        for(int i=0;i<boxes.length;i++){
            int first=starts[i],end=starts[i+1];
            if(end-first<120)continue;
            float[] a={Float.MAX_VALUE,Float.MAX_VALUE,Float.MAX_VALUE,-Float.MAX_VALUE,-Float.MAX_VALUE,-Float.MAX_VALUE};
            for(int v=first;v<end;v++)for(int k=0;k<3;k++){
                float value=body.get(v*STRIDE+k);
                a[k]=Math.min(a[k],value);a[k+3]=Math.max(a[k+3],value);
            }
            boxes[i]=a;
        }
        return boxes;
    }
    private void collectPanes(){
        objectBoxes=boundsFor(objectStarts);
        openingBoxes=boundsFor(openingStarts);
        for(int i=0;i<bodyCount;){
            if(body.get(i*STRIDE+11)>-2.5f){i+=3;continue;}
            int start=i;
            float x=0,y=0,z=0;
            do{
                int k=i*STRIDE;x+=body.get(k);y+=body.get(k+1);z+=body.get(k+2);
                i+=3;
            }while(i<bodyCount&&body.get(i*STRIDE+11)<-2.5f&&Arrays.binarySearch(objectStarts,i)<0&&Arrays.binarySearch(openingStarts,i)<0);
            float scale=3f/(i-start);
            panes.add(new Sheet(start,i,x*scale,y*scale,z*scale));
        }
    }
    void opaque(int[] gpu,int start,int end){
        for(Sheet p:panes){
            if(p.first>=end)break;
            if(p.end<=start)continue;
            drawRange(gpu,start,p.first-start);start=p.end;
        }
        drawRange(gpu,start,end-start);
    }
    float orbitX,orbitZ;
    int cameraCalls,cameraCulled;
    // A convex box is hidden only if the projection of all eight corners lies
    // inside one solid rectangle. Door/window gaps remain visible. Never apply
    // camera occlusion to reflection, shadow or photo rays.
    static boolean hides(float[] box,float[] wall,float x,float y,float z){
        float ux=wall[2],uz=wall[3],length2=ux*ux+uz*uz;
        if(length2<.001f)return false;
        float ox=x-wall[0],oz=z-wall[1],side=ox*uz-oz*ux;
        float margin=.005f*(float)Math.sqrt(length2);
        if(Math.abs(side)<=margin)return false;
        for(int k=0;k<8;k++){
            float dx=box[(k&1)*3]-x,dy=box[1+((k>>1)&1)*3]-y,dz=box[2+(k>>2)*3]-z;
            float denom=dz*ux-dx*uz;
            if(Math.abs(denom)<.00001f)return false;
            float t=side/denom;
            if(t<=0||t>=.999f)return false;
            float h=y+dy*t;
            if(h<=wall[4]+.005f||h>=wall[5]-.005f)return false;
            float along=(ox+t*dx)*ux+(oz+t*dz)*uz;
            if(along<=margin||along>=length2-margin)return false;
        }
        return true;
    }
    private boolean hidden(float[] box,float x,float y,float z){
        for(float[] wall:actions.walls)if(hides(box,wall,x,y,z))return true;
        return false;
    }
    private int paneCursor,stamp;
    private final float[] mirrorBounds=new float[6];
    boolean mirrorHidden(float[] m,FrustumCull view,float x,float y,float z){
        float r=.5f*m[5]+.02f,h=.5f*m[6]+.02f;
        float[] b=mirrorBounds;
        b[0]=m[0]-r;b[1]=m[1]-h;b[2]=m[2]-r;
        b[3]=m[0]+r;b[4]=m[1]+h;b[5]=m[2]+r;
        return !view.visible(b)||hidden(b,x,y,z);
    }
    private void cameraSpan(int[] gpu,int start,int end){
        while(paneCursor<panes.size()){
            Sheet p=panes.get(paneCursor);
            if(p.first>=end)break;
            paneCursor++;
            if(p.end<=start)continue;
            p.stamp=stamp;
            if(p.first>start){drawRange(gpu,start,p.first-start);cameraCalls++;}
            start=p.end;
        }
        if(end>start){drawRange(gpu,start,end-start);cameraCalls++;}
    }
    void visibleBody(int[] gpu,FrustumCull camera,float x,float y,float z){
        submit(gpu,camera,x,y,z,true);
    }
    // A mirror or light needs its own frustum. Never reuse primary visibility
    // or test apartment walls from a virtual reflected eye.
    void submit(int[] gpu,FrustumCull view,float x,float y,float z,boolean primary){
        cameraCalls=cameraCulled=paneCursor=0;
        stamp++;
        int start=0;
        for(int pass=0;pass<2;pass++){
            int[] starts=pass==0?openingStarts:objectStarts;
            float[][] boxes=pass==0?openingBoxes:objectBoxes;
            for(int i=0;i<boxes.length;i++){
                float[] box=boxes[i];
                if(box==null||actions.outsideRestPose(pass==0?-2-i:i)||
                    (view.visible(box)&&(!primary||!hidden(box,x,y,z))))continue;
                cameraCulled+=(starts[i+1]-starts[i])/3;
                if(start<starts[i])cameraSpan(gpu,start,starts[i]);
                start=starts[i+1];
            }
        }
        if(start<bodyCount)cameraSpan(gpu,start,bodyCount);
    }
    boolean coversTarget(float x,float y,float z,float tx,float tz){
        // Segment from the eye to the orbit pivot. A wall behind the pivot
        // cannot obstruct the selected room.
        float dx=tx-x,dz=tz-z;
        cut.clear();int index=0;
        for(float[] w:actions.walls){
            String key=wallKeys[index++];
            float denom=dx*w[3]-dz*w[2];
            if(Math.abs(denom)<.00001f)continue;
            float u=w[0]-x,v=w[1]-z;
            float t=(u*w[3]-v*w[2])/denom;
            float s=(u*dz-v*dx)/denom;
            float at=y+t*(height*.4f-y);
            if(t>0&&t<.98f&&s>=0&&s<=1&&at>w[4]&&at<w[5])cut.add(key);
        }
        return !cut.isEmpty();
    }
    boolean hasGlass(){return !panes.isEmpty();}
    void glass(int[] gpu,float x,float y,float z,boolean walls,boolean useVisibility){
        sorted.clear();
        for(Sheet p:panes){
            if((useVisibility&&p.stamp!=stamp)||(!walls&&p.first<wallEnd)||hiddenPane(p.first))continue;
            sorted.add(p);
            float dx=x-p.x,dy=y-p.y,dz=z-p.z;
            p.distance=dx*dx+dy*dy+dz*dz;
        }
        Collections.sort(sorted,(a,b)->Float.compare(b.distance,a.distance));
        for(Sheet p:sorted)drawRange(gpu,p.first,p.end-p.first);
    }
    final ProjectTextureBank textures;
    final ArrayList<float[]> rooms=new ArrayList<>(),blocks=new ArrayList<>();
    final float homeX,homeZ,radius,height,planWidth,planDepth;
    final float[] elevation,topPlan;
    static final int MAX_WINDOWS=8;
    final float[] windowCenter=new float[MAX_WINDOWS*4],windowAxis=new float[MAX_WINDOWS*4];
    int windowCount;
    static final int MAX_LAMPS=16;
    final float[] lampPosition=new float[MAX_LAMPS*4],lampDirection=new float[MAX_LAMPS*4];
    int lampCount;
    // Solid wall spans are already split above, below and beside openings.
    static final int WALL_LIMIT=32;
    final float[] occluder=new float[WALL_LIMIT*4],heights=new float[WALL_LIMIT*2];
    int occluderCount;
    private int fixtureTag;
    private void addLamp(float x,float y,float z,float power,float nx,float ny,float nz){
        if(lampCount>=MAX_LAMPS||!Float.isFinite(x+y+z+power))return;
        int k=lampCount++*4;lampPosition[k]=x;lampPosition[k+1]=Math.max(.05f,y);lampPosition[k+2]=z;lampPosition[k+3]=power;
        lampDirection[k]=nx;lampDirection[k+1]=ny;lampDirection[k+2]=nz;lampDirection[k+3]=fixtureTag;
    }
    private static final int WIDTH=1024,STRIDE=ProjectPreviewMesh.STRIDE;
    ProjectSceneAdapter(JSONObject root,AssetManager assets)throws Exception{
        this(root,assets,null,true);
    }
    ProjectSceneAdapter(JSONObject root,AssetManager assets,java.io.File cache,boolean interactive)throws Exception{
        ProjectPreviewMesh.Scene scene=ProjectPreviewMesh.fromJson(root,assets,cache,interactive);
        actions=scene.actions;objectStarts=scene.objectStarts;
        wallStarts=scene.wallStarts;
        wallKeys=new String[wallStarts.length-1];
        openingKeys=new String[scene.openingStarts.length-1];
        for(int i=0;i<wallKeys.length;i++)wallKeys[i]=root.getJSONArray("walls").getJSONObject(i).optString("wallId","#"+i);
        for(int i=0;i<openingKeys.length;i++)openingKeys[i]=root.getJSONArray("openings").getJSONObject(i).optString("wallId","?");
        openingStarts=scene.openingStarts;ceilingEnd=scene.ceilingEnd;
        radius=scene.radius;height=scene.height;floorEnd=scene.floorEnd;wallEnd=scene.wallEnd;
        body=scene.body.buffer();roof=scene.roof.buffer();
        bodyCount=scene.body.count();roofCount=scene.roof.count();
        triangles=(bodyCount+roofCount)/3;textures=scene.textures;
        // Tint only the non-metallic, opaque body panels. Leave fittings, glass
        // and the underside in their authored finish, including animated parts.
        JSONArray models=root.getJSONArray("objects");
        for(int i=0;i<models.length()&&i+1<objectStarts.length;i++){
            JSONObject obj=models.getJSONObject(i);
            String main=obj.optString("finish","");
            String[] finishes={obj.optString("baseFinish",""),main,obj.optString("topFinish",main)};
            float floor=(float)(obj.getDouble("elevation")*.001);
            float span=(float)(obj.getJSONArray("size").getDouble(1)*.001);
            if(main.isEmpty()&&finishes[0].isEmpty()&&finishes[2].isEmpty())continue;
            for(int zone=0;zone<3;zone++){
            String finish=finishes[zone];
            if(finish.isEmpty())continue;
            float[] tint=finish.equals("oak")?new float[]{1f,.68f,.40f}:
                finish.equals("slate")?new float[]{.35f,.34f,.33f}:
                finish.equals("linen")?new float[]{1f,.91f,.79f}:null;
            if(tint==null)continue;
            float split=floor+.18f*span,upper=floor+.92f*span;
            for(int j=objectStarts[i];j+2<objectStarts[i+1];j+=3){
                float y=(body.get(j*STRIDE+1)+body.get((j+1)*STRIDE+1)+body.get((j+2)*STRIDE+1))/3;
                if((y<split?0:y<upper?1:2)!=zone)continue;
                for(int vertex=j;vertex<j+3;vertex++){
                int k=vertex*STRIDE;
                if(body.get(k+11)<-2.5f||body.get(k+13)>.55f)continue;
                for(int c=6;c<9;c++)body.put(k+c,body.get(k+c)*tint[c-6]);
                if(body.get(k+11)<-.5f)body.put(k+12,finish.equals("linen")?.86f:.51f);
                }
            }
            }
        }
        if(interactive){collectPanes();actions.capture(body);}
        if(triangles<1)throw new IllegalArgumentException("Empty project mesh");
        JSONArray bounds=root.getJSONArray("bounds");
        planWidth=Math.max(.1f,(float)((bounds.getDouble(2)-bounds.getDouble(0))*.001));
        planDepth=Math.max(.1f,(float)((bounds.getDouble(3)-bounds.getDouble(1))*.001));
        double ox=(bounds.getDouble(0)+bounds.getDouble(2))*.5,oz=(bounds.getDouble(1)+bounds.getDouble(3))*.5;
        JSONArray pivot=root.optJSONArray("orbitCenter");
        if(pivot!=null&&pivot.length()==2){
            orbitX=(float)Math.max(-planWidth*.5,Math.min(planWidth*.5,(pivot.getDouble(0)-ox)*.001));
            orbitZ=(float)Math.max(-planDepth*.5,Math.min(planDepth*.5,(pivot.getDouble(1)-oz)*.001));
        }
        JSONObject tp=root.optJSONObject("topPlanView");
        if(tp==null)topPlan=null;
        else{
            JSONArray c=tp.getJSONArray("center");
            topPlan=new float[]{(float)((c.getDouble(0)-ox)*.001),
                (float)((c.getDouble(1)-oz)*.001),
                (float)(tp.getDouble("width")*.001),
                (float)(tp.getDouble("height")*.001)};
            for(float v:topPlan)if(!Float.isFinite(v))throw new IllegalArgumentException("Invalid top plan camera");
            if(topPlan[2]<=0||topPlan[3]<=0||!tp.optBoolean("northUp")||!tp.optBoolean("hideCeiling"))
                throw new IllegalArgumentException("Invalid top plan dimensions or orientation");
        }
        JSONObject ev=root.optJSONObject("elevationView");
        if(ev==null)elevation=null;
        else{
            JSONArray c=ev.getJSONArray("center"),r=ev.getJSONArray("right"),n=ev.getJSONArray("inward");
            elevation=new float[]{(float)((c.getDouble(0)-ox)*.001),(float)((c.getDouble(1)-oz)*.001),
                (float)r.getDouble(0),(float)r.getDouble(1),(float)(ev.getDouble("width")*.001),(float)(ev.getDouble("height")*.001),
                (float)n.getDouble(0),(float)n.getDouble(1),(float)(ev.getDouble("cutDepth")*.001),(float)(ev.getDouble("backDepth")*.001)};
            for(float v:elevation)if(!Float.isFinite(v))throw new IllegalArgumentException("Invalid elevation frame");
            if(elevation[4]<=0||elevation[5]<=0||elevation[8]<=0||elevation[9]<=0||Math.abs(Math.hypot(elevation[2],elevation[3])-1)>.001||Math.abs(Math.hypot(elevation[6],elevation[7])-1)>.001||Math.abs(elevation[2]*elevation[6]+elevation[3]*elevation[7])>.001)throw new IllegalArgumentException("Invalid elevation dimensions");
        }
        JSONArray floors=root.getJSONArray("floors");
        for(int i=0;i<floors.length();i++){
            JSONArray p=floors.getJSONObject(i).getJSONArray("polygon");float[] room=new float[p.length()*2];
            for(int k=0;k<p.length();k++){JSONArray v=p.getJSONArray(k);room[k*2]=(float)((v.getDouble(0)-ox)*.001);room[k*2+1]=(float)((v.getDouble(1)-oz)*.001);}
            rooms.add(room);
        }
        for(String key:new String[]{"walls","objects"}){
            JSONArray items=root.getJSONArray(key);
            for(int i=0;i<items.length();i++){
                JSONObject o=items.getJSONObject(i);boolean wall=key.equals("walls");
                JSONArray c=o.getJSONArray("center"),size=wall?null:o.getJSONArray("size");
                double bottom=o.getDouble(wall?"bottom":"elevation"),height=wall?o.getDouble("height"):size.getDouble(1);
                actions.solids.add(new WalkActions.Solid(wall?Integer.MIN_VALUE:i,
                    (float)((c.getDouble(0)-ox)*.001),(float)((c.getDouble(1)-oz)*.001),
                    (float)o.getDouble("angleRad"),(float)(.001*(wall?o.getDouble("length"):size.getDouble(0))),
                    (float)(.001*(wall?o.getDouble("thickness"):size.getDouble(2))),(float)bottom*.001f,(float)(bottom+height)*.001f));
                if(interactive&&!wall){
                    String label=o.optString("label","");
                    actions.labels.put(i,label.isEmpty()?"Мебель":label);
                    if("zm_dec03".equals(o.optString("catalogId")))actions.rugs.add(i);
                    actions.bodySections(actions.solids.get(actions.solids.size()-1),body,objectStarts[i],objectStarts[i+1]);
                }
                if(wall){
                    float cx=(float)((c.getDouble(0)-ox)*.001),cz=(float)((c.getDouble(1)-oz)*.001);
                    float a=(float)o.getDouble("angleRad"),half=(float)o.getDouble("length")*.0005f;
                    float dx=(float)Math.cos(a)*half,dz=(float)Math.sin(a)*half;
                    actions.walls.add(new float[]{cx-dx,cz-dz,dx*2,dz*2,(float)bottom*.001f,(float)(bottom+height)*.001f});
                    if(occluderCount<WALL_LIMIT){
                    int j=occluderCount++*4;
                    occluder[j]=cx-dx;occluder[j+1]=cz-dz;occluder[j+2]=dx*2;occluder[j+3]=dz*2;
                    heights[j/2]=(float)bottom*.001f;heights[j/2+1]=(float)(bottom+height)*.001f;
                    }
                }
                if(bottom>=1700||bottom+height<=100)continue;
                float w=(float)(.0005*(wall?o.getDouble("length"):size.getDouble(0)));
                float d=(float)(.0005*(wall?o.getDouble("thickness"):size.getDouble(2)));
                float angle=(float)o.getDouble("angleRad");
                blocks.add(new float[]{(float)((c.getDouble(0)-ox)*.001),(float)((c.getDouble(1)-oz)*.001),w,d,(float)Math.cos(angle),(float)Math.sin(angle)});
            }
        }
        // Measured window apertures, not the fixed demo's emitter.
        JSONArray openings=root.optJSONArray("openings");
        if(openings!=null)for(int i=0;i<openings.length()&&windowCount<MAX_WINDOWS;i++){
            JSONObject o=openings.getJSONObject(i);
            if(!"window".equals(o.optString("type")))continue;
            JSONArray c=o.getJSONArray("center");
            float w=(float)(o.getDouble("width")*.001),h=(float)(o.getDouble("height")*.001);
            if(w<=.12f||h<=.12f)continue;
            float angle=(float)o.getDouble("angleRad");int k=windowCount++*4;
            windowCenter[k]=(float)((c.getDouble(0)-ox)*.001);
            windowCenter[k+1]=(float)(o.getDouble("sillHeight")*.001)+h*.5f;
            windowCenter[k+2]=(float)((c.getDouble(1)-oz)*.001);
            windowCenter[k+3]=Math.max(.01f,(float)(o.getDouble("thickness")*.0005));
            windowAxis[k]=(float)Math.cos(angle);windowAxis[k+1]=(float)Math.sin(angle);
            windowAxis[k+2]=Math.max(.04f,w*.5f-.045f);windowAxis[k+3]=Math.max(.04f,h*.5f-.045f);
        }
        // Fixture geometry and the electrical schedule share the same snapshot.
        // Flutter already removes electrical duplicates represented by objects.
        JSONArray fixtures=root.optJSONArray("objects");
        JSONArray electrical=root.optJSONArray("electrical");
        int spare=MAX_LAMPS;
        if(fixtures!=null)for(int i=0;i<fixtures.length();i++)
            if("lighting".equals(fixtures.getJSONObject(i).optString("type")))spare--;
        if(electrical!=null)for(int i=0;i<electrical.length();i++){
            String t=electrical.getJSONObject(i).optString("type");
            if("ceilingLight".equals(t)||"wallLight".equals(t))spare--;
        }
        if(fixtures!=null)for(int i=0;i<fixtures.length()&&lampCount<MAX_LAMPS;i++){
            JSONObject o=fixtures.getJSONObject(i);if(!"lighting".equals(o.optString("type")))continue;
            JSONArray c=o.getJSONArray("center"),s=o.getJSONArray("size");
            float y=(float)(o.getDouble("elevation")*.001);
            float fx=(float)((c.getDouble(0)-ox)*.001),fz=(float)((c.getDouble(1)-oz)*.001);
            float fh=(float)s.getDouble(1)*.001f,fd=(float)s.getDouble(2)*.001f;
            fixtureTag++;
            String fixture="fixture:"+o.optString("id");
            actions.lamps.add(fixture);
            String path=o.optString("modelAsset","");
            float a=(float)(o.getDouble("angleRad")-o.optDouble("modelYaw",0));
            float ca=(float)Math.cos(a),sa=(float)Math.sin(a),fw=(float)s.getDouble(0)*.001f;
            if(path.endsWith("zm_lt04.glb")){
                // Preserve capacity for other fixtures; all three optics
                // have one stable ID even after the active list is compacted.
                int side=spare>=2?1:0;spare-=2*side;
                for(int head=-side;head<=side;head++){
                    if(head>-side)actions.lamps.add(fixture);
                    float u=head*.366f*fw,v=.061f*fd;
                    float dx=head*.23f,dy=head==0?-.975f:-.948f,dz=.22f;
                    float nx=ca*dx-sa*dz,nz=sa*dx+ca*dz;
                    addLamp(fx+ca*u-sa*v+nx*.036f,y+fh*.048f+dy*.036f,
                        fz+sa*u+ca*v+nz*.036f,5f/(side*2+1),nx,dy,nz);
                }
            }else if(path.endsWith("zm_lt03.glb")){
                float u=fw*.18f+.013f;
                addLamp(fx+ca*u,y-.026f,fz+sa*u,3,ca*.35f,-.937f,sa*.35f);
            }else if(path.endsWith("zm_lt05.glb")){
                float angle=(float)o.getDouble("angleRad"),nx=-(float)Math.sin(angle),nz=(float)Math.cos(angle);
                addLamp(fx+nx*(fd*.5f+.025f),y+fh*.675f,fz+nz*(fd*.5f+.025f),2.6f,nx*.8f,-.6f,nz*.8f);
            }else if(path.endsWith("zm_lt06.glb")){
                addLamp(fx+ca*.28f*fw,y+fh*.85f,fz+sa*.28f*fw,3.8f,0,-1,0);
            }else addLamp(fx,Math.max(.075f,y-.055f),fz,path.endsWith("zm_lt03.glb")?3:5,0,-1,0);
        }
        if(electrical!=null)for(int i=0;i<electrical.length()&&lampCount<MAX_LAMPS;i++){
            JSONObject e=electrical.getJSONObject(i);String type=e.optString("type");
            if(!"ceilingLight".equals(type)&&!"wallLight".equals(type))continue;
            JSONArray c=e.getJSONArray("center");
            float x=(float)((c.getDouble(0)-ox)*.001),z=(float)((c.getDouble(1)-oz)*.001),y=(float)(e.getDouble("height")*.001);
            fixtureTag++;actions.lamps.add(e.optString("id"));
            float watts=(float)e.optDouble("powerW",0);
            float power=watts>0?Math.max(.5f,Math.min(30f,watts*.4f)):4f;
            if("ceilingLight".equals(type))addLamp(x,y-.07f,z,power,0,-1,0);
            else{
                float side=e.optInt("wallSide",1)==-1?-1:1,angle=(float)e.optDouble("angleRad",0);
                float nx=-(float)Math.sin(angle)*side,nz=(float)Math.cos(angle)*side;
                float offset=(float)e.optDouble("thickness",100)*.0005f+.11f;
                addLamp(x+nx*offset,y,z+nz*offset,watts>0?power:2.4f,nx,0,nz);
            }
        }
        actions.initialize(this);
        float hx=0,hz=0;boolean found=clear(hx,hz);
        for(float[] room:rooms){
            if(found)break;
            float minX=Float.POSITIVE_INFINITY,maxX=-minX,minZ=minX,maxZ=-minX;
            for(int i=0;i<room.length;i+=2){minX=Math.min(minX,room[i]);maxX=Math.max(maxX,room[i]);minZ=Math.min(minZ,room[i+1]);maxZ=Math.max(maxZ,room[i+1]);}
            for(int iz=0;iz<21&&!found;iz++)for(int ix=0;ix<21&&!found;ix++){
                float x=minX+(maxX-minX)*(ix+.5f)/21,z=minZ+(maxZ-minZ)*(iz+.5f)/21;
                if(clear(x,z)){hx=x;hz=z;found=true;}
            }
        }
        homeX=hx;homeZ=hz;
    }
    private static boolean inside(float[] p,float x,float z){
        boolean in=false;
        for(int i=0,j=p.length-2;i<p.length;j=i,i+=2){
            float a=p[i+1],b=p[j+1];
            if((a>z)!=(b>z)&&x<(p[j]-p[i])*(z-a)/(b-a)+p[i])in=!in;
        }
        return in;
    }
    public boolean clear(float x,float z){
        if(!Float.isFinite(x)||!Float.isFinite(z))return false;
        boolean in=false;
        for(float[] room:rooms)if(inside(room,x,z)){in=true;break;}
        if(!in)return false;
        for(float[] b:blocks){
            float dx=x-b[0],dz=z-b[1],u=dx*b[4]+dz*b[5],v=-dx*b[5]+dz*b[4];
            float a=Math.max(0,Math.abs(u)-b[2]),d=Math.max(0,Math.abs(v)-b[3]);
            if(a*a+d*d<WalkCamera.RADIUS*WalkCamera.RADIUS)return false;
        }
        return true;
    }
    public boolean freeClear(float x,float z){return Float.isFinite(x)&&Float.isFinite(z)&&Math.hypot(x,z)<=radius+1.5f;}
    public float homeX(){return homeX;}public float homeZ(){return homeZ;}
    long releaseCpuGeometry(){
        long bytes=4L*STRIDE*(bodyCount+roofCount);
        body=roof=null;order=null;centers=null;nodes=null;
        return bytes;
    }
    // Only on a changed pose at capture time. Reuse GPU geometry without
    // retaining another permanent copy of the full scene in the Java heap.
    private FloatBuffer readPose(int id,int count){
        if(count==0)return null;
        GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,id);
        Buffer map=GLES30.glMapBufferRange(GLES30.GL_ARRAY_BUFFER,0,count*STRIDE*4,GLES30.GL_MAP_READ_BIT);
        if(!(map instanceof ByteBuffer))throw new IllegalStateException("Scene readback");
        return ((ByteBuffer)map).order(ByteOrder.nativeOrder()).asFloatBuffer();
    }
    private boolean unmap(int id){
        GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,id);
        return GLES30.glUnmapBuffer(GLES30.GL_ARRAY_BUFFER);
    }
    Packed repack(int[] gpu,int[] ceiling){
        return repack(gpu,ceiling,null);
    }
    Packed repack(int[] gpu,int[] ceiling,Rows sink){
        try{
            body=readPose(gpu[1],bodyCount);roof=readPose(ceiling[1],roofCount);
            return pack(sink);
        }finally{
            boolean ok=body==null||unmap(gpu[1]);
            if(roof!=null)ok&=unmap(ceiling[1]);
            GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,0);
            releaseCpuGeometry();
            if(!ok)throw new IllegalStateException("Invalid GPU geometry");
        }
    }
    private float v(int vertex,int field){
        return vertex<bodyCount?body.get(vertex*STRIDE+field):roof.get((vertex-bodyCount)*STRIDE+field);
    }
    int[] upload(FloatBuffer data,int count){
        if(count==0)return new int[3];
        int[] va=new int[1],vb=new int[1];GLES30.glGenVertexArrays(1,va,0);GLES30.glGenBuffers(1,vb,0);
        GLES30.glBindVertexArray(va[0]);GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,vb[0]);data.position(0);
        // Avoid another full-sized driver staging allocation on mobile GPUs.
        int bytes=count*STRIDE*4;
        if(bytes<=4*1024*1024){
            GLES30.glBufferData(GLES30.GL_ARRAY_BUFFER,bytes,data,GLES30.GL_STATIC_DRAW);
        }else{
            GLES30.glBufferData(GLES30.GL_ARRAY_BUFFER,bytes,null,GLES30.GL_STATIC_DRAW);
            int err=GLES30.glGetError();
            if(err!=0)throw new IllegalStateException("3D buffer allocation GL "+err);
            FloatBuffer part=data.duplicate();
            for(int i=0;i<count*STRIDE;){
                int n=Math.min(262144,count*STRIDE-i);
                part.limit(i+n);part.position(i);
                GLES30.glBufferSubData(GLES30.GL_ARRAY_BUFFER,4*i,4*n,part.slice());
                i+=n;
            }
        }
        int[] locations={0,1,2,5,6,7},sizes={3,3,3,2,4,1},offsets={0,12,24,36,44,60};
        for(int i=0;i<locations.length;i++){GLES30.glEnableVertexAttribArray(locations[i]);GLES30.glVertexAttribPointer(locations[i],sizes[i],GLES30.GL_FLOAT,false,STRIDE*4,offsets[i]);}
        GLES30.glBindVertexArray(0);GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER,0);
        int err=GLES30.glGetError();if(err!=0)throw new IllegalStateException("Project mesh GL "+err);
        return new int[]{va[0],vb[0],count};
    }
    static void draw(int[] mesh){drawRange(mesh,0,mesh[2]);}
    static void drawRange(int[] mesh,int start,int count){if(count>0){GLES30.glBindVertexArray(mesh[0]);GLES30.glDrawArrays(GLES30.GL_TRIANGLES,start,count);}}
    static final class Packed {
        final ByteBuffer nodes,triangles;final int nodeCount,nodeRows,triangleRows;
        Packed(ByteBuffer n,ByteBuffer t,int count,int nr,int tr){nodes=n;triangles=t;nodeCount=count;nodeRows=nr;triangleRows=tr;}
    }
    private int[] order;private float[] centers,nodes;private int nodeCount;
    private void select(int lo,int hi,int mid,int axis){
        while(lo<hi){
            float pivot=centers[order[(lo+hi)>>>1]*3+axis];int l=lo,r=hi;
            while(l<=r){
                while(centers[order[l]*3+axis]<pivot)l++;
                while(centers[order[r]*3+axis]>pivot)r--;
                if(l<=r){int t=order[l];order[l++]=order[r];order[r--]=t;}
            }
            if(mid<=r)hi=r;else if(mid>=l)lo=l;else return;
        }
    }
    private void build(int start,int end){
        int node=nodeCount++,off=node*8;float[] lo={Float.POSITIVE_INFINITY,Float.POSITIVE_INFINITY,Float.POSITIVE_INFINITY},hi={-lo[0],-lo[1],-lo[2]};
        for(int i=start;i<end;i++)for(int k=0;k<3;k++)for(int d=0;d<3;d++){
            float p=v(order[i]*3+k,d);lo[d]=Math.min(lo[d],p);hi[d]=Math.max(hi[d],p);
        }
        for(int d=0;d<3;d++){nodes[off+d]=lo[d]-.00001f;nodes[off+4+d]=hi[d]+.00001f;}
        if(end-start<=4)nodes[off+7]=(start<<3)|(end-start);
        else{
            nodes[off+7]=-1;int axis=0;
            for(int d=1;d<3;d++)if(hi[d]-lo[d]>hi[axis]-lo[axis])axis=d;
            int mid=(start+end)>>>1;select(start,end-1,mid,axis);build(start,mid);build(mid,end);
        }
        nodes[off+3]=nodeCount;
    }
    private static int rows(int texels){return (texels+WIDTH-1)/WIDTH;}
    private static ByteBuffer bytes(int rows){return ByteBuffer.allocateDirect(rows*WIDTH*16).order(ByteOrder.nativeOrder());}
    boolean fitsPhoto(int maxTexture){
        // Eight RGBA texels per triangle. Leaf offsets are exact integers in float32.
        return WIDTH<=maxTexture && 8L*triangles<=WIDTH*(long)maxTexture
            && 8L*triangles<=(1L<<24);
    }
    // The test harness keeps a contiguous reference image. Android streams
    // both tables into immutable textures in <=1 MiB transfers.
    interface Rows {
        void upload(boolean tree,int total,int offset,int count,ByteBuffer data);
    }
    Packed pack(){return pack(null);}
    Packed pack(Rows sink){
        // Each split produces children with at least two triangles, so nodes <= triangles.
        order=new int[triangles];centers=new float[triangles*3];nodes=new float[triangles*8];nodeCount=0;
        for(int i=0;i<triangles;i++){order[i]=i;for(int d=0;d<3;d++)centers[i*3+d]=(v(i*3,d)+v(i*3+1,d)+v(i*3+2,d))/3;}
        build(0,triangles);
        int nr=rows(nodeCount*2),tr=rows(triangles*8);
        centers=null;
        final int batch=64;
        ByteBuffer n=bytes(sink==null?nr:batch),t=sink==null?bytes(tr):n;
        if(sink==null){
            for(int i=0;i<nodeCount*8;i++)n.putFloat(nodes[i]);
        }else{
            for(int y=0;y<nr;y+=batch){
                int height=Math.min(batch,nr-y),k=y*WIDTH*4;
                n.clear();
                FloatBuffer values=n.asFloatBuffer();
                values.put(nodes,k,Math.min(height*WIDTH*4,nodeCount*8-k));
                while(values.position()<height*WIDTH*4)values.put(0f);
                n.limit(height*WIDTH*16);
                sink.upload(true,nr,y,height,n);
            }
            t.clear();
        }
        nodes=null;
        int offset=0;
        float[] uv=new float[6];
        for(int i=0;i<triangles;i++){
            int b=order[i]*3;
            float finish=v(b,11);
            float rough=finish<-.5f?v(b,12):finish>.5f?(finish<1.5f?.46f:.57f):.68f;
            float metal=finish<-.5f?v(b,13):0;
            int material=Math.round(Math.max(0,Math.min(1,rough))*31)+32*Math.round(Math.max(0,Math.min(1,metal))*31);
            int layer=finish< -1.5f&&finish> -2.5f?(int)v(b,14):-1;
            for(int k=0;k<3;k++){uv[k*2]=v(b+k,9);uv[k*2+1]=v(b+k,10);}
            for(int k=0;k<3;k++){for(int d=0;d<3;d++)t.putFloat(v(b+k,d)-(k==0?0:v(b,d)));t.putFloat(uv[k]);}
            for(int k=0;k<3;k++){for(int d=3;d<6;d++)t.putFloat(v(b+k,d));t.putFloat(uv[k+3]);}
            for(int d=6;d<9;d++)t.putFloat(v(b,d));
            t.putFloat(material+1024*(layer+1));
            // Project-only eighth texel: measured finish and actual board/tile layout.
            t.putFloat(finish);t.putFloat(v(b,12));t.putFloat(v(b,13));
            // Textured geometry already stores its layer in the material code.
            t.putFloat(finish>1.5f||finish<-.5f?v(b,15):v(b,14));
            if(sink!=null&&(!t.hasRemaining()||i==triangles-1)){
                int h=Math.min(batch,tr-offset);
                while(t.position()<h*WIDTH*16)t.putFloat(0);
                t.flip();sink.upload(false,tr,offset,h,t);
                offset+=h;t.clear();
            }
        }
        n.rewind();t.rewind();order=null;centers=null;nodes=null;
        return new Packed(n,t,nodeCount,nr,tr);
    }
}
