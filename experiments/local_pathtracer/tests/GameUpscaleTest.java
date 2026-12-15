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
        System.out.println("GAME_UPSCALE_POLICY_OK");
    }
}
