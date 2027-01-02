package ru.zamer.pathtracer;

import android.content.res.AssetManager;
import android.opengl.Matrix;
import org.json.*;
import java.io.*;
import java.nio.*;
import java.nio.charset.StandardCharsets;
import java.util.*;

/** Static GLB 2.0 triangles from Flutter assets, with bounded memory. */
final class ProjectGlb {
    private static final class Access {
        final ByteBuffer b;final int start,stride,count,type;
        Access(JSONObject root,ByteBuffer b,int id,int components)throws Exception{
            this.b=b;
            JSONObject a=root.getJSONArray("accessors").getJSONObject(id);
            if(a.has("sparse")||!a.getString("type").equals(components==1?"SCALAR":components==2?"VEC2":"VEC3"))
                throw new IOException("Accessor shape");
            type=a.getInt("componentType");count=a.getInt("count");
            int bytes=type==5126||type==5125?4:type==5123?2:type==5121?1:0;
            if(count<1||bytes==0||(components==1?type==5126:type!=5126))
                throw new IOException("Accessor type");
            JSONObject v=root.getJSONArray("bufferViews").getJSONObject(a.getInt("bufferView"));
            if(v.getInt("buffer")!=0||v.has("extensions"))throw new IOException("Unsupported buffer");
            int base=v.optInt("byteOffset",0),size=v.getInt("byteLength"),offset=a.optInt("byteOffset",0);
            stride=v.optInt("byteStride",bytes*components);
            if(base<0||size<0||offset<0||stride<bytes*components||
               (long)offset+(long)(count-1)*stride+bytes*components>size||
               (long)base+size>b.limit())throw new IOException("Accessor bounds");
            start=base+offset;
        }
        float f(int i,int k)throws IOException{
            if(i<0||i>=count)throw new IOException("Vertex index");
            float v=b.getFloat(start+i*stride+k*4);
            if(!Float.isFinite(v))throw new IOException("Nonfinite mesh");
            return v;
        }
        int index(int i){
            int at=start+i*stride;
            return type==5121?b.get(at)&255:type==5123?b.getShort(at)&65535:b.getInt(at);
        }
    }
    private JSONObject root;private ByteBuffer bin;
    private final ProjectTextureBank textures;private final String assetPath;
    private final VertexPages pages=new VertexPages(ProjectGlb.STRIDE);private int used;
    final float[] min={Float.POSITIVE_INFINITY,Float.POSITIVE_INFINITY,Float.POSITIVE_INFINITY};
    final float[] max={Float.NEGATIVE_INFINITY,Float.NEGATIVE_INFINITY,Float.NEGATIVE_INFINITY};
    private ProjectGlb(JSONObject r,ByteBuffer b,ProjectTextureBank textures,String assetPath){root=r;bin=b;this.textures=textures;this.assetPath=assetPath;}
    private static final int STRIDE=16;
    private String partName="";
    int count(){return used/STRIDE;}
    float get(int i,int j){return pages.get(i*STRIDE+j);}
    static ProjectGlb load(AssetManager assets,String path)throws Exception{return load(assets,path,null);}
    static ProjectGlb load(AssetManager assets,String path,ProjectTextureBank textures)throws Exception{
        return load(assets,path,textures,0);
    }
    static ProjectGlb load(AssetManager assets,String path,ProjectTextureBank textures,int level)throws Exception{
        if(!path.startsWith("assets/models/")||!path.endsWith(".glb")||path.contains(".."))
            throw new IOException("Asset path");
        byte[] raw;
        try(DataInputStream in=new DataInputStream(assets.open("flutter_assets/"+path))){
            // AssetInputStream reports the remaining bytes of the packaged asset.
            int length=in.available();
            if(length<20)throw new IOException("GLB header");
            raw=new byte[length];
            in.readFully(raw);
            if(in.read()!=-1)throw new IOException("GLB length");
        }
        if(raw[0]=='Z' && raw[1]=='M' && raw[2]=='P' && raw[3]=='1') {
            raw=restoreShared(raw,name->assets.open("flutter_assets/assets/zamer157/shared/"+name));
        }
        if(level>0){
            String key=path.substring(path.lastIndexOf('/')+1,path.length()-4);
            try(DataInputStream patch=new DataInputStream(assets.open(
                    "flutter_assets/assets/zamer157/shared/"+key+"."+level+".bin"))){
                raw=applyIndices(raw,patch);
            }catch(IOException optional){ /* Full detail if no safe reduction exists. */ }
        }
        ByteBuffer b=ByteBuffer.wrap(raw).order(ByteOrder.LITTLE_ENDIAN);
        if(b.remaining()<20||b.getInt()!=0x46546c67||b.getInt()!=2||b.getInt()!=raw.length)throw new IOException("GLB header");
        JSONObject root=null;ByteBuffer bin=null;
        while(b.remaining()>=8){
            int len=b.getInt(),kind=b.getInt();
            if(len<0||len>b.remaining())throw new IOException("GLB chunk");
            int end=b.position()+len;
            if(kind==0x4e4f534a){byte[] json=new byte[len];b.get(json);root=new JSONObject(new String(json,StandardCharsets.UTF_8));}
            else if(kind==0x004e4942){bin=b.slice().order(ByteOrder.LITTLE_ENDIAN);bin.limit(len);}
            b.position(end);
        }
        if(root==null||bin==null)throw new IOException("GLB data");
        if(textures!=null)textures.inspectSource(root,bin);
        ProjectGlb model=new ProjectGlb(root,bin,textures,path);
        JSONArray nodes=root.getJSONArray("scenes").getJSONObject(root.optInt("scene",0)).getJSONArray("nodes");
        float[] identity=new float[16];Matrix.setIdentityM(identity,0);
        Set<Integer> stack=new HashSet<>();
        for(int i=0;i<nodes.length();i++)model.node(nodes.getInt(i),identity,stack);
        if(model.count()==0)throw new IOException("Empty model");
        for(int i=0;i<3;i++)if(model.max[i]-model.min[i]<1e-6f)throw new IOException("Degenerate bounds");
        model.root=null;model.bin=null;return model;
    }
    static byte[] applyIndices(byte[] original,DataInputStream patch)throws IOException{
        byte[] raw=original.clone();
        int end=0;
        while(patch.available()>0){
            int start=Integer.reverseBytes(patch.readInt());
            int size=Integer.reverseBytes(patch.readInt());
            if(size<=0||start<end||start>raw.length-size)throw new IOException("Index range");
            patch.readFully(raw,start,size);
            end=start+size;
        }
        return raw;
    }
    interface ImageSource { InputStream open(String name) throws IOException; }
    static byte[] restoreShared(byte[] data,ImageSource images)throws IOException{
        ByteBuffer header=ByteBuffer.wrap(data).order(ByteOrder.LITTLE_ENDIAN);
        if(header.getInt()!=0x31504d5a)throw new IOException("Model package");
        int length=header.getInt(),count=header.getInt();
        if(length<20||length>67108864||count<0||count>4096)throw new IOException("Model size");
        byte[] raw=new byte[length];
        int pos=12+12*count,dst=0;
        for(int i=0;i<count;i++){
            int start=header.getInt(),size=header.getInt(),key=header.getInt();
            if(start<dst||size<0||start>length-size)throw new IOException("Image range");
            System.arraycopy(data,pos,raw,dst,start-dst);
            pos+=start-dst;
            try(DataInputStream in=new DataInputStream(images.open("t"+key+".bin"))){
                in.readFully(raw,start,size);
                if(in.read()!=-1)throw new IOException("Texture length");
            }
            dst=start+size;
        }
        if(data.length-pos!=length-dst)throw new IOException("Model length");
        System.arraycopy(data,pos,raw,dst,length-dst);
        return raw;
    }

