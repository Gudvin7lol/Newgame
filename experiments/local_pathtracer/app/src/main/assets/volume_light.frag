#version 300 es
uniform highp float cameraTanHalf;
uniform highp vec3 cameraEye;
precision highp float;
precision highp int;
uniform highp sampler2D depthMap,shadowAtlas;
uniform vec2 size,angles;
uniform float aspect;
uniform int quality;
uniform vec3 daylight;
out vec4 color;

const float PI=3.14159265;
float linearZ(float d){return .02002002/max(1.002002-(2.*d-1.),1e-6);}
float visibility(vec3 p,vec3 light,int index){
    vec3 d=p-light;
    if(d.z<.02)return 0.;
    vec2 uv=vec2(d.x/3.,d.y/2.)/d.z*.5+.5;
    if(any(lessThan(uv,vec2(.004)))||any(greaterThan(uv,vec2(.996))))return 0.;
    vec2 tile=vec2(float(index%2),float(index/2));
    float receiver=1.002004-.01002004/d.z;
    // Bilinear comparison of four taps, constrained to one atlas tile.
    vec2 texel=uv*1024.-.5,frac=fract(texel);
    ivec2 base=ivec2(floor(texel));
    float sum=0.;
    for(int y=0;y<2;y++)for(int x=0;x<2;x++){
        ivec2 q=clamp(base+ivec2(x,y),ivec2(0),ivec2(1023))+ivec2(tile)*1024;
        float w=(x==0?1.-frac.x:frac.x)*(y==0?1.-frac.y:frac.y);
        sum+=w*step(receiver-.00018,texelFetch(shadowAtlas,q,0).r);
    }
    return sum;
}
float phaseHG(float mu){
    const float g=.42;
    return (1.-g*g)/(4.*PI*pow(max(1.+g*g-2.*g*mu,.01),1.5));
}
void main(){
    vec2 uv=gl_FragCoord.xy/size;
    vec3 f=normalize(vec3(sin(angles.x)*cos(angles.y),sin(angles.y),-cos(angles.x)*cos(angles.y)));
    vec3 r=normalize(cross(f,vec3(0,1,0))),up=cross(r,f);
    vec2 q=(uv*2.-1.)*vec2(aspect,1.);
    vec3 ray=normalize(f+cameraTanHalf*(r*q.x+up*q.y));
    // Camera lies inside room. Stop at opaque depth or the room boundary.
    vec3 safe=sign(ray)*max(abs(ray),vec3(1e-5));
    safe=mix(vec3(1e-5),safe,notEqual(safe,vec3(0)));
    vec3 exitT=max((vec3(-2.5,0,-2.)-cameraEye)/safe,(vec3(2.5,2.7,2.)-cameraEye)/safe);
    float roomExit=min(exitT.x,min(exitT.y,exitT.z));
    float z=linearZ(texture(depthMap,uv).r);
    float endT=max(0.,min(roomExit,z/max(dot(ray,f),.01)));
    int steps=quality==1?8:16;
    float ds=endT/float(steps);
    float sigmaT=quality==1?.013:.035;
    float sigmaS=sigmaT*.90;
    float stepT=exp(-sigmaT*ds);
    float integral=(1.-stepT)/sigmaT;
    float T=1.;
    vec3 L=vec3(0);
    for(int i=0;i<16;i++){
        if(i>=steps)break;
        vec3 p=cameraEye+ray*((float(i)+.5)*ds);
        vec3 incident=vec3(0);
        for(int k=0;k<4;k++){
            vec3 light=vec3(k%2==0?-.45:.45,k<2?1.2:1.9,-2.11);
            vec3 delta=light-p;
            float d2=max(dot(delta,delta),.08);
            vec3 l=normalize(delta);
            float solidAngle=.63*max(-l.z,0.)/d2;
            incident+=daylight*solidAngle*visibility(p,light,k)*phaseHG(dot(ray,l))*exp(-sigmaT*sqrt(d2));
        }
        L+=T*sigmaS*incident*integral;
        T*=stepT;
    }
    color=vec4(max(L,vec3(0)),clamp(T,0.,1.));
}
