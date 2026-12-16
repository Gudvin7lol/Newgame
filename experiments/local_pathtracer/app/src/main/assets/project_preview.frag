#version 300 es
precision highp float;
in vec3 worldPos;
in vec3 worldNormal;
in vec3 albedo;
uniform vec3 eye;
uniform sampler2D shadowMap;
uniform int shadowEnabled;
uniform highp sampler2D sceneDepth;
uniform int aoEnabled;
uniform mat4 inverseVP,viewProjection;
uniform vec2 viewportSize;
in vec2 surfaceUV;
flat in vec4 surfaceFinish;
flat in float surfaceStagger;
in vec4 lightClip;
out vec4 color;
const float PI=3.14159265;
// Same GGX/Schlick base BRDF as P51; no demo-room probes.
vec3 brdf(vec3 n,vec3 v,vec3 l,vec3 a,float rough,float metal){
    vec3 h=normalize(v+l);
    float nl=max(dot(n,l),0.),nv=max(dot(n,v),.001),nh=max(dot(n,h),0.),vh=max(dot(v,h),0.);
    float alpha=rough*rough,a2=alpha*alpha;
    float d=a2/(PI*pow(nh*nh*(a2-1.)+1.,2.));
    float k=pow(rough+1.,2.)*.125;
    float g=nv/(nv*(1.-k)+k)*nl/(nl*(1.-k)+k);
    vec3 f0=mix(vec3(.04),a,metal);
    vec3 f=f0+(1.-f0)*pow(1.-vh,5.);
    return ((1.-f)*a*(1.-metal)/PI+d*g*f/max(4.*nv*nl,.001))*nl;
}
float visibility(vec3 n,vec3 l){
    if(shadowEnabled==0)return 1.;
    vec3 q=lightClip.xyz/lightClip.w*.5+.5;
    if(any(lessThan(q,vec3(0.)))||any(greaterThan(q,vec3(1.))))return 1.;
    vec2 stepUV=1./vec2(textureSize(shadowMap,0));
    float bias=max(.0004,.0018*(1.-max(dot(n,l),0.)));
    float sum=0.;
    for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){
        float z=texture(shadowMap,q.xy+vec2(float(x),float(y))*stepUV).r;
        sum+=step(q.z-bias,z);
    }
    return sum/9.;
}
// World-space reconstruction from half-resolution depth, not demo camera constants.
float contactAO(vec3 p,vec3 n){
    if(aoEnabled==0)return 1.;
    vec4 clip=viewProjection*vec4(p,1.);
    if(clip.w<=0.)return 1.;
    vec2 uv=gl_FragCoord.xy/viewportSize;
    vec2 texel=1./vec2(textureSize(sceneDepth,0));
    // 12 cm near-contact and 35 cm broader occlusion. Fixed, stable directions.
    float occ=0.;
    const vec2 directions[4]=vec2[4](vec2(1.,0.),vec2(.707,.707),vec2(0.,1.),vec2(-.707,.707));
    for(int i=0;i<8;i++){
        vec2 dir=directions[i%4]*(i<4?1.:-1.);
        float radius=(i%2==0?.12:.35);
        // Use the known 48 degree vertical field of view, independent of view rotation.
        float pixels=radius*viewportSize.y/(.890457*clip.w);
        vec2 q=uv+dir*max(vec2(pixels)/viewportSize,texel);
        if(any(lessThanEqual(q,vec2(0.)))||any(greaterThanEqual(q,vec2(1.))))continue;
        float z=texture(sceneDepth,q).r;
        if(z>=.999999)continue;
        vec4 h=inverseVP*vec4(q*2.-1.,z*2.-1.,1.);
        if(abs(h.w)<1e-6)continue;
        vec3 delta=h.xyz/h.w-p;
        float dist=length(delta);
        if(dist<.012||dist>.48)continue;
        float horizon=max(dot(n,delta/dist)-.08,0.);
        occ+=horizon*(1.-smoothstep(.06,.48,dist));
    }
    return clamp(1.-occ*.27,.42,1.);
}
float hashCell(vec2 p){return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453);}
vec3 floorColor(vec3 a,out float rough,out float relief){
    rough=.68;relief=0.;
    if(surfaceFinish.x<.5)return a;
    vec2 size=max(surfaceFinish.yz,vec2(.005));
    vec2 uv=surfaceUV/size;
    uv.x-=floor(uv.y)*surfaceStagger;
    vec2 cell=floor(uv);
    vec2 local=fract(uv);
    vec2 edge=min(local,1.-local)*size;
    vec2 width=max(fwidth(surfaceUV),vec2(.0001));
    float grout=surfaceFinish.w*.5;
    vec2 line=vec2(1.)-smoothstep(vec2(grout)-width,vec2(grout)+width,edge);
    float seam=max(line.x,line.y);
    float variation=.92+.16*hashCell(cell);
    bool tile=surfaceFinish.x<1.5;
    rough=tile?.46:.57;
    // Filter the fine wood grain by its screen footprint to avoid moire.
    if(!tile){
        float phase=surfaceUV.y*1450.+sin(surfaceUV.x*12.+hashCell(cell)*6.28)*1.8;
        float fade=1.-smoothstep(.7,3.14159,fwidth(phase));
        variation*=1.+.045*sin(phase)*fade;
    }
    relief=-seam*(tile?.00065:.00025);
    rough=mix(rough,.88,seam);
    return mix(a*variation,a*(tile?.60:.48),seam);
}
void main(){
    vec3 n=normalize(worldNormal),v=normalize(eye-worldPos);
    if(dot(n,v)<0.)n=-n;
    vec3 light=normalize(vec3(-.6,1.,.4));
    float rough,relief;
    vec3 a=floorColor(clamp(albedo,0.,1.),rough,relief);
    vec3 geom=n;
    // Derivative-based bump mapping in world space; no additional geometry.
    vec3 dx=dFdx(worldPos),dy=dFdy(worldPos);
    vec3 r1=cross(dy,n),r2=cross(n,dx);
    float det=dot(dx,r1);
    if(abs(det)>1e-9){
        vec3 grad=sign(det)*(dFdx(relief)*r1+dFdy(relief)*r2);
        n=normalize(abs(det)*n-grad);
    }
    float vis=visibility(geom,light);
    float ao=contactAO(worldPos,geom);
    vec3 lit=a*mix(.18,.37,n.y*.5+.5)*ao+2.4*vis*brdf(n,v,light,a,rough,0.);
    vec3 mapped=clamp((lit*(2.51*lit+.03))/(lit*(2.43*lit+.59)+.14),0.,1.);
    color=vec4(pow(mapped,vec3(1./2.2)),1.);
}
