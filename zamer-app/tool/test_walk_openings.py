"""Exercise the native aperture and swept-clearance kernels with a mock GL buffer."""
from pathlib import Path
import tempfile
import subprocess

java = Path(__file__).resolve().parents[2] / 'experiments/local_pathtracer/app/src/main/java/ru/zamer/pathtracer'
src=(java/'ProjectPreviewMesh.java').read_text()
def seg(a,b):return src[src.index(a):src.index(b,src.index(a))]
s='''import java.nio.*;
import java.util.*;
import java.io.*;
class Doors{
 public static void main(String[] args)throws Exception{
  int checks=0;
  for(boolean reverse:new boolean[]{false,true}){
    WalkActions inside=new WalkActions(null);
    float side=reverse?-1:1;
    inside.rooms.add(new float[]{-3,0,3,0,3,3*side,-3,3*side});
    JSONObject o=new JSONObject("");o.kind="window";o.sill=900;
    o.link=new JSONArray();o.link.add(0.0);o.link.add(0.0);
    ProjectPreviewMesh sill=new ProjectPreviewMesh();
    sill.reveal(o,0,0,inside);
    if(sill.count()!=108||inside.solids.size()!=1)throw new Error("fixed sill");
    FloatBuffer vertices=sill.buffer();
    float reach=0;
    for(int k=2;k<vertices.limit();k+=16)reach=Math.max(reach,vertices.get(k)*side);
    if(Math.abs(reach-.125f)>.0001f)throw new Error("sill projection");
    ProjectPreviewMesh roof=new ProjectPreviewMesh();
    o.sill=0;roof.reveal(o,0,0,inside);
    o.kind="single";roof.landing(o,0,0,inside);
    if(roof.count()!=0)throw new Error("interior door or floor glazing");
    o.outside=true;roof.landing(o,0,0,inside);
    if(roof.count()==0)throw new Error("missing exterior landing");
    vertices=roof.buffer();
    for(int k=2;k<vertices.limit();k+=16)
        if(vertices.get(k)*side>=0)throw new Error("landing inside measured room");
    inside.rooms.add(new float[]{-3,0,3,0,3,-3*side,-3,-3*side});
    ProjectPreviewMesh internal=new ProjectPreviewMesh();
    internal.landing(o,0,0,inside);
    if(internal.count()!=0)throw new Error("two-sided partition");
  }
  for(String kind:new String[]{"single","pair","sliding","pocket","concealed","window","passage","arch"})
   for(String swing:new String[]{"rightIn","leftIn","rightOut","leftOut"})
    for(double angle:new double[]{0,.73,1.5708,3.1416}){
     ProjectPreviewMesh m=new ProjectPreviewMesh();
     WalkActions a=new WalkActions(null);
     JSONObject o=new JSONObject("");o.kind=kind;o.swing=swing;o.angle=angle;
     o.link=new JSONArray();o.link.add(0.0);o.link.add(0.0);
     a.rooms.add(new float[]{-3,-3,3,-3,3,3,-3,3});
     m.opening(o,0,0,a,0);
     int expected=kind.equals("window")||kind.equals("pair")?2:kind.equals("arch")||kind.equals("passage")?0:1;
     if(a.actions.size()!=expected)throw new Error(kind);
     if(expected==0){checks++;continue;}
     FloatBuffer vertices=m.buffer();a.capture(vertices);
     float[] rest=new float[vertices.remaining()];vertices.get(rest);GLES30.data=rest.clone();
     for(WalkActions.Action leaf:a.actions){
      a.clearance(leaf);
      if(leaf.cap<1)throw new Error("blocked "+kind+" "+swing+" "+angle+" "+leaf.cap);
      leaf.target=true;a.tick(1,1,false);
      if(Arrays.equals(rest,GLES30.data))throw new Error(kind+" static");
      if(kind.equals("single")&&angle==0){
       float[] q=leaf.parts.get(0).bounds;
       if((swing.endsWith("Out")?-q[2]:q[5])<.77)throw new Error("wrong swing");
      }
      leaf.target=false;a.tick(1,2,false);
      if(!Arrays.equals(rest,GLES30.data))throw new Error(kind+" drift");
     }
     checks++;
    }
  WalkActions controls=new WalkActions(null);
  ProjectPreviewMesh m=new ProjectPreviewMesh();
  JSONObject o=new JSONObject("");o.kind="single";o.swing="leftIn";
  o.link=new JSONArray();o.link.add(0.0);o.link.add(0.0);
  m.opening(o,0,0,controls,0);
  controls.capture(m.buffer());
  controls.solids.add(new WalkActions.Solid(42,0,.68f,.2f,1,.48f,0,.92f));
  WalkActions.Action door=controls.actions.get(0);
  controls.clearance(door);
  if(door.cap>=1||door.cap==0||door.blocked==0)throw new Error("missed obstruction");
  controls.solids.clear();
  controls.rugs.add(77);
  controls.solids.add(new WalkActions.Solid(77,0,.68f,0,1.4f,1.2f,0,.011f));
  controls.clearance(door);
  if(door.blocked!=0||door.cap!=1)throw new Error("low rug");
  controls.solids.add(new WalkActions.Solid(78,0,.68f,0,1.4f,1.2f,2.2f,2.4f));
  controls.clearance(door);
  if(door.blocked!=0||door.cap!=1)throw new Error("ceiling unit");
  controls.solids.add(new WalkActions.Solid(79,0,.68f,0,1.4f,.48f,0,.035f));
  controls.clearance(door);
  if(door.blocked<=0||door.cap>=1)throw new Error("raised threshold");
  controls.solids.clear();
  controls.clearance(door);
  if(door.cap!=1||door.blocked!=0)throw new Error("stale obstruction");
  System.out.println("doors and windows "+checks+" checks passed");
 }
}
class JSONObject{
 String kind,swing;double angle,sill;boolean outside;
 String getString(String k){return kind.equals("window")?"window":"door";}
 String optString(String k,String d){return k.equals("construction")?kind:k.equals("doorSwing")?swing:d;}
 boolean optBoolean(String k,boolean b){return k.equals("exterior")?outside:b;}
 int optInt(String k,int d){return d;}
 long optLong(String k,long d){return d;}
 double getDouble(String k){return k.equals("angleRad")?angle:k.equals("width")?(kind.equals("window")?1200.:900.):k.equals("height")?2100.:900.;}
 double optDouble(String k,double d){return k.equals("sillHeight")?sill:d;}

 JSONArray link;
 JSONObject(String raw){}
 String optString(String k){return k.equals("type")?getString(k):"";}
 int optInt(String k){return 0;}
 JSONArray optJSONArray(String k){return link;}
 JSONArray getJSONArray(String k){return link;}
}
class JSONArray extends ArrayList<Object>{
 double optDouble(int i,double d){return d;}JSONObject optJSONObject(int x){return null;}int length(){return size();}JSONObject getJSONObject(int i){return (JSONObject)get(i);}
 JSONArray getJSONArray(int i){return (JSONArray)get(i);}
 double getDouble(int i){return (Double)get(i);}int getInt(int i){return (int)getDouble(i);}
 int optInt(int i){return getInt(i);}String getString(int i){return (String)get(i);}
}
class AssetManager{}
class WalkCatalog{static String DATA="";}
class android{static class util{static class Log{static void w(String a,String b,Exception e){throw new Error(e);}}}}
class ProjectSceneAdapter{float[] lampPosition=new float[64],lampDirection=new float[64];}
class ProjectGlb{
 int count;int count(){return count;}float[] min={100,100,100},max={-100,-100,-100};
}
class GLES30{
 static float[] data;
 static int GL_ARRAY_BUFFER=1;
 static void glBindBuffer(int a,int b){}
 static void glBufferSubData(int z,int start,int length,FloatBuffer b){b.get(data,start/4,length/4);}
}


'''
controls=(java/'WalkActions.java').read_text()
s+=controls[controls.index('/** All state is GL-thread'):].replace('private void clearance','void clearance')
s+='\n'+'final class VertexPages'+(java/'VertexPages.java').read_text().split('final class VertexPages')[1]
s+=seg('final class ProjectPreviewMesh','    private static void walls(')+seg('    int count()', '    private static boolean inside(')+seg('    private static float clamp','    private boolean addModel').replace('private void opening','void opening')+seg('    private void reveal(', '    private boolean mount(').replace('private void','void')+'}'
with tempfile.TemporaryDirectory() as folder:
    file = Path(folder) / "Doors.java"
    file.write_text(s)
    subprocess.run(["java", str(file)], check=True)
