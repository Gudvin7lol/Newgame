package ru.zamer.pathtracer;

import java.nio.ByteBuffer;
import java.nio.ByteOrder;

/** Validates the ZAC1 container before any compressed GPU upload.
 * Level-major, then array layer, with all ASTC blocks tightly packed. */
final class AstcPayload {
    static final int HEADER=24;
    final int levels,payloadBytes;
    private AstcPayload(int levels,int bytes){this.levels=levels;this.payloadBytes=bytes;}
    static int levels(int n){return 32-Integer.numberOfLeadingZeros(n);}
    static int levelBytes(int n,int layers){int blocks=(n+3)/4;return Math.multiplyExact(Math.multiplyExact(blocks,blocks),16*layers);}
    static long rawBytes(int n,int layers){
        long sum=0;for(int level=0;level<levels(n);level++){
            int d=Math.max(1,n>>level);sum+=(long)d*d*4*layers;
        }return sum;
    }
    static AstcPayload parse(byte[] raw,int n,int layers){
        if(raw.length<HEADER||n<1||n>4096||layers<1||layers>8||(n&(n-1))!=0)throw new IllegalArgumentException("ASTC dimensions");
        ByteBuffer b=ByteBuffer.wrap(raw).order(ByteOrder.LITTLE_ENDIAN);
        int magic=b.getInt(),w=b.getInt(),h=b.getInt(),count=b.getInt(),mips=b.getInt(),block=b.getInt();
        if(magic!=0x3143415a||w!=n||h!=n||count!=layers||mips!=levels(n)||block!=4)throw new IllegalArgumentException("ASTC header");
        int bytes=0;
        for(int level=0;level<mips;level++)bytes=Math.addExact(bytes,levelBytes(Math.max(1,n>>level),layers));
        if(raw.length!=HEADER+bytes)throw new IllegalArgumentException("ASTC length");
        return new AstcPayload(mips,bytes);
    }
}
