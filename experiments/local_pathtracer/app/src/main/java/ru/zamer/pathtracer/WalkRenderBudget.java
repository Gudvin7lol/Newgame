package ru.zamer.pathtracer;

/** Motion-only pass budgets. No user preference mutation or target resizing. */
final class WalkRenderBudget {
    private static final long HOLD=280_000_000L;
    private boolean initialized;
    private float x,z,yaw,pitch;
    private long motionTime=-1;
    void reset(){initialized=false;motionTime=-1;}
    boolean update(boolean enabled,float px,float pz,float y,float p,long now){
        if(!enabled){reset();return false;}
        if(!initialized){initialized=true;x=px;z=pz;yaw=y;pitch=p;return false;}
        double angle=Math.IEEEremainder(y-yaw,2*Math.PI);
        if(Math.hypot(px-x,pz-z)>.0005||Math.abs(angle)>.0005||Math.abs(p-pitch)>.0005){
            motionTime=now;x=px;z=pz;yaw=y;pitch=p;
        }
        return motionTime>=0&&now>=motionTime&&now-motionTime<HOLD;
    }
    static int volume(boolean reduced,int requested){return reduced?Math.min(requested,1):requested;}
}
