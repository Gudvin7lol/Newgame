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
    private static final int SIZE=256, MAX_LAYERS=32, LEVELS=9;
    private final Map<String,Integer> ids=new HashMap<>();
    private final ArrayList<byte[]> layers=new ArrayList<>();
    int layer(String model,JSONObject root,ByteBuffer bin,JSONObject info){
        if(info==null||info.optInt("texCoord",0)!=0||info.has("extensions"))return -1;
        try{
            int id=info.getInt("index");
            JSONObject texture=root.getJSONArray("textures").getJSONObject(id);
            if(texture.has("extensions"))return -1;
            if(texture.has("sampler")){
                JSONObject sampler=root.getJSONArray("samplers").getJSONObject(texture.getInt("sampler"));
                if(sampler.optInt("wrapS",10497)!=10497||sampler.optInt("wrapT",10497)!=10497)return -1;
            }
            int source=texture.getInt("source");
            String key=model+"#"+source;
            Integer existing=ids.get(key);if(existing!=null)return existing;
            if(layers.size()>=MAX_LAYERS)return -1;
            JSONObject image=root.getJSONArray("images").getJSONObject(source);
            String mime=image.optString("mimeType","");
            if(!"image/png".equals(mime)&&!"image/jpeg".equals(mime))return -1;
            JSONObject view=root.getJSONArray("bufferViews").getJSONObject(image.getInt("bufferView"));
            if(view.getInt("buffer")!=0||view.has("extensions"))return -1;
            int start=view.optInt("byteOffset",0),length=view.getInt("byteLength");
            if(start<0||length<=0||(long)start+length>bin.limit())return -1;
            byte[] encoded=new byte[length];ByteBuffer copy=bin.duplicate();copy.position(start);copy.get(encoded);
            BitmapFactory.Options options=new BitmapFactory.Options();options.inJustDecodeBounds=true;
            BitmapFactory.decodeByteArray(encoded,0,length,options);
            if(options.outWidth<=0||options.outHeight<=0||options.outWidth>8192||options.outHeight>8192)return -1;
            options.inJustDecodeBounds=false;options.inPreferredConfig=Bitmap.Config.ARGB_8888;
            options.inSampleSize=1;
            while(Math.max(options.outWidth,options.outHeight)/options.inSampleSize>SIZE*2)options.inSampleSize*=2;
            Bitmap bitmap=BitmapFactory.decodeByteArray(encoded,0,length,options);
            if(bitmap==null)return -1;
            Bitmap scaled=null;
            try{
                scaled=Bitmap.createScaledBitmap(bitmap,SIZE,SIZE,true);
                int[] pixels=new int[SIZE*SIZE];scaled.getPixels(pixels,0,SIZE,0,0,SIZE,SIZE);
                byte[] rgba=new byte[SIZE*SIZE*4];
                for(int i=0;i<pixels.length;i++){
                    int p=pixels[i],k=i*4;
                    rgba[k]=(byte)(p>>16);rgba[k+1]=(byte)(p>>8);rgba[k+2]=(byte)p;rgba[k+3]=(byte)255;
                }
                int layer=layers.size();layers.add(rgba);ids.put(key,layer);return layer;
            }finally{if(scaled!=null&&scaled!=bitmap)scaled.recycle();bitmap.recycle();}
        }catch(Exception e){android.util.Log.w("ZAMER_PROJECT","Texture fallback",e);return -1;}
    }
    int size(){return layers.size();}
    /** Must be called on the active GL thread; returns zero on GPU failure. */
    int upload(){
        if(layers.isEmpty())return 0;
        int[] id=new int[1];
        try{
            GLES30.glGetIntegerv(GLES30.GL_MAX_ARRAY_TEXTURE_LAYERS,id,0);
            if(id[0]<layers.size())return 0;
            GLES30.glGenTextures(1,id,0);
            if(id[0]==0)return 0;
            GLES30.glActiveTexture(GLES30.GL_TEXTURE3);
            GLES30.glBindTexture(GLES30.GL_TEXTURE_2D_ARRAY,id[0]);
            GLES30.glTexStorage3D(GLES30.GL_TEXTURE_2D_ARRAY,LEVELS,GLES30.GL_SRGB8_ALPHA8,SIZE,SIZE,layers.size());
            ByteBuffer buffer=ByteBuffer.allocateDirect(SIZE*SIZE*4);
            for(int i=0;i<layers.size();i++){
                buffer.clear();buffer.put(layers.get(i));buffer.flip();
                GLES30.glTexSubImage3D(GLES30.GL_TEXTURE_2D_ARRAY,0,0,0,i,SIZE,SIZE,1,GLES30.GL_RGBA,GLES30.GL_UNSIGNED_BYTE,buffer);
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
