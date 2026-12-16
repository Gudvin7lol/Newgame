#version 300 es
uniform highp vec3 cameraEye;
precision highp float;
uniform float yaw,pitch,aspect,dayScale;
uniform highp sampler2DArray reflectionMap;
uniform int reflectionCombinedMode;
uniform int glassMode,reflectionScene,lampOn;
const float PI=3.14159265;

uniform int linearHDR,photoEnvironment;
uniform highp sampler2D environmentMap;
uniform vec2 viewportSize,jitterNdc;
out vec4 color;
float hash(vec2 p){return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453);}
float noise(vec2 p){
    vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+vec2(1,1)),f.x),f.y);
}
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

// Exact unpolarized dielectric Fresnel for air/glass, then sum the
// incoherent internal reflections of a parallel-sided pane.
float interfaceFresnel(float cosI,float eta){
    cosI=clamp(cosI,0.,1.);
    float cosT=sqrt(max(1.-(1.-cosI*cosI)/(eta*eta),0.));
    float rs=(cosI-eta*cosT)/max(cosI+eta*cosT,1e-6);
    float rp=(eta*cosI-cosT)/max(eta*cosI+cosT,1e-6);
    return .5*(rs*rs+rp*rp);
}
vec3 glassRadiance(vec3 outsideLight,vec3 ray){
    if(glassMode==0||ray.z>=-.001)return outsideLight;
    float t=(-2.055-cameraEye.z)/ray.z;
    vec3 p=cameraEye+ray*t;
    // The existing opaque depth test masks the frame and mullions.
    if(abs(p.x)>.89||p.y<.85||p.y>2.25)return outsideLight;
    float c=clamp(-ray.z,0.,1.);
    float F=interfaceFresnel(c,1.52);
    float cosT=sqrt(max(1.-(1.-c*c)/(1.52*1.52),.001));
    vec3 A=exp(-vec3(3.0,.8,1.5)*.004/cosT);
    // Incoherent series for a lossy parallel pane, then for two panes.
    // R + T <= 1 independently in each color channel.
    vec3 denom=max(1.-F*F*A*A,vec3(1e-6));
    vec3 T=(1.-F)*(1.-F)*A/denom;
    vec3 R=vec3(F)+(1.-F)*(1.-F)*F*A*A/denom;
    if(glassMode==2){
        vec3 gap=max(1.-R*R,vec3(1e-6));
        vec3 nextR=R+T*T*R/gap;
        T=T*T/gap;R=nextR;
    }
    vec3 insideLight=reflectionRadiance(p,reflect(ray,vec3(0,0,1)),.035);
    return max(outsideLight*T+insideLight*R,vec3(0));
}
void main(){
    vec3 f=normalize(vec3(sin(yaw)*cos(pitch),sin(pitch),-cos(yaw)*cos(pitch)));
    vec3 r=normalize(cross(f,vec3(0,1,0))),up=cross(r,f);
    vec2 q=(gl_FragCoord.xy/viewportSize*2.-1.-jitterNdc)*vec2(aspect,1.);
    vec3 d=normalize(f+.63*(r*q.x+up*q.y));
    if(photoEnvironment==1){
        vec2 uv=vec2(atan(d.x,d.z)/(2.*3.14159265)+.5,acos(clamp(d.y,-1.,1.))/3.14159265);
        vec3 light=glassRadiance(texture(environmentMap,uv).rgb*dayScale,d);
        vec3 x=light*(2.51*light+.03)/(light*(2.43*light+.59)+.14);
        color=linearHDR==1?vec4(light,1.):vec4(pow(clamp(x,0.,1.),vec3(1./2.2)),1.);
        return;
    }
    // Static analytic sky, not a photographic HDRI or an additional light source.
    float h=max(d.y,0.);
    vec3 sky=mix(vec3(.74,.82,.91),vec3(.27,.53,.83),pow(h,.45));
    vec2 uv=vec2(atan(d.x,-d.z),d.y)*7.;
    float clouds=noise(uv)+.38*noise(uv*2.7)+.15*noise(uv*6.4);
    float mask=smoothstep(.70,1.12,clouds)*smoothstep(-.03,.12,d.y);
    sky=mix(sky,vec3(.93,.95,.97),mask*.68);
    sky=mix(vec3(.74,.79,.80),sky,smoothstep(-.14,.015,d.y));
    // Analytic sky is still an approximation, but now has scene-linear
    // headroom instead of being clipped to display RGB before exposure.
    if(glassMode==0){
        color=linearHDR==1?vec4(dayScale*3.*pow(clamp(sky,0.,1.),vec3(2.2)),1.):vec4(clamp(sky*pow(dayScale,1./2.2),0.,1.),1.);
    }else{
        vec3 light=glassRadiance(dayScale*3.*pow(clamp(sky,0.,1.),vec3(2.2)),d);
        vec3 x=light*(2.51*light+.03)/(light*(2.43*light+.59)+.14);
        color=linearHDR==1?vec4(light,1.):vec4(pow(clamp(x,0.,1.),vec3(1./2.2)),1.);
    }
}
