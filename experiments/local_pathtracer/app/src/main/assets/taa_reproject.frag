#version 300 es
uniform highp float cameraTanHalf;
precision highp float;
precision highp int;
uniform highp sampler2D image,history,depthNow,depthPrevious;
uniform vec2 angles,previousAngles,jitter,previousJitter;
uniform vec3 cameraEye,previousEye;
uniform float aspect;
uniform int valid,linearHDR,advanced;
out vec4 color;
float zLinear(float z){return .02002002/max(1.002002-(2.*z-1.),1e-6);}
mat3 camera(vec2 a){
    vec3 f=normalize(vec3(sin(a.x)*cos(a.y),sin(a.y),-cos(a.x)*cos(a.y)));
    vec3 r=normalize(cross(f,vec3(0,1,0)));
    return mat3(r,cross(r,f),f);
}
vec3 working(vec3 rgb){
    return linearHDR==1?max(rgb,vec3(0)):pow(max(rgb,vec3(0)),vec3(2.2));
}
vec3 encode(vec3 rgb){return linearHDR==1?rgb:pow(max(rgb,vec3(0)),vec3(1./2.2));}
vec3 ycocg(vec3 c){return vec3(dot(c,vec3(.25,.5,.25)),.5*(c.r-c.b),.25*(-c.r+2.*c.g-c.b));}
vec3 rgb(vec3 c){return vec3(c.x+c.y-c.z,c.x+c.z,c.x-c.y-c.z);}
bool inside(vec2 uv){return all(greaterThan(uv,vec2(0)))&&all(lessThan(uv,vec2(1)));}
// Validate each history tap against the previous frame depth. The depth
// attachment lives on its own jittered grid, unlike the nominal history.
bool matchDepth(float raw,bool sky,float expected,float tolerance){
    if((raw>=.999999)!=sky)return false;
    return sky||abs(zLinear(raw)-expected)<=tolerance;
}
vec3 clipHistory(vec3 h,vec3 anchor,vec3 lo,vec3 hi){
    vec3 d=h-anchor;
    vec3 limit=mix(anchor-lo,hi-anchor,greaterThanEqual(d,vec3(0)));
    vec3 t=limit/max(abs(d),vec3(1e-6));
    // A component that is already equal to the anchor must not reduce k.
    t=mix(t,vec3(1.),lessThan(abs(d),vec3(1e-6)));
    float k=clamp(min(t.x,min(t.y,t.z)),0.,1.);
    return anchor+k*d;
}
void main(){
    ivec2 pixel=ivec2(gl_FragCoord.xy),sz=textureSize(image,0);
    vec2 uv=gl_FragCoord.xy/vec2(sz);
    vec3 c=texelFetch(image,pixel,0).rgb;
    color=vec4(c,1);
    if(valid==0)return;
    float raw=texelFetch(depthNow,pixel,0).r;
    vec2 ndc=uv*2.-1.-jitter;
    vec3 ray=vec3(ndc*vec2(cameraTanHalf*aspect,cameraTanHalf),1.);
    // Reproject finite geometry through world space; the sky remains at infinity.
    bool sky=raw>=.999999;
    mat3 oldCamera=transpose(camera(previousAngles));
    vec3 worldRay=camera(angles)*ray;
    vec3 oldRay=oldCamera*worldRay;
    vec3 oldPoint=sky?oldRay:oldCamera*(worldRay*zLinear(raw)+cameraEye-previousEye);
    if(oldPoint.z<.02)return;
    vec2 oldNdc=oldPoint.xy/(oldPoint.z*vec2(cameraTanHalf*aspect,cameraTanHalf));
    vec2 oldDepthUv=(oldNdc+previousJitter)*.5+.5;
    // History is stored on the nominal display grid, excluding jitter
    // from motion. Static views therefore average distinct subpixel samples.
    vec2 oldUv=(oldNdc+jitter)*.5+.5;
    if(!inside(oldUv)||!inside(oldDepthUv))return;
    float expected=oldPoint.z;
    float tolerance=max(.025,.018*expected);
    float coverage=1.;
    vec3 historyValue;
    if(advanced==0){
        float oldRaw=texture(depthPrevious,oldDepthUv).r;
        if(!matchDepth(oldRaw,sky,expected,tolerance))return;
        historyValue=working(texture(history,oldUv).rgb);
    }else{
        vec2 pos=oldUv*vec2(sz)-.5,f=fract(pos);
        ivec2 base=ivec2(floor(pos));
        vec3 sum=vec3(0);coverage=0.;
        vec2 depthOffset=(previousJitter-jitter)*.5;
        for(int y=0;y<2;y++)for(int x=0;x<2;x++){
            ivec2 q=base+ivec2(x,y);
            if(any(lessThan(q,ivec2(0)))||any(greaterThanEqual(q,sz)))continue;
            float w=(x==0?1.-f.x:f.x)*(y==0?1.-f.y:f.y);
            if(w<=0.)continue;
            vec2 depUv=(vec2(q)+.5)/vec2(sz)+depthOffset;
            if(!inside(depUv))continue;
            float dep=texture(depthPrevious,depUv).r;
            if(!matchDepth(dep,sky,expected,tolerance))continue;
            sum+=working(texelFetch(history,q,0).rgb)*w;
            coverage+=w;
        }
        if(coverage<.20)return;
        historyValue=sum/coverage;
    }
    vec3 center=ycocg(working(c)),lo=center,hi=center,mean=center,sq=center*center;
    float count=1.,currentZ=zLinear(raw);
    for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){
        if(x==0&&y==0)continue;
        ivec2 q=clamp(pixel+ivec2(x,y),ivec2(0),sz-1);
        if(advanced==1){
            float d=texelFetch(depthNow,q,0).r;
            if(!matchDepth(d,sky,currentZ,max(.035,.035*currentZ)))continue;
        }
        vec3 s=ycocg(working(texelFetch(image,q,0).rgb));
        lo=min(lo,s);hi=max(hi,s);mean+=s;sq+=s*s;count+=1.;
    }
    mean/=max(count,1.);sq/=max(count,1.);
    vec3 sigma=sqrt(max(sq-mean*mean,vec3(0)));
    vec3 lower=max(lo,mean-1.6*sigma),upper=min(hi,mean+1.6*sigma);
    vec3 h=ycocg(historyValue);
    float preclip=abs(h.x-center.x)/max(.04,max(h.x,center.x));
    // P69: equal-luminance surfaces can still differ strongly in colour.
    // Measure chroma before clipping conceals the stale history.
    float chroma=length(h.yz-center.yz)/max(.08,max(h.x,center.x));
    if(advanced==1)h=clipHistory(h,clamp(center,lower,upper),lower,upper);
    else h=clamp(h,lower,upper);
    float motion=length((oldUv-uv)*vec2(sz));
    float diff=abs(h.x-center.x)/max(.04,max(h.x,center.x));
    float w=mix(.88,.52,smoothstep(.5,12.,motion))*(1.-.55*smoothstep(.12,.75,diff));
    if(advanced==1){
        // Reduce history on disocclusion and genuine radiance changes
        // before clamping can hide the difference. Preserve static detail.
        float reactive=max(preclip,diff);
        // Keep static subpixel convergence; increase chroma rejection
        // progressively as camera motion makes stale colour more likely.
        reactive=max(reactive,chroma*smoothstep(.35,4.,motion));
        w=mix(.92,.45,smoothstep(.35,10.,motion));
        w*=smoothstep(.20,.95,coverage)*(1.-.75*smoothstep(.10,.65,reactive));
        if(count<3.)w*=.65;
    }
    color=vec4(encode(max(rgb(mix(center,h,w)),vec3(0))),1);
}
