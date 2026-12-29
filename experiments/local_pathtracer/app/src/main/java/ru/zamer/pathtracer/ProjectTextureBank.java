package ru.zamer.pathtracer;

import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.opengl.GLES30;
import java.io.IOException;
import java.nio.*;
import java.util.*;
import org.json.*;

/** Bounded sRGB texture array for the project renderer. Missing/unsupported
 * images keep the GLB scalar base color rather than breaking geometry. */
final class ProjectTextureBank {
    // 20 full 512px triplets or up to 48 compact triplets. At most
    // 80 MiB of GPU arrays including mip levels, independent of object count.
    private static final int MAX_LAYERS=48;
    private final int fullLayers=Runtime.getRuntime().maxMemory()>=240L*1024*1024?20:16;
    private int sizePx=512;
    boolean closeUp;
    // The highest useful native map sets the ceiling. Small, isolated
    // projects may use one 2K or four 1K triplets in the same GPU budget.
    void inspectSource(JSONObject root,ByteBuffer bin){
        if(!closeUp||!layers.isEmpty()||Runtime.getRuntime().maxMemory()<256L*1024*1024)return;
        try{
            JSONArray images=root.optJSONArray("images");
            if(images==null)return;
            int edge=0;
            for(int i=0;i<images.length();i++){
                JSONObject image=images.getJSONObject(i);
                JSONObject v=root.getJSONArray("bufferViews").getJSONObject(image.getInt("bufferView"));
                int start=v.optInt("byteOffset",0),len=v.getInt("byteLength");
                if(start<0||len<=0||(long)start+len>bin.limit())continue;
                BitmapFactory.Options options=new BitmapFactory.Options();options.inJustDecodeBounds=true;
                if(bin.hasArray())BitmapFactory.decodeByteArray(bin.array(),bin.arrayOffset()+start,len,options);
                edge=Math.max(edge,Math.max(options.outWidth,options.outHeight));
            }
            if(edge>=2048&&images.length()<=3&&Runtime.getRuntime().maxMemory()>=512L*1024*1024)sizePx=2048;
            else if(edge>512)sizePx=1024;
        }catch(Exception ignored){sizePx=512;}
    }
    private final Map<String,Integer> ids=new HashMap<>();
    private final ArrayList<byte[]> layers=new ArrayList<>(),normals=new ArrayList<>(),orms=new ArrayList<>();
    private final Map<String,byte[]> decoded=new HashMap<>();
    private boolean hasNormals,hasOrm;
    private byte[] decode(String model,JSONObject root,ByteBuffer bin,JSONObject info){
        if(info==null||info.optInt("texCoord",0)!=0||info.has("extensions"))return null;
        try{
            int id=info.getInt("index");
            JSONObject texture=root.getJSONArray("textures").getJSONObject(id);
            if(texture.has("extensions"))return null;
            if(texture.has("sampler")){
                JSONObject sampler=root.getJSONArray("samplers").getJSONObject(texture.getInt("sampler"));
                if(sampler.optInt("wrapS",10497)!=10497||sampler.optInt("wrapT",10497)!=10497)return null;
            }
            int source=texture.getInt("source");
            String key=model+"#"+source;
            byte[] existing=decoded.get(key);if(existing!=null)return existing;
            JSONObject image=root.getJSONArray("images").getJSONObject(source);
            String mime=image.optString("mimeType","");
            if(!"image/png".equals(mime)&&!"image/jpeg".equals(mime))return null;
            JSONObject view=root.getJSONArray("bufferViews").getJSONObject(image.getInt("bufferView"));
            if(view.getInt("buffer")!=0||view.has("extensions"))return null;
            int start=view.optInt("byteOffset",0),length=view.getInt("byteLength");
            if(start<0||length<=0||(long)start+length>bin.limit())return null;
            byte[] encoded=new byte[length];ByteBuffer copy=bin.duplicate();copy.position(start);copy.get(encoded);
            BitmapFactory.Options options=new BitmapFactory.Options();options.inJustDecodeBounds=true;
            BitmapFactory.decodeByteArray(encoded,0,length,options);
            if(options.outWidth<=0||options.outHeight<=0||options.outWidth>8192||options.outHeight>8192)return null;
            options.inJustDecodeBounds=false;options.inPreferredConfig=Bitmap.Config.ARGB_8888;
            options.inSampleSize=1;
            while(Math.max(options.outWidth,options.outHeight)/options.inSampleSize>sizePx*2)options.inSampleSize*=2;
            Bitmap bitmap=BitmapFactory.decodeByteArray(encoded,0,length,options);
            if(bitmap==null)return null;
            Bitmap scaled=null;
            try{
                scaled=Bitmap.createScaledBitmap(bitmap,sizePx,sizePx,true);
                int[] pixels=new int[sizePx*sizePx];scaled.getPixels(pixels,0,sizePx,0,0,sizePx,sizePx);
                byte[] rgba=new byte[sizePx*sizePx*4];
                for(int i=0;i<pixels.length;i++){
                    int p=pixels[i],k=i*4;
                    rgba[k]=(byte)(p>>16);rgba[k+1]=(byte)(p>>8);rgba[k+2]=(byte)p;rgba[k+3]=(byte)255;
                }
                if(decoded.size()<(sizePx>1024?2:sizePx>512?4:10))decoded.put(key,rgba);return rgba;
            }finally{if(scaled!=null&&scaled!=bitmap)scaled.recycle();bitmap.recycle();}
        }catch(Exception e){android.util.Log.w("ZAMER_PROJECT","Texture fallback",e);return null;}
    }
    // A material layer is shared across all three arrays. White and neutral
    // texels preserve scalar GLB factors when individual maps are absent.
    private byte[] solid(int r,int g,int b){
        byte[] out=new byte[sizePx*sizePx*4];
        for(int i=0;i<out.length;i+=4){out[i]=(byte)r;out[i+1]=(byte)g;out[i+2]=(byte)b;out[i+3]=(byte)255;}
        return out;
    }
    int material(String model,JSONObject root,ByteBuffer bin,JSONObject mat){
        String key=model+"#material:"+mat.toString();
        Integer existing=ids.get(key);if(existing!=null)return existing;

        JSONObject pbr=mat.optJSONObject("pbrMetallicRoughness");
        JSONObject normalInfo=mat.optJSONObject("normalTexture"),aoInfo=mat.optJSONObject("occlusionTexture");
        byte[] base=decode(model,root,bin,pbr==null?null:pbr.optJSONObject("baseColorTexture"));
        byte[] normal=decode(model,root,bin,normalInfo);
        byte[] mr=decode(model,root,bin,pbr==null?null:pbr.optJSONObject("metallicRoughnessTexture"));
        byte[] ao=decode(model,root,bin,aoInfo);
        if(base==null&&normal==null&&mr==null&&ao==null)return -1;
        if(normal!=null){
            normal=normal.clone();
            float scale=(float)normalInfo.optDouble("scale",1.);
            if(!Float.isFinite(scale))scale=1;scale=Math.max(-4,Math.min(4,scale));
            for(int i=0;i<normal.length;i+=4){
                float x=((normal[i]&255)/127.5f-1)*scale,y=((normal[i+1]&255)/127.5f-1)*scale,z=Math.max(.001f,(normal[i+2]&255)/127.5f-1);
                float inv=1f/(float)Math.sqrt(x*x+y*y+z*z);
                normal[i]=(byte)Math.round((x*inv*.5f+.5f)*255);
                normal[i+1]=(byte)Math.round((y*inv*.5f+.5f)*255);
                normal[i+2]=(byte)Math.round((z*inv*.5f+.5f)*255);
            }
            hasNormals=true;
        }
        byte[] orm=solid(255,255,255);
        float strength=aoInfo==null?1:(float)aoInfo.optDouble("strength",1.);
        if(!Float.isFinite(strength))strength=1;strength=Math.max(0,Math.min(1,strength));
        if(mr!=null||ao!=null){
            hasOrm=true;
            for(int i=0;i<orm.length;i+=4){
                if(ao!=null)orm[i]=(byte)Math.round(255+( (ao[i]&255)-255)*strength);
                if(mr!=null){orm[i+1]=mr[i+1];orm[i+2]=mr[i+2];}
            }
        }
        // Tints, metal and roughness factors live on the vertices. Reuse
        // identical triplets across independently exported GLBs and tints.
        if(base==null)base=solid(255,255,255);
        if(normal==null)normal=solid(128,128,255);
        for(int i=0;i<layers.size();i++){
            if(Arrays.equals(base,layers.get(i))&&Arrays.equals(normal,normals.get(i))
                    &&Arrays.equals(orm,orms.get(i))){ids.put(key,i);return i;}
        }
        if(layers.size()>=MAX_LAYERS){ids.put(key,-1);return -1;}
        if(sizePx>256&&(layers.size()+1L)*sizePx*sizePx>fullLayers*512L*512L){
            decoded.clear();
            for(int i=0;i<layers.size();i++){
                layers.set(i,half(layers.get(i)));
                normals.set(i,half(normals.get(i)));
                orms.set(i,half(orms.get(i)));
            }
            base=half(base);normal=half(normal);orm=half(orm);
            sizePx/=2;
        }
        int id=layers.size();layers.add(base);
        normals.add(normal);orms.add(orm);ids.put(key,id);
        return id;
    }
    private byte[] half(byte[] src){
        byte[] dst=new byte[src.length/4];
        int k=0,row=sizePx*4;
        for(int y=0;y<sizePx;y+=2)for(int x=0;x<sizePx;x+=2){
            int i=(y*sizePx+x)*4;
            for(int c=0;c<3;c++,i++)dst[k++]=(byte)(((src[i]&255)+(src[i+4]&255)
                +(src[i+row]&255)+(src[i+row+4]&255)+2)/4);
            dst[k++]=(byte)255;
        }
        return dst;
    }
    void releaseDecoded(){decoded.clear();}
    int size(){return layers.size();}
    /** Must be called on the active GL thread; returns zero on GPU failure. */
    int upload(){return uploadArray(layers,GLES30.GL_SRGB8_ALPHA8);}
    int uploadNormals(){return hasNormals?uploadArray(normals,GLES30.GL_RGBA8):0;}
    int uploadOrm(){return hasOrm?uploadArray(orms,GLES30.GL_RGBA8):0;}
    void releasePixels(){decoded.clear();layers.clear();normals.clear();orms.clear();}
    private int uploadArray(ArrayList<byte[]> layers,int format){
        if(layers.isEmpty())return 0;
        int[] id=new int[1];
        try{
            GLES30.glGetIntegerv(GLES30.GL_MAX_ARRAY_TEXTURE_LAYERS,id,0);
            if(id[0]<layers.size())return 0;
            GLES30.glGenTextures(1,id,0);
            if(id[0]==0)return 0;
            GLES30.glActiveTexture(GLES30.GL_TEXTURE3);
            GLES30.glBindTexture(GLES30.GL_TEXTURE_2D_ARRAY,id[0]);
            GLES30.glTexStorage3D(GLES30.GL_TEXTURE_2D_ARRAY,(32-Integer.numberOfLeadingZeros(sizePx)),format,sizePx,sizePx,layers.size());
            ByteBuffer buffer=ByteBuffer.allocateDirect(sizePx*sizePx*4);
            for(int i=0;i<layers.size();i++){
                buffer.clear();buffer.put(layers.get(i));buffer.flip();
                GLES30.glTexSubImage3D(GLES30.GL_TEXTURE_2D_ARRAY,0,0,0,i,sizePx,sizePx,1,GLES30.GL_RGBA,GLES30.GL_UNSIGNED_BYTE,buffer);
            }
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D_ARRAY,GLES30.GL_TEXTURE_MIN_FILTER,GLES30.GL_LINEAR_MIPMAP_LINEAR);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D_ARRAY,GLES30.GL_TEXTURE_MAG_FILTER,GLES30.GL_LINEAR);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D_ARRAY,GLES30.GL_TEXTURE_WRAP_S,GLES30.GL_REPEAT);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D_ARRAY,GLES30.GL_TEXTURE_WRAP_T,GLES30.GL_REPEAT);
            GLES30.glGenerateMipmap(GLES30.GL_TEXTURE_2D_ARRAY);
            if(GLES30.glGetError()!=GLES30.GL_NO_ERROR)throw new IOException("Texture array");
            return id[0];
        }catch(Exception e){
            if(id[0]!=0)GLES30.glDeleteTextures(1,id,0);
            android.util.Log.w("ZAMER_PROJECT","GPU texture fallback",e);return 0;
        }finally{GLES30.glActiveTexture(GLES30.GL_TEXTURE0);}
    }
}
