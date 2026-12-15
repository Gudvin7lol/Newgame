#version 300 es
precision highp float;
precision highp int;
uniform highp sampler2D history;
uniform vec2 resolution;
uniform int sampleIndex;
uniform int bounceLimit;
uniform float yaw;
uniform float pitch;
uniform int lampOn;
uniform float dayScale;
uniform int lowPrecision,photoPbr;
uniform highp sampler2D bvhData;
uniform highp sampler2D triangleData;
uniform int nodeCount;

uniform int meshMode;
#ifdef PRIMARY_PASS
layout(location=0) out vec4 cachedDepth;
layout(location=1) out vec4 cachedNormal;
layout(location=2) out vec4 cachedGeometric;
layout(location=3) out vec4 cachedAlbedo;
#else
out vec4 color;
uniform int batchCount;
uniform int usePrimaryCache;
uniform int adaptiveSampling;
uniform highp sampler2D primaryDepth;
uniform highp sampler2D primaryNormal;
uniform highp sampler2D primaryGeometric;
uniform highp sampler2D primaryAlbedo;
#endif

uint rng;
float random() {
    rng ^= rng << 13u; rng ^= rng >> 17u; rng ^= rng << 5u;
    return float(rng >> 8u) / 16777216.0;
}
struct Hit { float t; vec3 n; vec3 albedo; int id; vec3 geometric; int material; };
vec3 inverseDirection(vec3 d){
    vec3 eps=mix(vec3(-1e-8),vec3(1e-8),greaterThanEqual(d,vec3(0.)));
    return 1./mix(eps,d,greaterThan(abs(d),vec3(1e-8)));
}
bool boxHit(vec3 ro, vec3 rd, vec3 inv, vec3 lo, vec3 hi, vec3 c, int id, bool anyHit, inout Hit h) {
    vec3 a=(lo-ro)*inv,b=(hi-ro)*inv;
    vec3 mn=min(a,b),mx=max(a,b);
    float t0=max(max(mn.x,mn.y),mn.z), t1=min(min(mx.x,mx.y),mx.z);
    if(t1<max(t0,0.001))return false;
    bool entry=t0>0.001;
    float t=entry?t0:t1;
    if(t>=h.t||t<0.001)return false;
    if(anyHit){h.id=id;h.t=t;return true;}
    vec3 q=entry?mn:mx;
    float signX=inv.x>0.?1.:-1.,signY=inv.y>0.?1.:-1.,signZ=inv.z>0.?1.:-1.;
    vec3 n;
    if(q.x==t)n=vec3(signX,0.,0.);
    else if(q.y==t)n=vec3(0.,signY,0.);
    else n=vec3(0.,0.,signZ);
    if(entry)n=-n;
    h=Hit(t,n,c,id,n,id);
    return true;
}
vec4 readData(highp sampler2D tex,int index){
    return texelFetch(tex,ivec2(index & 1023,index >> 10),0);
}
bool intersectsBounds(vec3 o,vec3 inv,vec3 lo,vec3 hi,float maxT){
    vec3 a=(lo-o)*inv,b=(hi-o)*inv;
    vec3 mn=min(a,b),mx=max(a,b);
    return min(min(min(mx.x,mx.y),mx.z),maxT)>=max(max(max(mn.x,mn.y),mn.z),.001);
}
bool triangleIntersection(vec3 o,vec3 d,int index,bool anyHit,inout float best,inout vec2 uv){
    int base=index*7;
    vec3 a=readData(triangleData,base).xyz;
    vec3 e1=readData(triangleData,base+1).xyz;
    vec3 e2=readData(triangleData,base+2).xyz;
    vec3 p=cross(d,e2);float det=dot(e1,p);
    if(abs(det)<1e-8)return false;
    // Test signed barycentric numerators before the reciprocal.
    float orientation=det<0.?-1.:1.;
    float denominator=abs(det);
    vec3 s=o-a;float u=dot(s,p)*orientation;
    if(u<0.||u>denominator)return false;
    vec3 q=cross(s,e1);float v=dot(d,q)*orientation;
    if(v<0.||u+v>denominator)return false;
    float t=dot(e2,q)*orientation;
    if(t<=.001*denominator||t>=best*denominator)return false;
    if(anyHit)return true;
    float invDet=1./denominator;
    best=t*invDet;uv=vec2(u,v)*invDet;return true;
}
Hit shadeTriangle(vec3 d,int index,float t,vec2 uv){
    int base=index*7;
    vec3 e1=readData(triangleData,base+1).xyz;
    vec3 e2=readData(triangleData,base+2).xyz;
    vec3 g=normalize(cross(e1,e2));if(dot(g,d)>0.)g=-g;
    vec3 n=readData(triangleData,base+3).xyz*(1.-uv.x-uv.y)
         +readData(triangleData,base+4).xyz*uv.x
         +readData(triangleData,base+5).xyz*uv.y;
    n=dot(n,n)>1e-8?normalize(n):g;
    if(dot(n,g)<0.)n=-n;
    if(dot(n,d)>=0.||dot(n,g)<.25)n=g;
    vec4 material=readData(triangleData,base+6);
    int m=int(material.w+.5)%10;
    return Hit(t,n,material.xyz,meshMode==2?(m==6?11:9):6,g,m);
}
bool meshHit(vec3 o,vec3 d,vec3 inv,bool anyHit,inout Hit h){
    int i=0,closest=-1;
    float best=h.t;
    vec2 uv=vec2(0.);
    while(i<nodeCount){
        vec4 lo=readData(bvhData,i*2),hi=readData(bvhData,i*2+1);
        int escape=int(lo.w);
        if(!intersectsBounds(o,inv,lo.xyz,hi.xyz,best)){i=escape;continue;}
        int meta=int(hi.w);
        if(meta<0){i++;continue;}
        int first=meta>>3,count=meta&7;
        for(int j=0;j<4;j++){
            if(j>=count)break;
            if(triangleIntersection(o,d,first+j,anyHit,best,uv)){
                if(anyHit)return true;
                closest=first+j;
            }
        }
        i=escape;
    }
    if(closest<0)return false;
    h=shadeTriangle(d,closest,best,uv);
    return true;
}
Hit scene(vec3 o, vec3 d, float maxT, bool anyHit) {
    Hit h=Hit(maxT,vec3(0),vec3(0),0,vec3(0),0);
    vec3 inv=inverseDirection(d);
    vec3 wall=vec3(.75,.68,.58), fabric=vec3(.48,.35,.23), oak=vec3(.40,.23,.11);
    if(boxHit(o,d,inv,vec3(-2.6,-.12,-2.1),vec3(2.6,0,2.1),oak,1,anyHit,h)&&anyHit)return h;
    if(boxHit(o,d,inv,vec3(-2.6,2.7,-2.1),vec3(2.6,2.82,2.1),vec3(.82),2,anyHit,h)&&anyHit)return h;
    if(boxHit(o,d,inv,vec3(-2.6,0,-2.1),vec3(-2.5,2.7,2.1),wall,2,anyHit,h)&&anyHit)return h;
    if(boxHit(o,d,inv,vec3(2.5,0,-2.1),vec3(2.6,2.7,2.1),wall,2,anyHit,h)&&anyHit)return h;
    if(boxHit(o,d,inv,vec3(-2.5,0,2),vec3(2.5,2.7,2.1),wall,2,anyHit,h)&&anyHit)return h;
    // Conservative bounds for all rear wall pieces and window mullions.
    if(intersectsBounds(o,inv,vec3(-2.5,0,-2.1),vec3(2.5,2.7,-1.98),h.t)){
    // Rear wall, actual 1.8 x 1.4 m opening.
    if(boxHit(o,d,inv,vec3(-2.5,0,-2.1),vec3(-.9,2.7,-2),wall,2,anyHit,h)&&anyHit)return h;
    if(boxHit(o,d,inv,vec3(.9,0,-2.1),vec3(2.5,2.7,-2),wall,2,anyHit,h)&&anyHit)return h;
    if(boxHit(o,d,inv,vec3(-.9,0,-2.1),vec3(.9,.85,-2),wall,2,anyHit,h)&&anyHit)return h;
    if(boxHit(o,d,inv,vec3(-.9,2.25,-2.1),vec3(.9,2.7,-2),wall,2,anyHit,h)&&anyHit)return h;
    if(boxHit(o,d,inv,vec3(-.025,.85,-2.07),vec3(.025,2.25,-1.98),vec3(.12),2,anyHit,h)&&anyHit)return h;
    if(boxHit(o,d,inv,vec3(-.9,1.52,-2.07),vec3(.9,1.57,-1.98),vec3(.12),2,anyHit,h)&&anyHit)return h;
    }
    if(boxHit(o,d,inv,vec3(-1.95,.002,-.82),vec3(.65,.015,1.03),vec3(.53,.49,.42),4,anyHit,h)&&anyHit)return h;
    if(meshMode!=0){
        if(meshHit(o,d,inv,anyHit,h)&&anyHit)h.id=6;
        return h;
    }
    // Sofa: separate body, armrests, seat cushions and backs.
    if(boxHit(o,d,inv,vec3(-2.1,.10,-1.8),vec3(.35,.38,-.88),fabric,3,anyHit,h)&&anyHit)return h;
    if(boxHit(o,d,inv,vec3(-2.1,.38,-1.8),vec3(-1.88,.75,-.88),fabric,3,anyHit,h)&&anyHit)return h;
    if(boxHit(o,d,inv,vec3(.13,.38,-1.8),vec3(.35,.75,-.88),fabric,3,anyHit,h)&&anyHit)return h;
    for(int i=0;i<3;i++){
        float x=-1.87+float(i)*.67;
        if(boxHit(o,d,inv,vec3(x,.38,-1.56),vec3(x+.65,.52,-.9),fabric*1.14,3,anyHit,h)&&anyHit)return h;
        if(boxHit(o,d,inv,vec3(x,.52,-1.78),vec3(x+.65,.88,-1.56),fabric*1.08,3,anyHit,h)&&anyHit)return h;
    }
    // Coffee table, four legs.
    if(boxHit(o,d,inv,vec3(-1.55,.43,-.46),vec3(.05,.49,.40),oak,5,anyHit,h)&&anyHit)return h;
    for(int i=0;i<4;i++){
        float x=(i%2==0)?-1.48:-.10, z=(i<2)?-.39:.30;
        if(boxHit(o,d,inv,vec3(x,.015,z),vec3(x+.045,.43,z+.045),vec3(.035),5,anyHit,h)&&anyHit)return h;
    }
    // Sideboard and cabinet.
    if(boxHit(o,d,inv,vec3(1.45,.09,-1.90),vec3(2.37,1.06,-.95),vec3(.46,.29,.15),5,anyHit,h)&&anyHit)return h;
    if(boxHit(o,d,inv,vec3(1.42,1.06,-1.94),vec3(2.40,1.12,-.91),vec3(.14,.12,.10),5,anyHit,h)&&anyHit)return h;
    if(boxHit(o,d,inv,vec3(1.45,.25,-.95),vec3(2.37,.96,-.93),vec3(.56,.42,.26),5,anyHit,h)&&anyHit)return h;
    if(boxHit(o,d,inv,vec3(1.88,.65,-.93),vec3(1.94,.83,-.90),vec3(.06),5,anyHit,h)&&anyHit)return h;
    return h;
}
vec3 surface(Hit h, vec3 p) {
    if(h.id==1){
        float row=floor((p.z+2.0)/.19);
        vec2 uv=vec2((p.x+2.5+mod(row,2.0)*.6)/1.2,(p.z+2.0)/.19);
        float seam=min(min(fract(uv.x),1.-fract(uv.x)),min(fract(uv.y),1.-fract(uv.y)));
        float v=fract(sin(dot(floor(uv),vec2(12.9898,78.233)))*43758.5453);
        float grain=.95+.05*sin(p.z*210.+sin(p.x*7.)*3.);
        return h.albedo*(.8+.35*v)*grain*mix(.52,1.,smoothstep(.004,.016,seam));
    }
    return h.albedo;
}
vec3 cosineDir(vec3 n){
    float u=random(), a=6.2831853*random(), r=sqrt(u);
    vec3 t=normalize(cross(abs(n.y)<.99?vec3(0,1,0):vec3(1,0,0),n));
    return normalize(t*(r*cos(a))+cross(n,t)*(r*sin(a))+n*sqrt(1.-u));
}
// P55: single-scattering GGX + Fresnel-reduced Lambertian base.
const float PI=3.14159265359;
void properties(int m,out float rough,out float metal){
    rough=.78;metal=0.;
    if(m==1)rough=.46;
    else if(m==2)rough=.82;
    else if(m==3||m==4)rough=.88;
    else if(m==5)rough=.42;
    else if(m==8)rough=.55;
    else if(m==7){rough=.32;metal=.85;}
    else if(m==6)rough=.73;
}
vec3 fresnelPbr(vec3 f0,float vh){
    float x=1.-clamp(vh,0.,1.);float x2=x*x;
    return f0+(1.-f0)*x2*x2*x;
}
float ggxD(float nh,float a2){
    float k=nh*nh*(a2-1.)+1.;
    return a2/max(PI*k*k,1e-8);
}
float specProbability(vec3 a,float metal){
    vec3 f0=mix(vec3(.04),a,metal);
    return clamp(dot(f0,vec3(.2126,.7152,.0722))+.12,.15,.85);
}
vec3 evalPbr(vec3 n,vec3 v,vec3 l,vec3 a,float rough,float metal,out float pdf){
    float nv=max(dot(n,v),0.),nl=max(dot(n,l),0.);
    pdf=0.;
    if(nv<=0.||nl<=0.)return vec3(0);
    vec3 hv=v+l;
    if(dot(hv,hv)<1e-8)return vec3(0);
    vec3 h=normalize(hv);
    float nh=max(dot(n,h),0.),vh=max(dot(v,h),1e-6);
    float alpha=rough*rough,a2=alpha*alpha;
    float D=ggxD(nh,a2);
    // Correlated Smith visibility, already divided by 4*NoL*NoV.
    float vis=.5/max(nl*sqrt(nv*nv*(1.-a2)+a2)+nv*sqrt(nl*nl*(1.-a2)+a2),1e-6);
    vec3 F=fresnelPbr(mix(vec3(.04),a,metal),vh);
    float ps=specProbability(a,metal);
    // Visible-normal GGX sampling (P56) has a different directional PDF
    // than sampling the complete distribution (P55). Keep them matched.
    float g1=2.*nv/max(nv+sqrt(nv*nv*(1.-a2)+a2),1e-6);
    float specPdf=photoPbr>=2?D*g1/max(4.*nv,1e-6):D*nh/(4.*vh);
    pdf=mix(nl/PI,specPdf,ps);
    return (1.-F)*a*(1.-metal)/PI+D*vis*F;
}
// Sample the GGX distribution of microfacet normals visible from V.
// Stretch the view, sample the projected disk, unstretch the normal.
vec3 visibleGgx(vec3 n,vec3 v,float alpha,float u,float phi){
    vec3 t=normalize(cross(abs(n.y)<.99?vec3(0,1,0):vec3(1,0,0),n));
    vec3 b=cross(n,t);
    vec3 vh=normalize(vec3(alpha*dot(v,t),alpha*dot(v,b),max(dot(v,n),1e-6)));
    float lensq=dot(vh.xy,vh.xy);
    vec3 t1=lensq>1e-12?vec3(-vh.y,vh.x,0.)*inversesqrt(lensq):vec3(1,0,0);
    vec3 t2=cross(vh,t1);
    float radius=sqrt(u),x=radius*cos(phi),y=radius*sin(phi);
    float s=.5*(1.+vh.z);
    y=mix(sqrt(max(1.-x*x,0.)),y,s);
    vec3 h=x*t1+y*t2+sqrt(max(1.-x*x-y*y,0.))*vh;
    vec3 m=normalize(vec3(alpha*h.xy,max(h.z,1e-6)));
    return normalize(t*m.x+b*m.y+n*m.z);
}
vec3 samplePbr(vec3 n,vec3 v,vec3 a,float rough,float metal){
    if(random()>=specProbability(a,metal))return cosineDir(n);
    float u=random(),phi=2.*PI*random();
    float alpha=rough*rough,a2=alpha*alpha;
    if(photoPbr>=2){
        vec3 h=visibleGgx(n,v,alpha,u,phi);
        if(dot(v,h)<=0.)return vec3(0);
        return reflect(-v,h);
    }
    float ct=sqrt((1.-u)/max(1.+(a2-1.)*u,1e-8));
    float st=sqrt(max(1.-ct*ct,0.));
    vec3 t=normalize(cross(abs(n.y)<.99?vec3(0,1,0):vec3(1,0,0),n));
    vec3 h=normalize(t*(st*cos(phi))+cross(n,t)*(st*sin(phi))+n*ct);
    if(dot(v,h)<=0.)return vec3(0);
    return reflect(-v,h);
}
vec3 directLight(vec3 p,vec3 n,vec3 g,vec3 albedo,vec3 v,float rough,float metal){
    // Next-event estimation: one uniformly sampled rectangular emitter.
    float lampProbability=lampOn==1?.5:0.;
    if(photoPbr>=2&&lampOn==1){
        // Estimate projected solid angle times source luminance. A nonzero
        // lower bound keeps both rectangular emitters sampleable.
        vec3 dl=vec3(0,2.60,0)-p,dw=vec3(0,1.55,-2.11)-p;
        float l2=max(dot(dl,dl),.05),w2=max(dot(dw,dw),.05);
        vec3 l=dl*inversesqrt(l2),w=dw*inversesqrt(w2);
        float el=10.774*.48*max(l.y,0.)*max(dot(n,l),.05)/l2;
        float ew=6.8596*dayScale*2.52*max(-w.z,0.)*max(dot(n,w),.05)/w2;
        lampProbability=clamp(el/max(el+ew,1e-6),.08,.92);
    }
    bool ceiling=lampOn==1&&random()<lampProbability;
    float invPdf=ceiling?1./lampProbability:1./max(1.-lampProbability,1e-6);
    vec3 lp,ln,le;float area;
    if(ceiling){
        lp=vec3((random()-.5)*.8,2.60,(random()-.5)*.6);
        ln=vec3(0,-1,0);le=vec3(15.,10.,6.);area=.48;
    }else{
        lp=vec3((random()-.5)*1.8,.85+random()*1.4,-2.11);
        ln=vec3(0,0,1);le=vec3(6.,7.,8.)*dayScale;area=2.52;
    }
    vec3 delta=lp-p;float dist2=dot(delta,delta);float dist=sqrt(dist2);vec3 l=delta/max(dist,.001);
    float cs=max(dot(n,l),0.),cl=max(dot(ln,-l),0.);
    if(cs*cl<=0.||dot(g,l)<=0.)return vec3(0);
    Hit shadow=scene(p+g*.002,l,dist-.004,true);
    if(shadow.id!=0)return vec3(0);
    if(photoPbr>=1){
        float pdf;
        vec3 f=evalPbr(n,v,l,albedo,rough,metal,pdf);
        return f*le*(area*invPdf*cs*cl/max(dist2,.001));
    }
    return albedo*le*(area*invPdf*cs*cl/(3.14159265*max(dist2,.001)));
}
vec3 path(vec3 o,vec3 d,Hit firstHit,bool cached){
    vec3 radiance=vec3(0), throughput=vec3(1);
    for(int i=0;i<5;i++){
        if(i>=bounceLimit)break;
        Hit h=(i==0&&cached)?firstHit:scene(o,d,100.,false);
        if(h.id==0){
            if(i==0)radiance+=throughput*vec3(.8,1.05,1.3)*dayScale;
            break;
        }
        vec3 p=o+d*h.t,n=h.n,a=surface(h,p);
        if(h.id==11&&lampOn==1&&n.y<-.3){if(i==0)radiance+=throughput*vec3(15.,10.,6.);break;}
        float rough,metal;properties(h.material,rough,metal);
        vec3 v=-d;
        radiance+=throughput*directLight(p,n,h.geometric,a,v,rough,metal);
        if(i+1>=bounceLimit)break;
        o=p+h.geometric*.002;
        if(photoPbr>=1){
            d=samplePbr(n,v,a,rough,metal);
            if(dot(d,h.geometric)<=0.||dot(n,d)<=0.)break;
            float pdf;
            vec3 f=evalPbr(n,v,d,a,rough,metal,pdf);
            if(pdf<=1e-8)break;
            throughput*=f*(max(dot(n,d),0.)/pdf);
        }else{
            throughput*=a;d=cosineDir(n);
            if(dot(d,h.geometric)<=0.)break;
        }
    }
    return max(radiance,vec3(0));
}
vec3 cameraRay(vec2 pixel){
    vec2 uv=pixel/resolution;
    vec3 f=normalize(vec3(sin(yaw)*cos(pitch),sin(pitch),-cos(yaw)*cos(pitch)));
    vec3 r=normalize(cross(f,vec3(0,1,0))),up=cross(r,f);
    vec2 screen=(uv*2.-1.)*vec2(resolution.x/resolution.y,1.);
    return normalize(f+.63*(r*screen.x+up*screen.y));
}
const vec3 cameraOrigin=vec3(.65,1.55,1.77);
void main(){
#ifdef PRIMARY_PASS
    vec3 d=cameraRay(gl_FragCoord.xy);
    Hit h=scene(cameraOrigin,d,100.,false);
    // Split depth into exactly representable coarse units and a small residual.
    float coarse=floor(h.t*128.)/128.;
    cachedDepth=vec4(coarse,h.t-coarse,float(h.id),0.);
    cachedNormal=vec4(h.n,0.);
    cachedGeometric=vec4(h.geometric,0.);
    cachedAlbedo=vec4(h.albedo,float(h.material));
#else
    ivec2 pixel=ivec2(gl_FragCoord.xy);
    uvec2 pix=uvec2(pixel);
    bool cached=usePrimaryCache==1;
    Hit firstHit=Hit(100.,vec3(0),vec3(0),0,vec3(0),0);
    vec4 previous=sampleIndex==0?vec4(0.):texelFetch(history,pixel,0);
    // Negative alpha is a persistent convergence flag, with the frozen sample count.
    if(adaptiveSampling==1&&sampleIndex>0&&previous.a<0.){
        color=previous;return;
    }
    vec3 centerDir=vec3(0.);
    if(cached)centerDir=cameraRay(gl_FragCoord.xy);
    if(cached){
        vec4 info=texelFetch(primaryDepth,pixel,0);
        firstHit.t=info.x+info.y;
        firstHit.id=int(info.z+.5);
        if(firstHit.id!=0){
            firstHit.n=normalize(texelFetch(primaryNormal,pixel,0).xyz);
            firstHit.geometric=normalize(texelFetch(primaryGeometric,pixel,0).xyz);
            vec4 mat=texelFetch(primaryAlbedo,pixel,0);
            firstHit.albedo=mat.xyz;firstHit.material=int(mat.w+.5);
        }
    }
    vec3 sum=vec3(0.);
    float sumMoment=0.;
    for(int j=0;j<4;j++){
        if(j>=batchCount)break;
        int s=sampleIndex+j;
        rng=(pix.x+1u)*1973u^(pix.y+1u)*9277u^uint(s+1)*26699u;
        rng|=1u;
        vec2 jitter=vec2(random(),random())-.5;
        vec3 d=cached?centerDir:cameraRay(gl_FragCoord.xy+jitter);
        vec3 v=min(path(cameraOrigin,d,firstHit,cached),vec3(32.));
        if(lowPrecision==1)v=v/(1.+v);
        sum+=v;
        if(adaptiveSampling==1){float l=dot(v,vec3(.2126,.7152,.0722));sumMoment+=l*l;}
    }
    float n=float(batchCount),total=float(sampleIndex+batchCount);
    vec3 mean=previous.rgb+(sum-previous.rgb*n)/total;
    float moment=1.;
    if(adaptiveSampling==1){
        moment=previous.a+(sumMoment-previous.a*n)/total;
        // Conservative floor accounts for FP16 moment rounding.
        float l=dot(mean,vec3(.2126,.7152,.0722));
        float variance=max(moment-l*l,.002*max(moment,l*l)+.00002);
        float error=1.96*sqrt(variance/max(total-1.,1.));
        float minimum=l<.025?128.:64.;
        // The stopping rule is heuristic; dark pixels keep a higher minimum.
        // Check every 32 samples, and keep the original mean when frozen.
        if(total>=minimum && (int(total)&31)==0 && error<max(.0025,.045*l))
            moment=-total;
    }
    color=vec4(mean,moment);
#endif
}
