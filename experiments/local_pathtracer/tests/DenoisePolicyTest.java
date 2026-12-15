package ru.zamer.pathtracer;

public final class DenoisePolicyTest {
    private static void eq(int expected,int actual){
        if(expected!=actual)throw new AssertionError(expected+" != "+actual);
    }
    public static void main(String[] args){
        for(int mode=0;mode<4;mode++){
            for(int spp:new int[]{0,2,3}) {
                eq(0,DenoisePolicy.filter(mode,spp,false));
                eq(0,DenoisePolicy.filter(mode,spp,true));
            }
            for(int spp:new int[]{4,8,16,32,128,4096}){
                eq(mode==3?1:0,DenoisePolicy.filter(mode,spp,false));
                eq(Math.min(mode,2),DenoisePolicy.filter(mode,spp,true));
            }
        }
        System.out.println("DENOISE_POLICY_OK");
    }
}
