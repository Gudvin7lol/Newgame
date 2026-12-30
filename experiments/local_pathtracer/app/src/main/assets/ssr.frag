#version 300 es
uniform highp float cameraTanHalf;
uniform highp vec3 cameraEye;
precision highp float;
precision highp int;
uniform highp sampler2D image,depthMap,normalMap,responseMap;
uniform highp sampler2DArray reflectionMap;
uniform int reflectionCombinedMode;
uniform int reflectionScene,lampOn,deltaOnly,motionBudget,projectMode;
uniform float dayScale;
uniform vec2 resolveSize;
uniform float yaw,pitch,aspect;
uniform vec2 jitterNdc;
out vec4 color;
const float PI=3.14159265;

// P51: a single box projection per reflection ray. Day/lamp layers
// share the exact same projected direction and texture coordinates.
vec3 probeBoxHit(vec3 p,vec3 r){
    const vec3 lo=vec3(-2.5,0.,-2.),hi=vec3(2.5,2.7,2.);
    vec3 origin=clamp(p,lo+.001,hi-.001);
    vec3 safe=mix(vec3(-1.),vec3(1.),greaterThanEqual(r,vec3(0.)))*max(abs(r),vec3(.00001));
    vec3 wall=mix(lo,hi,greaterThanEqual(r,vec3(0.)));
    vec3 distance=(wall-origin)/safe;
    float t=min(distance.x,min(distance.y,distance.z));
    return clamp(origin+r*max(t,.001),lo,hi);
}
vec3 reflectProbeAt(vec3 hit,float lod,int i){
    vec3 d=normalize(hit-vec3(float(i)*1.5-1.5,1.3,.4));
    vec2 uv=vec2(atan(d.x,d.z)/(2.*PI)+.5,acos(clamp(d.y,-1.,1.))/PI);
    // Combined mip chains retain the original spatial and roughness
    // interpolation. The only approximation is FP16 rounding at bake time.
    if(reflectionCombinedMode>0){
        float layer=float((reflectionCombinedMode-1)*6+reflectionScene*3+i);
        return textureLod(reflectionMap,vec3(uv,layer),lod).rgb;
    }
    float layer=float(reflectionScene*6+i);
    vec3 result=dayScale*textureLod(reflectionMap,vec3(uv,layer),lod).rgb;
    if(lampOn==1)result+=textureLod(reflectionMap,vec3(uv,layer+3.),lod).rgb;
    return result;
}
vec3 reflectionRadiance(vec3 p,vec3 r,float rough){
    float cell=clamp((p.x+1.5)/1.5,0.,2.);
    int i=min(int(floor(cell)),1);
    float blend=cell-float(i);
    vec3 hit=probeBoxHit(p,r);
    float lod=clamp(rough,0.,1.)*4.;
    // Exactly zero-weight probes need no texture lookup.
    if(blend<=0.)return reflectProbeAt(hit,lod,i);
    if(blend>=1.)return reflectProbeAt(hit,lod,i+1);
    return mix(reflectProbeAt(hit,lod,i),reflectProbeAt(hit,lod,i+1),blend);
}

