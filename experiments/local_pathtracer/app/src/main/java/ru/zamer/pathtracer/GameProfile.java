package ru.zamer.pathtracer;

/** Named starting settings, not measured FPS guarantees. */
final class GameProfile {
    final String label;
    final int resolution,hdr,camera,glass,volume,ao;
    final boolean taa,soft,ssr;
    private GameProfile(String label,int resolution,int camera,int glass,int volume,int ao,boolean taa,boolean soft,boolean ssr){
        this.label=label;this.resolution=resolution;this.hdr=1;this.camera=camera;
        this.glass=glass;this.volume=volume;this.ao=ao;this.taa=taa;this.soft=soft;this.ssr=ssr;
    }
    static GameProfile of(int id){
        switch(id){
            case 0:return new GameProfile("QUALITY FAST",3,1,1,0,0,true,false,false);
            case 1:return new GameProfile("QUALITY BALANCED",4,3,1,0,0,true,true,false);
            case 2:return new GameProfile("QUALITY MAX",1,3,2,2,1,true,true,true);
            default:throw new IllegalArgumentException("Profile");
        }
    }
    static int colorTargets(boolean history){return history?3:1;}
    // Estimates attachment payload only. Depth24 storage assumed 4 bytes;
    // excludes driver padding, texture assets, geometry, AO/shadow and photo buffers.
    static long previewBytes(int w,int h,boolean hdr,int colors,boolean depth,boolean ssr,boolean taa,
                             int bloomW,int bloomH,int volumeW,int volumeH,boolean exposure){
        long pixels=(long)w*h;
        return pixels*((hdr?8L:4L)*colors+(depth?4:0)+(ssr?20:0)+(taa?8:0))
            +(long)bloomW*bloomH*16+(long)volumeW*volumeH*8+(exposure?16:0);
    }
}
