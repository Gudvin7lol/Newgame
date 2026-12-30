"""Run production GLB, preview and BVH kernels on a JVM without an Android device."""
from pathlib import Path
import tempfile
import subprocess

base = Path(__file__).resolve().parents[2] / 'experiments/local_pathtracer/app/src/main/java/ru/zamer/pathtracer'
glb = (base/'ProjectGlb.java').read_text()
mesh = (base/'ProjectPreviewMesh.java').read_text()
adapter = (base/'ProjectSceneAdapter.java').read_text()
pages = (base/'VertexPages.java').read_text()
def section(src, start, end):
    return src[src.index(start):src.index(end, src.index(start))]

source = '''
import java.util.*;
import java.nio.*;
import java.io.*;
class Test {
    public static void main(String[] args)throws Exception{
        // Exercise the same contact function and normals as the device.
        float[] position={.4f,.459f,-.7f}, normal={0f,1f,0f};
        ProjectGlb.settle(1,position,normal);
        if(position[1]<.483f||position[1]>.49f)throw new AssertionError("support height");
        float norm=0;for(float x:normal)norm+=x*x;
        if(!Float.isFinite(norm)||Math.abs(1-norm)>.001)throw new AssertionError("normal");
        // The large apartment exceeds the managed heap on some phones.
        // Include partial final pages and verify every checkpoint boundary.
        VertexPages pages=new VertexPages(16);
        int words=0;
        try(VertexPages.Staging staging=new VertexPages.Staging(new File(System.getProperty("java.io.tmpdir")))){
            for(int j=0;j<689;j++){
                float[] page=pages.writable(words);
                page[0]=j;
                words+=pages.size;
                staging.commit(pages,words);
            }
            pages.writable(words)[0]=689;words+=16;
            staging.finish(pages,words);
        }
        FloatBuffer mapped=pages.drain(words);
        if(!mapped.isDirect()||mapped.remaining()!=words)throw new AssertionError("mapped size");
        for(int i=0;i<690;i++)if(mapped.get(i*pages.size)!=i)throw new AssertionError("page "+i);
        int faces=168632;
        ByteBuffer bin=ByteBuffer.allocate(faces*36).order(ByteOrder.LITTLE_ENDIAN);
        for(int i=0;i<faces;i++){
            float x=i%1000;
            bin.putFloat(x).putFloat(0).putFloat(0);
            bin.putFloat(x+1).putFloat(0).putFloat(0);
            bin.putFloat(x).putFloat(1).putFloat(1);
        }
        JSONObject info=new JSONObject();
        info.vertices=3*faces;
        ProjectGlb model=new ProjectGlb(info,bin,null,"test");
        float[] identity={1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1};
        model.primitive(info,identity);
        if(model.count()!=3*faces)throw new AssertionError("GLB truncated");
        ProjectPreviewMesh mesh=new ProjectPreviewMesh();
        for(int i=0;i<2;i++)
            if(!mesh.addModel(model,i*10,0,0,2,1,1,0))throw new AssertionError("fallback");
        Adapter scene=new Adapter();
        scene.body=mesh.buffer();
        scene.bodyCount=mesh.count();
        scene.triangles=scene.bodyCount/3;
        if(scene.triangles!=faces*2||scene.body.remaining()!=6*faces*16||
           scene.body.get(3*faces*16)!=9||scene.body.get(6*faces*16-15)!=1)
            throw new AssertionError("lost vertices");
        if(scene.fitsPhoto(2048)||!scene.fitsPhoto(4096))throw new AssertionError("GPU sizing");
        Adapter.Packed packed=scene.pack();
        if(packed.triangleRows!=(2*faces+127)/128||packed.nodes.getFloat(12)!=packed.nodeCount)
            throw new AssertionError("bad BVH");
        System.out.println(scene.triangles+" triangles, "+packed.nodeCount+" BVH nodes passed");
        int[] received=new int[2];
        scene.pack((tree,total,offset,count,data)->{
            int id=tree?0:1;
            if(offset!=received[id]||count>64||data.remaining()!=count*16384)
                throw new AssertionError("invalid upload batch");
            ByteBuffer expected=(tree?packed.nodes:packed.triangles).duplicate();
            expected.position(offset*16384);expected.limit((offset+count)*16384);
            if(!expected.equals(data))throw new AssertionError("different upload payload");
            received[id]+=count;
        });
        if(received[0]!=packed.nodeRows||received[1]!=packed.triangleRows)
            throw new AssertionError("missing upload batch");
        Adapter sheet=new Adapter();
        sheet.body=FloatBuffer.allocate(16*3);
        sheet.bodyCount=3;sheet.triangles=1;
        for(int i=0;i<3;i++){
            sheet.body.put(i*16+11,-3);sheet.body.put(i*16+12,.08f);
            sheet.body.put(i*16+14,11);sheet.body.put(i*16+15,.19f);
        }
        ByteBuffer data=sheet.pack().triangles;
        if(data.getFloat(28*4)!=-3||data.getFloat(31*4)!=.19f||data.getFloat(27*4)>=1024)
            throw new AssertionError("transparent BVH tag, alpha or layer");
    }
}
// Minimal fixture for one unindexed POSITION accessor and an identity transform.
class JSONObject {
    int vertices;
    boolean has(String key){return false;}
    JSONObject getJSONObject(String k){return this;}
    JSONArray getJSONArray(String k){return new JSONArray(this);}
    JSONObject optJSONObject(String k){return null;}
    JSONArray optJSONArray(String k){return null;}
    String optString(String k,String d){return d;}
    String getString(String k){return "VEC3";}
    double getDouble(String k){throw new AssertionError();}
    int optInt(String k,int d){return d;}
    int getInt(String k){return switch(k){
        case "componentType" -> 5126;
        case "count" -> vertices;
        case "byteLength" -> vertices*12;
        case "POSITION","buffer","bufferView" -> 0;
        default -> throw new AssertionError(k);
    };}
}
record JSONArray(JSONObject obj){
    JSONObject getJSONObject(int i){return obj;}
    double getDouble(int i){throw new AssertionError();}
}
class JSONException extends Exception {JSONException(String s){super(s);}}
class ProjectTextureBank {int material(Object... args){throw new AssertionError();}}
class Matrix {
    static boolean invertM(float[] out,int a,float[] in,int b){
        System.arraycopy(in,0,out,0,16);return true;
    }
}
''' + pages[pages.index('final class VertexPages'):] + (
    section(glb,'final class ProjectGlb','    static ProjectGlb load') +
    section(glb,'    private static float part','    private void node') +
    glb[glb.index('    private static float[] unit'):]).replace('private static void settle(', 'static void settle(').replace('private ProjectGlb(', 'ProjectGlb(').replace('private void primitive(', 'void primitive(') + (
    section(mesh,'final class ProjectPreviewMesh','    private static final class End') +
    section(mesh,'    int count()', '    private void architecturalFinish') +
    section(mesh,'    private boolean addModel','    static final class Scene')).replace('private boolean addModel','boolean addModel') + '''
}
class Adapter {
    FloatBuffer body,roof;
    int bodyCount,triangles;
''' + section(adapter,'    private static final int WIDTH','    ProjectSceneAdapter(') + section(adapter,'    private float v(', '    int[] upload(') + adapter[adapter.index('    static final class Packed'):]
with tempfile.TemporaryDirectory() as folder:
    file = Path(folder)/'Test.java'
    file.write_text(source)
    subprocess.run(['java','-Xmx384m',str(file)],check=True)
