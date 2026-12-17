package ru.zamer.pathtracer;

/** Ground-plane walk in the fixed HD test room, dimensions in metres. */
final class WalkCamera {
    static double angleDistance(float a,float b){return Math.abs(Math.IEEEremainder((double)a-b,2*Math.PI));}
    static final float HEIGHT=1.55f,RADIUS=.18f,SPEED=1.35f;
    float x=.65f,z=1.77f;
    // Conservative footprints of sofa, coffee table, cabinet, curtains.
    // Includes an allowance for the legacy/reference furniture variants.
    private static final float[][] BLOCKS={
        {-2.15f,.40f,-1.85f,-.87f},
        {-1.57f,.10f,-.48f,.70f},
        {1.33f,2.38f,-1.98f,-.88f},
        {-1.33f,-.88f,-1.98f,-1.79f},
        {.88f,1.33f,-1.98f,-1.79f}
    };
    interface Navigation {boolean clear(float x,float z);float homeX();float homeZ();default boolean freeClear(float x,float z){return clear(x,z);}}
    Navigation navigation;
    boolean freeWalk=false;
    void home(){x=navigation==null?.65f:navigation.homeX();z=navigation==null?1.77f:navigation.homeZ();}
    private boolean canMove(float x,float z){
        if(freeWalk&&navigation!=null)return navigation.freeClear(x,z);
        return navigation==null?clear(x,z):navigation.clear(x,z);
    }
    static boolean clear(float x,float z){
        if(!Float.isFinite(x)||!Float.isFinite(z)||x<-2.5f+RADIUS||x>2.5f-RADIUS||z<-2+RADIUS||z>2-RADIUS)return false;
        for(float[] b:BLOCKS){
            float dx=x-Math.max(b[0],Math.min(x,b[1])),dz=z-Math.max(b[2],Math.min(z,b[3]));
            if(dx*dx+dz*dz<RADIUS*RADIUS)return false;
        }
        return true;
    }
    // Radial dead zone preserves diagonal direction and analog speed.
    static float axisScale(float length){
        if(!Float.isFinite(length)||length<=.12f)return 0;
        return Math.min(1f,(length-.12f)/.88f)/length;
    }
    static float approach(float current,float target,float dt){
        if(!Float.isFinite(current)||!Float.isFinite(target)||!Float.isFinite(dt)||dt<=0)return 0;
        float value=target+(current-target)*(float)Math.exp(-Math.min(dt,.1f)*(target==0?22:14));
        return Math.abs(value)<.002f&&target==0?0:value;
    }
    boolean move(float yaw,float forward,float side,float dt){
        if(!Float.isFinite(yaw)||!Float.isFinite(dt)||!Float.isFinite(forward)||!Float.isFinite(side)||dt<=0)return false;
        float norm=Math.max(1f,(float)Math.hypot(forward,side));
        float distance=SPEED*Math.min(dt,.10f)/norm;
        float dx=(float)(Math.sin(yaw)*forward+Math.cos(yaw)*side)*distance;
        float dz=(float)(-Math.cos(yaw)*forward+Math.sin(yaw)*side)*distance;
        float oldX=x,oldZ=z;
        int steps=Math.max(1,(int)Math.ceil(Math.hypot(dx,dz)/.04));
        for(int i=0;i<steps;i++){
            if(canMove(x+dx/steps,z))x+=dx/steps;
            if(canMove(x,z+dz/steps))z+=dz/steps;
        }
        return oldX!=x||oldZ!=z;
    }
}
