package ru.zamer.pathtracer;
public final class TestPresetTest {
    private static void check(boolean v){if(!v)throw new AssertionError();}
    public static void main(String[] args){
        TestPreset p=TestPreset.of(TestPreset.DEFAULT);
        check(p.resolution==4&&p.auto&&p.ssr&&p.ssgi&&p.visibleGi&&p.ao==3&&p.volume==1&&p.upscale==2&&p.walkAuto);
        TestPreset fast=TestPreset.of(0);
        check(fast.resolution==3&&!fast.ssgi&&!fast.ssr&&fast.upscale==1&&fast.visibleGi&&fast.walkAuto&&!fast.auto);
        TestPreset max=TestPreset.of(2);
        check(max.resolution==1&&!max.auto&&max.ssr&&max.ssgi&&max.visibleGi&&max.volume==2&&!max.walkAuto&&max.upscale==0);
        System.out.println("TEST_PRESETS_OK");
    }
}
