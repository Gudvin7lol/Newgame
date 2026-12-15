package ru.zamer.pathtracer;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
public final class AstcPayloadTest {
    private static void check(boolean v){if(!v)throw new AssertionError();}
    private static void reject(byte[] data){
        try{AstcPayload.parse(data,4,3);throw new AssertionError("accepted invalid ASTC");}
        catch(IllegalArgumentException expected){}
    }
    public static void main(String[] args){
        check(AstcPayload.levelBytes(1024,1)==1048576);
        check(AstcPayload.levelBytes(1,3)==48);
        check(AstcPayload.levels(1024)==11);
        byte[] raw=new byte[24+3*48];
        ByteBuffer.wrap(raw).order(ByteOrder.LITTLE_ENDIAN).putInt(0x3143415a).putInt(4).putInt(4).putInt(3).putInt(3).putInt(4);
        check(AstcPayload.parse(raw,4,3).payloadBytes==144);
        reject(java.util.Arrays.copyOf(raw,raw.length-1));
        raw[0]=0;reject(raw);
        check(AstcPayload.rawBytes(4,3)==252);
        System.out.println("ASTC_CONTAINER_OK");
    }
}
