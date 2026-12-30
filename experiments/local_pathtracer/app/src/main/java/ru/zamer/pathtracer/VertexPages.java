package ru.zamer.pathtracer;

import java.nio.*;
import java.util.ArrayList;

/** Append vertices without reallocating and copying the entire mesh on growth. */
final class VertexPages {
    private final ArrayList<float[]> pages=new ArrayList<>();
    final int size;
    // Only the current model needs random access (materials and hinge details).
    // Finished blocks are transferred once and can be reclaimed immediately.
    private int firstPage;
    private FloatBuffer mapped;
    static final class Staging implements AutoCloseable {
        private java.io.RandomAccessFile file;
        private final java.io.File dir;
        private ByteBuffer block;
        Staging(java.io.File dir){this.dir=dir;}
        void commit(VertexPages source,int used)throws java.io.IOException{
            int count=used/source.size-source.firstPage;
            if(dir==null||count<16)return;
            if(file==null){
                java.io.File temp=java.io.File.createTempFile("zamer-vbo-", ".tmp",dir);
                try{file=new java.io.RandomAccessFile(temp,"rw");}
                finally{
                    // Android keeps the open descriptor alive until the last
                    // mapping is released, even if a load is interrupted.
                    if(!temp.delete())throw new java.io.IOException("Не удалось очистить временный буфер");
                }
                block=ByteBuffer.allocateDirect(source.size*4).order(ByteOrder.nativeOrder());
            }
            for(int i=0;i<count;i++)append(source.pages.get(i),source.size);
            source.pages.subList(0,count).clear();
            source.firstPage+=count;
        }
        private void append(float[] src,int n)throws java.io.IOException{
            block.clear();block.asFloatBuffer().put(src,0,n);block.limit(n*4);
            while(block.hasRemaining())file.getChannel().write(block);
        }
        void finish(VertexPages source,int used)throws java.io.IOException{
            if(file==null)return;
            int left=used-source.firstPage*source.size;
            for(int i=0;left>0;i++){
                int n=Math.min(left,source.size);
                append(source.pages.get(i),n);left-=n;
            }
            source.pages.clear();
            if(file.length()!=4L*used)throw new java.io.IOException("Неполная геометрия сцены");
            source.mapped=file.getChannel().map(java.nio.channels.FileChannel.MapMode.READ_ONLY,0,file.length())
                .order(ByteOrder.nativeOrder()).asFloatBuffer();
        }
        public void close()throws java.io.IOException{
            if(file!=null)file.close();
        }
    }
    VertexPages(int stride){size=stride*4096;}

    float[] writable(int used){
        if(used>Integer.MAX_VALUE/Float.BYTES-size/4096)
            throw new OutOfMemoryError("Vertex buffer exceeds Java buffer capacity");
        int page=used/size-firstPage;
        if(page==pages.size())pages.add(new float[size]);
        return pages.get(page);
    }
    float get(int index){return pages.get(index/size-firstPage)[index%size];}

    // One-shot transfer. A rejected primitive may have left unused pages at the end.
    FloatBuffer drain(int used){
        if(mapped!=null){
            FloatBuffer out=mapped;mapped=null;
            return out;
        }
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