vec3 octDecode(vec2 v){
    vec2 f=v*2.-1.;
    vec3 n=vec3(f,1.-abs(f.x)-abs(f.y));
    if(n.z<0.)n.xy=(1.-abs(f.yx))*mix(vec2(-1),vec2(1),greaterThanEqual(f,vec2(0)));
    return normalize(n);
}
float linearDepth(float d){return .02002002/max(1.002002-(d*2.-1.),.000001);}
vec2 project(vec3 p){
    return (p.xy/(max(p.z,.001)*vec2(cameraTanHalf*aspect,cameraTanHalf))+jitterNdc)*.5+.5;
}
bool inside(vec2 uv){return all(greaterThan(uv,vec2(.005)))&&all(lessThan(uv,vec2(.995)));}
void main(){
    ivec2 size=textureSize(image,0);
    ivec2 pixel=clamp(ivec2(gl_FragCoord.xy/resolveSize*vec2(size)),ivec2(0),size-1);
    // P65: the half-resolution pass writes only a signed correction.
    // Its composite reads the original HDR image separately.
    vec3 base=vec3(0);
    if(deltaOnly==0)base=texelFetch(image,pixel,0).rgb;
    color=deltaOnly==1?vec4(0):vec4(base,1);
    vec4 mat=texelFetch(normalMap,pixel,0);
    if(mat.a<.5)return;
    float rough=mat.b;
    // The existing confidence curve reaches exactly zero at .65.
    // Keep baked reflections; skip only the invisible SSR correction.
    float roughConfidence=1.-smoothstep(.38,.65,rough);
    if(roughConfidence<=0.)return;
    vec3 response=texelFetch(responseMap,pixel,0).rgb;
    if(max(response.r,max(response.g,response.b))<.007)return;
    vec2 uv=(vec2(pixel)+.5)/vec2(size);
    float rawDepth=texelFetch(depthMap,pixel,0).r;
    if(rawDepth>=.999999)return;
    float z=linearDepth(rawDepth);
    vec3 f=normalize(vec3(sin(yaw)*cos(pitch),sin(pitch),-cos(yaw)*cos(pitch)));
    vec3 right=normalize(cross(f,vec3(0,1,0))),up=cross(right,f);
    vec2 ndc=uv*2.-1.-jitterNdc;
    vec3 p=z*vec3(ndc.x*cameraTanHalf*aspect,ndc.y*cameraTanHalf,1.);
    vec3 world=cameraEye+right*p.x+up*p.y+f*p.z;
    vec3 n=octDecode(mat.xy);
    vec3 nc=vec3(dot(n,right),dot(n,up),dot(n,f));
    vec3 d=reflect(normalize(p),nc);
    if(dot(d,nc)<.01)return;
    vec3 origin=p+nc*.025;
    float prev=.035;
    bool front=false;
    // Same maximum distance, fewer coarse samples during motion.
    int steps=motionBudget==1?12:24;
    for(int i=0;i<24;i++){
        if(i>=steps)break;
        float s=float(i)*23./float(steps-1);
        float t=.055+.035*s+.0045*s*s;
        vec3 q=origin+d*t;
        if(q.z<.035)break;
        vec2 hit=project(q);
        if(!inside(hit))break;
        float raw=texture(depthMap,hit).r;
        if(raw>=.999999){front=true;prev=t;continue;}
        float diff=q.z-linearDepth(raw);
        if(diff<0.){front=true;prev=t;continue;}
        if(!front){prev=t;continue;}
        float lo=prev,hi=t;
        for(int k=0;k<5;k++){
            if(motionBudget==1&&k>=3)break;
            float mid=(lo+hi)*.5;
            vec3 m=origin+d*mid;
            float depth=linearDepth(texture(depthMap,project(m)).r);
            if(m.z>depth)hi=mid;else lo=mid;
        }
        vec3 qh=origin+d*hi;
        hit=project(qh);
        float hitDepth=linearDepth(texture(depthMap,hit).r);
        float error=qh.z-hitDepth;
        float separation=length((hit-uv)*vec2(textureSize(image,0)));
        if(error>=-.001&&error<.045+.015*hitDepth&&separation>3.){
            vec2 edge=min(hit,1.-hit);
            float confidence=smoothstep(.008,.09,min(edge.x,edge.y))*roughConfidence*(1.-smoothstep(2.,3.2,hi));
            // No environment or HDR blur samples when the contribution is zero.
            if(confidence<=0.)break;
            vec3 rayWorld=right*d.x+up*d.y+f*d.z;
            // Measured apartments have no demo-room baked probes. Match the
            // base ambient specular term exactly instead of sampling them.
            vec3 probe=projectMode==1?vec3(.22*dayScale):reflectionRadiance(world,rayWorld,rough);
            // Existing HDR color includes the probe contribution. Replace only
            // that contribution when a reliable screen-space intersection exists.
            vec2 px=1./vec2(textureSize(image,0));
            float blur=rough*rough*3.;
            vec3 sampleLight=texture(image,hit).rgb*.5;
            sampleLight+=.125*(texture(image,hit+vec2(px.x*blur,0)).rgb+texture(image,hit-vec2(px.x*blur,0)).rgb+texture(image,hit+vec2(0,px.y*blur)).rgb+texture(image,hit-vec2(0,px.y*blur)).rgb);
            vec3 correction=response*(sampleLight-probe)*confidence;
            color=deltaOnly==1?vec4(correction,1):vec4(max(base+correction,vec3(0)),1);
        }
        break;
    }
}
