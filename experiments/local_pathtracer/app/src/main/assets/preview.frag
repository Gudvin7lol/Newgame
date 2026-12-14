#version 300 es
precision highp float;
precision highp int;
in vec3 worldPos;
in vec3 worldNormal;
in vec3 albedo;
flat in int kind;
uniform int lampOn;
out vec4 color;
const float PI=3.14159265;
vec3 brdf(vec3 n,vec3 v,vec3 l,vec3 a,float rough){
    vec3 h=normalize(v+l);
    float nl=max(dot(n,l),0.),nv=max(dot(n,v),.001),nh=max(dot(n,h),0.),vh=max(dot(v,h),0.);
    float alpha=rough*rough,a2=alpha*alpha;
    float d=a2/(PI*pow(nh*nh*(a2-1.)+1.,2.));
    float k=pow(rough+1.,2.)*.125;
    float g=nv/(nv*(1.-k)+k)*nl/(nl*(1.-k)+k);
    vec3 f=vec3(.04)+vec3(.96)*pow(1.-vh,5.);
    return ((1.-f)*a/PI+d*g*f/max(4.*nv*nl,.001))*nl;
}
vec3 filmic(vec3 x){return clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.);}
// Conservative analytic occluders for the current catalog scene.
// Window opening and mullions are evaluated at the rear wall plane.
float blockedBox(vec3 p,vec3 d,vec3 lo,vec3 hi){
    vec3 inv=1./mix(d,vec3(1e-6),lessThan(abs(d),vec3(1e-6)));
    vec3 a=(lo-p)*inv,b=(hi-p)*inv;
    vec3 nearT=min(a,b),farT=max(a,b);
    float t0=max(max(nearT.x,nearT.y),nearT.z);
    float t1=min(min(farT.x,farT.y),farT.z);
    return float(t1>=max(t0,.002)&&t0<.998&&t0>.002);
}
float visibility(vec3 p,vec3 n,vec3 target){
    vec3 o=p+n*.004,d=target-o;
    if(target.z<-2.1&&d.z<0.){
        float t=(-2.04-o.z)/d.z;
        if(t>0.&&t<1.){
            vec3 q=o+d*t;
            if(abs(q.x)>.9||q.y<.85||q.y>2.25||abs(q.x)<.025||abs(q.y-1.545)<.025)return 0.;
        }
    }
    float b=blockedBox(o,d,vec3(-1.98,.12,-1.79),vec3(.22,.42,-.89));
    b=max(b,blockedBox(o,d,vec3(-1.98,.42,-1.79),vec3(.22,.85,-1.57)));
    b=max(b,blockedBox(o,d,vec3(1.36,.02,-1.94),vec3(2.36,2.2,-1.34)));
    b=max(b,blockedBox(o,d,vec3(-1.35,.69,-.13),vec3(.05,.75,.67)));
    return 1.-b;
}
void main(){
    vec3 p=worldPos,n=normalize(worldNormal),a=albedo;
    if(!gl_FrontFacing)n=-n;
    if(dot(n,vec3(.65,1.55,1.77)-p)<0.)n=-n;
    if(kind==1){
        float row=floor((p.z+2.0)/.19);
        vec2 uv=vec2((p.x+2.5+mod(row,2.0)*.6)/1.2,(p.z+2.0)/.19);
        float seam=min(min(fract(uv.x),1.-fract(uv.x)),min(fract(uv.y),1.-fract(uv.y)));
        float v=fract(sin(dot(floor(uv),vec2(12.9898,78.233)))*43758.5453);
        a*= (.8+.35*v)*mix(.52,1.,smoothstep(.004,.016,seam));
    }
    vec3 v=normalize(vec3(.65,1.55,1.77)-p);
    float rough=kind==1?.38:kind==3?.88:kind==6?.62:.78;
    vec3 lit=vec3(0.);
    // Four deterministic samples of the window, not a single point light.
    for(int i=0;i<4;i++){
        vec3 delta=vec3(i%2==0?-.45:.45,i<2?1.2:1.9,-2.11)-p;
        float d2=max(dot(delta,delta),.01);vec3 l=delta*inversesqrt(d2);
        lit+=brdf(n,v,l,a,rough)*vec3(6.,7.,8.)*(.63*max(-l.z,0.)/d2)*visibility(p,n,p+delta);
    }
    vec3 delta=vec3(0,2.68,0)-p;
    if(lampOn==1)lit+=brdf(n,v,normalize(delta),a,rough)*vec3(15.,10.,6.)*.48/max(dot(delta,delta),.05)*visibility(p,n,p+delta);
    // Analytic ambient approximation, not traced GI.
    float ao=mix(.58,1.,smoothstep(0.,.32,min(p.y,2.7-p.y)));
    lit+=a*vec3(.24,.23,.22)*ao;
    color=vec4(pow(filmic(lit),vec3(1./2.2)),1.);
}
