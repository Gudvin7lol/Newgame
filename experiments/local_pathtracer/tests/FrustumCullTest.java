package ru.zamer.pathtracer;

public final class FrustumCullTest {
    static void check(boolean b){if(!b)throw new AssertionError();}
    public static void main(String[] args){
        FrustumCull c=new FrustumCull(0,0,0,0,0,1,0,0);
        check(c.visible(new float[]{-.1f,-.1f,-2,.1f,.1f,-1}));
        check(!c.visible(new float[]{-.1f,-.1f,1,.1f,.1f,2}));
        check(!c.visible(new float[]{3,0,-2,4,1,-1}));
        check(c.visible(new float[]{-3,-3,-2,3,3,-1}));
        check(!c.visible(new float[]{0,0,-12,1,1,-11}));
        java.util.Random rng=new java.util.Random(74);
        for(int i=0;i<20000;i++){
            float ex=rng.nextFloat()*4-2,ey=rng.nextFloat()*2,ez=rng.nextFloat()*4-2;
            float yaw=rng.nextFloat()*6.28f-3.14f,pitch=rng.nextFloat()*2.6f-1.3f;
            float aspect=.5f+rng.nextFloat()*3,jx=rng.nextFloat()*.02f-.01f,jy=rng.nextFloat()*.02f-.01f;
            double cy=Math.cos(yaw),sy=Math.sin(yaw),cp=Math.cos(pitch),sp=Math.sin(pitch);
            double z=.02+rng.nextDouble()*9.9;
            double x=(rng.nextDouble()*2-1-jx)*.63*aspect*z,y=(rng.nextDouble()*2-1-jy)*.63*z;
            float px=(float)(ex+cy*x-sy*sp*y+sy*cp*z);
            float py=(float)(ey+cp*y+sp*z);
            float pz=(float)(ez+sy*x+cy*sp*y-cy*cp*z);
            c=new FrustumCull(ex,ey,ez,yaw,pitch,aspect,jx,jy);
            check(c.visible(new float[]{px-.01f,py-.01f,pz-.01f,px+.01f,py+.01f,pz+.01f}));
        }
        // P87: a coarse group spanning the camera cannot be rejected,
        // but a tighter offscreen sub-group can be culled safely.
        FrustumCull camera=new FrustumCull(0,0,0,0,0,1,0,0);
        check(camera.visible(new float[]{-.2f,-.2f,-3,6,.2f,-2}));
        check(camera.visible(new float[]{-.2f,-.2f,-3,.2f,.2f,-2}));
        check(!camera.visible(new float[]{5,-.2f,-3,6,.2f,-2}));
        // AO uses the unjittered camera, not the light projection.
        for(int i=0;i<1000;i++){
            float z=-.1f-rng.nextFloat()*8;
            float x=(rng.nextFloat()*2-1)*.63f*-z;
            float y=(rng.nextFloat()*2-1)*.63f*-z;
            check(camera.visible(new float[]{x-.002f,y-.002f,z-.002f,x+.002f,y+.002f,z+.002f}));
        }
        System.out.println("P74_FRUSTUM_CULL_OK");
    }
}
