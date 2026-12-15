package ru.zamer.pathtracer;
public final class GameProfileTest {
    private static void check(boolean v){if(!v)throw new AssertionError();}
    public static void main(String[] args){
        GameProfile fast=GameProfile.of(0),balanced=GameProfile.of(1),max=GameProfile.of(2);
        check(fast.resolution==3&&fast.taa&&!fast.ssr&&fast.volume==0);
        check(balanced.resolution==4&&balanced.soft&&!balanced.ssr);
        check(max.resolution==1&&max.ssr&&max.ao==1&&max.volume==2);
        check(GameProfile.colorTargets(false)==1&&GameProfile.colorTargets(true)==3);
        long old=GameProfile.previewBytes(2345,774,true,3,true,false,false,0,0,0,0,false);
        long now=GameProfile.previewBytes(2345,774,true,1,true,false,false,0,0,0,0,false);
        check(old-now==2345L*774*16);
        check(GameProfile.previewBytes(1,1,true,3,true,true,true,1,1,1,1,true)==96);
        System.out.println("PROFILE_MEMORY_REFERENCE_OK "+old+" -> "+now);
    }
}
