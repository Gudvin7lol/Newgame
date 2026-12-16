package ru.zamer.pathtracer;

public final class CameraReuseTest {
    private static void check(boolean value){if(!value)throw new AssertionError();}
    public static void main(String[] args){
        check(CameraReuse.refresh(false,true,true,16_000_000L));
        check(CameraReuse.refresh(true,false,true,16_000_000L));
        check(CameraReuse.refresh(true,true,false,16_000_000L));
        check(!CameraReuse.refresh(true,true,true,99_999_999L));
        check(CameraReuse.refresh(true,true,true,100_000_000L));
        check(CameraReuse.refresh(true,true,true,-1));
        check(Math.abs(CameraReuse.elapsedSeconds(100_000_001L,1L)-.1f)<1e-6);
        for(int fps:new int[]{30,60,120}){
            long last=1;
            int updates=1;
            for(int frame=1;frame<fps;frame++){
                long now=1+frame*1_000_000_000L/fps;
                if(CameraReuse.refresh(true,true,true,now-last)){last=now;updates++;}
            }
            check(updates==10);
        }
        System.out.println("P88_CAMERA_REUSE_OK");
    }
}
