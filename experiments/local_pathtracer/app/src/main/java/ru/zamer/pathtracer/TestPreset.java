package ru.zamer.pathtracer;

/** User-facing one-tap test configurations. Optional effects can fall back. */
final class TestPreset {
    static final int DEFAULT=1;
    final String label;
    final int resolution,camera,glass,volume,ao,upscale;
    final boolean soft,ssr,ssgi,visibleGi,auto,walkAuto;
    private TestPreset(String label,int resolution,int camera,int glass,int volume,int ao,int upscale,
                       boolean soft,boolean ssr,boolean ssgi,boolean visibleGi,boolean auto,boolean walkAuto){
        this.label=label;this.resolution=resolution;this.camera=camera;this.glass=glass;this.volume=volume;
        this.ao=ao;this.upscale=upscale;this.soft=soft;this.ssr=ssr;this.ssgi=ssgi;this.visibleGi=visibleGi;this.auto=auto;this.walkAuto=walkAuto;
    }
    static TestPreset of(int id){
        switch(id){
            case 0:return new TestPreset("Быстро",3,1,1,0,0,1,true,false,false,true,false,true);
            case 1:return new TestPreset("Баланс",4,3,1,1,3,2,true,true,true,true,true,true);
            case 2:return new TestPreset("Максимум",1,3,2,2,3,0,true,true,true,true,false,false);
            default:throw new IllegalArgumentException("Test preset");
        }
    }
}
