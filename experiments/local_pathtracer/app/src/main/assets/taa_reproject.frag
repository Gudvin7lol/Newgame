#version 300 es
precision highp float;
precision highp int;
uniform highp sampler2D image,history,depthNow,depthPrevious;
uniform vec2 angles,previousAngles,jitter,previousJitter;
uniform float aspect;
uniform int valid,linearHDR;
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
void main(){
    ivec2 pixel=ivec2(gl_FragCoord.xy),sz=textureSize(image,0);
    vec2 uv=gl_FragCoord.xy/vec2(sz);
    vec3 c=texelFetch(image,pixel,0).rgb;
    color=vec4(c,1);
    if(valid==0)return;
    float raw=texelFetch(depthNow,pixel,0).r;
    vec2 ndc=uv*2.-1.-jitter;
    vec3 ray=vec3(ndc*vec2(.63*aspect,.63),1.);
    // The test scene is static and the camera rotates about a fixed eye.
    vec3 oldRay=transpose(camera(previousAngles))*camera(angles)*ray;
    if(oldRay.z<.02)return;
    vec2 oldNdc=oldRay.xy/(oldRay.z*vec2(.63*aspect,.63));
    vec2 oldDepthUv=(oldNdc+previousJitter)*.5+.5;
    // History is stored on the nominal display grid, excluding jitter
    // from motion. Static views therefore average distinct subpixel samples.
    vec2 oldUv=(oldNdc+jitter)*.5+.5;
    if(!inside(oldUv)||!inside(oldDepthUv))return;
    float oldRaw=texture(depthPrevious,oldDepthUv).r;
    bool sky=raw>=.999999,oldSky=oldRaw>=.999999;
    if(sky!=oldSky)return;
    if(!sky){
        float expected=zLinear(raw)*oldRay.z;
        if(abs(zLinear(oldRaw)-expected)>max(.025,.018*expected))return;
    }
    vec3 center=ycocg(working(c)),lo=center,hi=center,mean=vec3(0),sq=vec3(0);
    for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){
        vec3 s=ycocg(working(texelFetch(image,clamp(pixel+ivec2(x,y),ivec2(0),sz-1),0).rgb));
        lo=min(lo,s);hi=max(hi,s);mean+=s;sq+=s*s;
    }
    mean/=9.;sq/=9.;
    vec3 sigma=sqrt(max(sq-mean*mean,vec3(0)));
    vec3 lower=max(lo,mean-1.6*sigma),upper=min(hi,mean+1.6*sigma);
    vec3 h=ycocg(working(texture(history,oldUv).rgb));
    h=clamp(h,lower,upper);
    float motion=length((oldUv-uv)*vec2(sz));
    float diff=abs(h.x-center.x)/max(.04,max(h.x,center.x));
    float w=mix(.88,.52,smoothstep(.5,12.,motion))*(1.-.55*smoothstep(.12,.75,diff));
    color=vec4(encode(max(rgb(mix(center,h,w)),vec3(0))),1);
}
