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
        check(WalkCamera.axisScale(.10f)==0);
        check(Math.abs(WalkCamera.axisScale(1)-1)<1e-6);
        check(Math.abs(WalkCamera.axisScale(2)*2-1)<1e-6);
        c.home();c.move(0,.5f,0,.1f);check(Math.abs(c.z-(1.77f-.5f*WalkCamera.SPEED*.1f))<1e-5);
        c.home();c.move(0,1,1,.1f);check(Math.abs(Math.hypot(c.x-.65f,c.z-1.77f)-WalkCamera.SPEED*.1f)<1e-5);
        float a=WalkCamera.approach(0,1,.1f),b=0;
        for(int i=0;i<10;i++)b=WalkCamera.approach(b,1,.01f);
        check(Math.abs(a-b)<1e-5);
        for(int i=0;i<60;i++)b=WalkCamera.approach(b,0,1f/60f);
        check(b==0);
        check(WalkCamera.angleDistance(3.13f,-3.13f)<.03);
        check(WalkCamera.angleDistance(0,.5f)>.30);
        check(WalkCamera.angleDistance(0,(float)(4*Math.PI))<.00001);
        check(WalkCamera.angleDistance(.25f,.25f)==0);
        check(WalkCamera.lens(.45f)==.94f);
        check(WalkCamera.lens(1.8f)==.80f);
        c.navigation=new WalkCamera.Navigation(){
            public float homeX(){return 0;}
            public float homeZ(){return 0;}
            public boolean clear(float x,float z){return Math.abs(x)<1.5f&&z>-.25f&&z<4;}
        };
        c.home();
        check(Math.cos(c.openHeading())<-.90);
        System.out.println("WALK_CAMERA_OK");
    }
}
