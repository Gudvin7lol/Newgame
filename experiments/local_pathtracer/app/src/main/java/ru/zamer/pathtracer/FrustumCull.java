package ru.zamer.pathtracer;

/** Conservative world AABB tests against the exact jittered preview projection. */
final class FrustumCull {
    private final double[][] planes=new double[6][4];
    FrustumCull(float ex,float ey,float ez,float yaw,float pitch,float aspect,float jx,float jy){
        this(ex,ey,ez,yaw,pitch,aspect,jx,jy,.63f);
    }
    FrustumCull(float ex,float ey,float ez,float yaw,float pitch,float aspect,float jx,float jy,float tanHalf){
        double cy=Math.cos(yaw),sy=Math.sin(yaw),cp=Math.cos(pitch),sp=Math.sin(pitch);
        double[] f={sy*cp,sp,-cy*cp},r={cy,0,sy},u={-sy*sp,cp,cy*sp};
        double ax=tanHalf*aspect,ay=tanHalf;
        plane(0,r,f,1/ax,1+jx,ex,ey,ez,0);
        plane(1,r,f,-1/ax,1-jx,ex,ey,ez,0);
        plane(2,u,f,1/ay,1+jy,ex,ey,ez,0);
        plane(3,u,f,-1/ay,1-jy,ex,ey,ez,0);
        // z clip from preview.vert: clipZ=1.002002*z-.02002002.
        plane(4,f,f,0,1,ex,ey,ez,-.02002002/2.002002);
        plane(5,f,f,0,-1,ex,ey,ez,.02002002/.002002);
    }
    // Exact symmetric window atlas projection, independently clipped per side.
    FrustumCull(float ex,float ey,float ez,float nx,float nz){
        double[] f={nx,0,nz},r={-nz,0,nx},u={0,1,0};
        plane(0,r,f,.18,1,ex,ey,ez,0);plane(1,r,f,-.18,1,ex,ey,ez,0);
        plane(2,u,f,.18,1,ex,ey,ez,0);plane(3,u,f,-.18,1,ex,ey,ez,0);
        plane(4,f,f,0,1,ex,ey,ez,-.035);
        plane(5,f,f,0,-1,ex,ey,ez,60.1);
    }
    private void plane(int i,double[] axis,double[] forward,double a,double b,float ex,float ey,float ez,double c){
        double[] p=planes[i];
        for(int k=0;k<3;k++)p[k]=a*axis[k]+b*forward[k];
        double len=Math.sqrt(p[0]*p[0]+p[1]*p[1]+p[2]*p[2]);
        p[3]=c-p[0]*ex-p[1]*ey-p[2]*ez;
        for(int k=0;k<4;k++)p[k]/=len;
    }
    boolean visible(float[] bounds){
        // A positive support vertex is the maximum plane distance of the box.
        // Leave a 1 cm guard band for CPU/GPU precision and clipped edges.
        for(double[] p:planes){
            double d=p[3];
            for(int k=0;k<3;k++)d+=p[k]*bounds[p[k]>=0?k+3:k];
            if(d<-.01)return false;
        }
        return true;
    }
}
