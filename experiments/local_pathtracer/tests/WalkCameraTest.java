package ru.zamer.pathtracer;
public final class WalkCameraTest {
    static void check(boolean b){if(!b)throw new AssertionError();}
    public static void main(String[] args){
        WalkCamera c=new WalkCamera();check(WalkCamera.clear(c.x,c.z));
        c.move(0,1,0,.1f);check(c.z<1.77f&&Math.abs(c.x-.65f)<1e-6);
        for(int i=0;i<1000;i++){c.move(0,1,0,.1f);check(WalkCamera.clear(c.x,c.z));}
        c.home();
        for(int i=0;i<1000;i++){c.move(0,0,-1,.1f);check(WalkCamera.clear(c.x,c.z));}
        check(c.x>=-2.32f);check(!WalkCamera.clear(-.65f,.27f));check(!WalkCamera.clear(-.88f,-1.34f));
        check(!WalkCamera.clear(1.86f,-1.64f));
        c.home();c.move((float)Math.PI/2,1,0,.1f);check(c.x>.65f);
        c.home();check(!c.move(0,0,0,.1f));check(!c.move(0,1,0,Float.NaN));
        System.out.println("WALK_CAMERA_OK");
    }
}
