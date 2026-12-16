package ru.zamer.pathtracer;
public final class GameUpscaleTest {
    private static void check(boolean v){if(!v)throw new AssertionError();}
    public static void main(String[] args){
        check(GameUpscale.forProfile(0)==1&&GameUpscale.forProfile(1)==2&&GameUpscale.forProfile(2)==0);
        check(!GameUpscale.enabled(0,1642,542,2345,774));
        check(!GameUpscale.enabled(2,2345,774,2345,774));
        check(!GameUpscale.enabled(2,2346,774,2345,774));
        check(GameUpscale.enabled(1,1642,542,2345,774));
        check(GameUpscale.enabled(2,1993,658,2345,774));
        check(GameUpscale.bytes(true,true,1642,542,2345,774)==(1642L*542+2345L*774)*4);
        check(GameUpscale.bytes(false,false,1642,542,2345,774)==0);
        float high=GameUpscale.sharpnessStops(850,850,1000,1000,false);
        float low=GameUpscale.sharpnessStops(700,700,1000,1000,false);
        float moving=GameUpscale.sharpnessStops(850,850,1000,1000,true);
        check(high<low&&moving>high);
        check(GameUpscale.sharpnessStops(0,0,1000,1000,false)==1.25f);
        float step=GameUpscale.smoothStops(high,moving,.016f);
        check(step>high&&step<moving);
        check(GameUpscale.smoothStops(high,moving,0)==high);
        float once=GameUpscale.smoothStops(high,moving,.032f);
        float twice=GameUpscale.smoothStops(step,moving,.016f);
        check(Math.abs(once-twice)<.00001f);
        check(GameUpscale.directInput(false,false,false,false,false));
        for(int mask=1;mask<32;mask++){
            check(!GameUpscale.directInput((mask&1)!=0,(mask&2)!=0,(mask&4)!=0,(mask&8)!=0,(mask&16)!=0));
        }
        // P84: lower optional presentation cost monotonically, keep full quality at stage zero.
        for(int requested=0;requested<=2;requested++){
            check(GameUpscale.effective(requested,0)==requested);
            check(GameUpscale.effective(requested,1)==requested);
            check(GameUpscale.effective(requested,2)==Math.min(requested,1));
            check(GameUpscale.effective(requested,3)==0);
            for(int stage=1;stage<=3;stage++)
                check(GameUpscale.effective(requested,stage)<=GameUpscale.effective(requested,stage-1));
        }
        System.out.println("GAME_UPSCALE_POLICY_OK");
    }
}