    private static float part(JSONArray a,int i,float fallback)throws JSONException{
        float v=a==null?fallback:(float)a.getDouble(i);
        if(!Float.isFinite(v))throw new JSONException("Transform");return v;
    }
    private void node(int id,float[] parent,Set<Integer> stack)throws Exception{
        if(stack.size()>=64||!stack.add(id))throw new IOException("Node depth");
        JSONObject node=root.getJSONArray("nodes").getJSONObject(id);
        if(node.has("skin")||node.has("weights")||(node.has("extensions") && (node.getJSONObject("extensions").length()!=1 || !node.getJSONObject("extensions").has("KHR_lights_punctual"))))throw new IOException("Unsupported node");
        float[] l=new float[16];Matrix.setIdentityM(l,0);
        JSONArray mat=node.optJSONArray("matrix");
        if(mat!=null){for(int i=0;i<16;i++)l[i]=part(mat,i,0);}
        else{
            JSONArray t=node.optJSONArray("translation"),q=node.optJSONArray("rotation"),s=node.optJSONArray("scale");
            float x=part(q,0,0),y=part(q,1,0),z=part(q,2,0),w=part(q,3,1);
            float len=(float)Math.sqrt(x*x+y*y+z*z+w*w);
            if(len<1e-8f||!Float.isFinite(len))throw new IOException("Quaternion");
            x/=len;y/=len;z/=len;w/=len;
            l[0]=1-2*(y*y+z*z);l[1]=2*(x*y+z*w);l[2]=2*(x*z-y*w);
            l[4]=2*(x*y-z*w);l[5]=1-2*(x*x+z*z);l[6]=2*(y*z+x*w);
            l[8]=2*(x*z+y*w);l[9]=2*(y*z-x*w);l[10]=1-2*(x*x+y*y);
            Matrix.scaleM(l,0,part(s,0,1),part(s,1,1),part(s,2,1));
            l[12]=part(t,0,0);l[13]=part(t,1,0);l[14]=part(t,2,0);
        }
        float[] world=new float[16];Matrix.multiplyMM(world,0,parent,0,l,0);
        if(node.has("mesh")){
            JSONArray p=root.getJSONArray("meshes").getJSONObject(node.getInt("mesh")).getJSONArray("primitives");
            partName=assetPath.endsWith("/zm_l02.glb")?node.optString("name",""):"";
            // These GLBs put the LED behind a closed metal end cap.
            // Move only the optical insert 4 mm along its local optical axis.
            if((assetPath.endsWith("zm_lt03.glb")||assetPath.endsWith("zm_lt04.glb"))
                    &&node.optString("name","").contains("LED diffuser")){
                for(int k=0;k<3;k++)world[12+k]+=.004f*world[4+k];
            }
            for(int i=0;i<p.length();i++)primitive(p.getJSONObject(i),world);
        }
        JSONArray children=node.optJSONArray("children");
        if(children!=null)for(int i=0;i<children.length();i++)node(children.getInt(i),world,stack);
        stack.remove(id);
    }
    private static float[] unit(float x,float y,float z)throws IOException{
        float n=(float)Math.sqrt(x*x+y*y+z*z);
        if(!Float.isFinite(n)||n<1e-9f)throw new IOException("Normal");
        return new float[]{x/n,y/n,z/n};
    }
    private static float factor(JSONObject pbr,String key)throws JSONException{
        double v=pbr.has(key)?pbr.getDouble(key):1.;
        if(!Double.isFinite(v))throw new JSONException("Nonfinite material factor");
        return (float)Math.max(0,Math.min(1,v));
    }
    // Lino R3.1 in metres. Evaluate piping and cloth with the same field.
    // The deformation is an authored rest pose, not a time stepping simulation.
    private static double bell(double x){return Math.exp(-x*x);}
    private static double lift(int part,double x,double y,double z){
        double ax=Math.abs(x);
        if(part<=2){
            boolean front=part==2;
            double seat=front?.485:.484;
            double contact=seat-y;
            double flattened=.5*(contact+Math.sqrt(contact*contact+.000012));
            double u=(ax-.395)/.39;
            double fill=Math.max(0,1-u*u);
            double shoulder=front?-.465:-.711;
            double crest=bell((z-shoulder)/(front?.17:.135))*fill;
            double left=x<0?-1.:1.;
            double crease=bell((ax-.135+.16*(z-shoulder))/.027)
                         +.72*bell((ax-.65-.23*(z-shoulder))/.033);
            double free=Math.max(0,Math.min(1,(y-seat)/.095));
            return flattened+free*((front?.017:.009)*crest-.013*crease+.0035*Math.sin(29*x+6*z)*bell((z-shoulder)/.083)
                +.004*left*fill*Math.sin(13*z+u*1.3)
                -.006*bell((u-.24*left)/.30)*bell((z-shoulder+.037*left)/.073)
                +.0025*crease*Math.sin(42*z+11*u));
        }
        // Broad tension at the mattress corners, localized folds along the
        // overlap, and a shallow depression under the pair of loose pillows.
        double side=Math.max(0,Math.min(1,(.875-ax)/.115));
        double end=Math.max(0,Math.min(1,(1.02-z)/.1));
        double field=.007*Math.sin(x*11+z*4.4)*bell((z-.24)/.54)
             +.012*bell((x+.48+.23*z)/.065)*bell((z-.20)/.49)
             -.008*bell((x+.4+.23*z)/.05)*bell((z-.23)/.44)
             +.010*bell((x-.51+.29*z)/.055)*bell((z-.58)/.44)
             -.010*bell((ax-.396)/.28)*bell((z+.303)/.10);
        double tuck=bell((z-.14-.49*ax)/.21);
        field+=.0048*tuck*(bell((ax-.49+.34*z)/.034)-.62*bell((ax-.43+.34*z)/.026));
        field+=.004*bell((z-.83-.09*x)/.19)*Math.sin(33*x+15*z+Math.sin(13*z));
        if(part==4)field+=.008+.004*bell((ax-.65)/.14)*Math.sin(30*z+5*x+Math.sin(7*x))+.015*bell((z-.36-.052*x-.027*Math.sin(6*x))/.034)
                +.009*bell((z-.79+.06*x)/.044)+.004*Math.sin(17*x+4*z);
        return field*side*end+.007*(1.-side)*Math.sin(20*z+2*x);
    }
    private int softPart(){
        if(partName.startsWith("Sewn scatter cushion")||partName.startsWith("Knife edge"))
            return partName.endsWith(".001")||partName.endsWith(".003")?2:1;
        if(partName.startsWith("Duvet"))return 3;
        return partName.startsWith("Olive bed runner")?4:0;
    }
    private static void settle(int shape,float[] pos,float[] normal)throws IOException{
        double x=pos[0],y=pos[1],z=pos[2],d=.0004;
        double dy=lift(shape,x,y,z);
        pos[1]=(float)(y+dy);
        if(normal==null)return;
        // Inverse transpose of the local Jacobian for y'=y+lift(x,y,z).
        double dx=(lift(shape,x+d,y,z)-lift(shape,x-d,y,z))/(2*d);
        double dz=(lift(shape,x,y,z+d)-lift(shape,x,y,z-d))/(2*d);
        double sy=1+(lift(shape,x,y+d,z)-lift(shape,x,y-d,z))/(2*d);
        double ny=normal[1]/Math.max(.005,sy);
        float[] n=unit((float)(normal[0]-dx*ny),(float)ny,(float)(normal[2]-dz*ny));
        System.arraycopy(n,0,normal,0,3);
    }
    private void primitive(JSONObject p,float[] m)throws Exception{
        if(p.optInt("mode",4)!=4||p.has("extensions")||p.has("targets"))throw new IOException("Primitive");
        JSONObject a=p.getJSONObject("attributes");
        Access pos=new Access(root,bin,a.getInt("POSITION"),3);
        Access normal=a.has("NORMAL")?new Access(root,bin,a.getInt("NORMAL"),3):null;
        Access idx=p.has("indices")?new Access(root,bin,p.getInt("indices"),1):null;
        int n=idx==null?pos.count:idx.count;
        if(n%3!=0)throw new IOException("Incomplete triangle");
        float[] inv=new float[16];
        if(!Matrix.invertM(inv,0,m,0))throw new IOException("Singular transform");
        float[] color={1,1,1};
        // glTF defaults: both PBR factors are 1 when absent.
        float roughness=1,metallic=1,sheen=0,opacity=1;
        Access uv=null;int baseLayer=-1;
        JSONArray materials=root.optJSONArray("materials");
        if(materials!=null&&p.has("material")){
            JSONObject mat=materials.getJSONObject(p.getInt("material"));
            // Tag thin surfaces for a separate, depth-tested pass.
            JSONObject ext=mat.optJSONObject("extensions");
            JSONObject cloth=ext==null?null:ext.optJSONObject("KHR_materials_sheen");
            if(cloth!=null){
                JSONArray tint=cloth.optJSONArray("sheenColorFactor");
                sheen=Math.max(0,Math.min(1,(part(tint,0,0)+part(tint,1,0)+part(tint,2,0))/3f));
            }
            if(assetPath.contains("/zm_lt")){
                JSONArray emission=mat.optJSONArray("emissiveFactor");
                String name=mat.optString("name","").toLowerCase(java.util.Locale.ROOT);
                if(emission!=null&&(name.contains("diffuser")||name.contains("led lens")))
                    sheen=-Math.min(1f,part(emission,0,0));
            }
            String alpha=mat.optString("alphaMode","OPAQUE");
            if(!"OPAQUE".equals(alpha) && !"BLEND".equals(alpha))throw new IOException("Unsupported alpha");
            JSONObject pbr=mat.optJSONObject("pbrMetallicRoughness");
            if(pbr!=null){
                roughness=factor(pbr,"roughnessFactor");
                metallic=factor(pbr,"metallicFactor");
            }
            if(textures!=null&&a.has("TEXCOORD_0")){
                try{
                    uv=new Access(root,bin,a.getInt("TEXCOORD_0"),2);
                    if(uv.count==pos.count)baseLayer=textures.material(assetPath,root,bin,mat);
                }catch(Exception ignored){uv=null;baseLayer=-1;}
            }
            // Values above fabric sheen are reserved for procedural finishes.
            String label=mat.optString("name","").toLowerCase(java.util.Locale.ROOT);
            if(sheen==0&&metallic<.5f){
                if(label.contains("walnut")||label.contains("oak")||label.contains("wood")||
                   label.contains("veneer")||label.contains("ash timber")||label.contains("birch")||label.contains("beech"))
                    sheen=label.contains("horizontal")?1.26f:1.25f;
                else if(label.contains("ceramic")||label.contains("porcelain")||label.contains("glaze"))sheen=1.5f;
            }
            if(assetPath.contains("/zm_b09")&&mat.optString("name","").equals("Silver")){
                roughness=.018f;metallic=1;sheen=2;
            }
            JSONArray factor=pbr==null?null:pbr.optJSONArray("baseColorFactor");
            JSONObject tr=ext==null?null:ext.optJSONObject("KHR_materials_transmission");
            if("BLEND".equals(alpha)){
                opacity=Math.min(.92f,Math.max(0,part(factor,3,.43f)));
                if(opacity==0)return;
            }
            if(tr!=null&&tr.has("transmissionFactor"))
                opacity=Math.min(opacity,Math.max(.055f,1f-(float)factor(tr,"transmissionFactor")));
            if(opacity<1 && mat.optString("name","").contains("voile"))roughness=.99f;
            for(int i=0;i<3;i++)color[i]=Math.max(0,Math.min(1,part(factor,i,1)));
        }
        int shape=softPart();
        float[][] settled=shape==0?null:new float[pos.count][];
        float[][] v=new float[3][3],ns=new float[3][];
        for(int i=0;i<n;i+=3){
            for(int j=0;j<3;j++){
                int k=idx==null?i+j:idx.index(i+j);
                float x=pos.f(k,0),y=pos.f(k,1),z=pos.f(k,2);
                for(int r=0;r<3;r++)v[j][r]=m[r]*x+m[4+r]*y+m[8+r]*z+m[12+r];
                if(normal!=null){
                    x=normal.f(k,0);y=normal.f(k,1);z=normal.f(k,2);
                    ns[j]=unit(inv[0]*x+inv[1]*y+inv[2]*z,inv[4]*x+inv[5]*y+inv[6]*z,inv[8]*x+inv[9]*y+inv[10]*z);
                }
                if(shape!=0){
                    if(settled[k]==null){
                        settle(shape,v[j],ns[j]);
                        settled[k]=new float[]{v[j][1],ns[j]==null?0:ns[j][0],ns[j]==null?0:ns[j][1],ns[j]==null?0:ns[j][2]};
                    }else{
                        v[j][1]=settled[k][0];
                        if(normal!=null)System.arraycopy(settled[k],1,ns[j],0,3);
                    }
                }
            }
            if(normal==null){
                float ax=v[1][0]-v[0][0],ay=v[1][1]-v[0][1],az=v[1][2]-v[0][2];
                float bx=v[2][0]-v[0][0],by=v[2][1]-v[0][1],bz=v[2][2]-v[0][2];
                float nx=ay*bz-az*by,ny=az*bx-ax*bz,nz=ax*by-ay*bx;
                if(nx*nx+ny*ny+nz*nz<1e-18f)continue;
                ns[0]=ns[1]=ns[2]=unit(nx,ny,nz);
            }
            for(int j=0;j<3;j++){
                float[] data=pages.writable(used);int at=used%pages.size;used+=STRIDE;
                for(int r=0;r<3;r++){
                    float f=v[j][r];if(!Float.isFinite(f))throw new IOException("Vertex");
                    min[r]=Math.min(min[r],f);max[r]=Math.max(max[r],f);data[at++]=f;
                }
                for(float f:ns[j])data[at++]=f;
                for(float f:color)data[at++]=f;
                data[at++]=roughness;data[at++]=metallic;
                int k=idx==null?i+j:idx.index(i+j);
                data[at++]=baseLayer>=0?uv.f(k,0):0;
                data[at++]=baseLayer>=0?uv.f(k,1):0;
                data[at++]=baseLayer;data[at++]=sheen;data[at++]=opacity;
            }
        }
    }
}
