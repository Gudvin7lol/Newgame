package ru.zamer.pathtracer;

import java.nio.*;
import java.util.ArrayList;

/** Append vertices without reallocating and copying the entire mesh on growth. */
final class VertexPages {
    private final ArrayList<float[]> pages=new ArrayList<>();
    final int size;
    VertexPages(int stride){size=stride*4096;}

    float[] writable(int used){
        if(used>Integer.MAX_VALUE/Float.BYTES-size/4096)
            throw new OutOfMemoryError("Vertex buffer exceeds Java buffer capacity");
        int page=used/size;
        if(page==pages.size())pages.add(new float[size]);
        return pages.get(page);
    }
    float get(int index){return pages.get(index/size)[index%size];}

    // One-shot transfer. A rejected primitive may have left unused pages at the end.
    FloatBuffer drain(int used){
        FloatBuffer out=ByteBuffer.allocateDirect(Math.multiplyExact(used,Float.BYTES))
            .order(ByteOrder.nativeOrder()).asFloatBuffer();
        for(int i=0;used>0;i++){
            int n=Math.min(used,size);
            out.put(pages.set(i,null),0,n);
            used-=n;
        }
        pages.clear();
        out.flip();
        return out;
    }
}
