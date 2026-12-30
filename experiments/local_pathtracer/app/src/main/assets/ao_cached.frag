#version 300 es
uniform highp float cameraTanHalf;
uniform highp vec3 cameraEye;
precision highp float;
precision highp int;
uniform highp sampler2D aoDepthMap,geometryMap;
uniform vec2 viewportSize;
uniform float yaw,pitch,aspect;
const float PI=3.14159265;
out vec4 color;
float aoPrimitive(float theta,float gamma){
    float st=sin(theta);
    return .5*cos(gamma)*st*st+sin(gamma)*(.5*theta-.25*sin(2.*theta));
}
float aoArc(float horizon,float gamma){
    float lo=max(0.,gamma-PI*.5);
    float hi=min(horizon,min(PI,gamma+PI*.5));
    return hi>lo?max(aoPrimitive(hi,gamma)-aoPrimitive(lo,gamma),0.):0.;
}
float horizonAO(vec3 p,vec3 n){
    vec3 eye=cameraEye;
    const float radius=.65;
    vec3 f=normalize(vec3(sin(yaw)*cos(pitch),sin(pitch),-cos(yaw)*cos(pitch)));
    vec3 right=normalize(cross(f,vec3(0,1,0))),up=cross(right,f);
    vec3 V=normalize(eye-p);
    float z=dot(p-eye,f);
    if(z<.04)return 1.;
    vec2 uv=gl_FragCoord.xy/viewportSize;
    ivec2 size=textureSize(aoDepthMap,0);
    vec2 sizeF=vec2(size);
    float visible=0.,full=0.;
    // P67: four stable azimuths, two sides, an extra near-contact tap.
    // Nearest actual depth texel is reconstructed at its own center.
    for(int i=0;i<4;i++){
        float angle=(float(i)+.5)*PI*.25;
        vec2 axis=vec2(cos(angle),sin(angle));
        vec3 T=right*axis.x+up*axis.y;
        T-=V*dot(T,V);
        float t2=dot(T,T);
        if(t2<1e-8)continue;
        T*=inversesqrt(t2);
        float nv=dot(n,V),nt=dot(n,T);
        float weight=length(vec2(nv,nt));
        if(weight<.001)continue;
        float gamma=atan(nt,max(nv,0.00001));
        float horizons[2];
        for(int side=0;side<2;side++){
            float signSide=side==0?-1.:1.;
            float maxCos=-1.;
            ivec2 lastPix=ivec2(-1);
            for(int j=0;j<4;j++){
                float s=float(j)/3.;
                float stepM=j==0?.045:.055+radius*.80*s*s;
                vec2 q=uv+signSide*axis*stepM/(max(z,.1)*(2.*cameraTanHalf*vec2(aspect,1.)));
                if(any(lessThanEqual(q,vec2(0)))||any(greaterThanEqual(q,vec2(1))))continue;
                ivec2 pix=clamp(ivec2(q*sizeF),ivec2(0),size-1);
                // Quantized taps can collapse at distance. Keep unique
                // depth samples rather than fetching the same texel twice.
                if(all(equal(pix,lastPix)))continue;
                lastPix=pix;
                float dep=texelFetch(aoDepthMap,pix,0).r;
                if(dep>=.999999)continue;
                float qz=.02002002/max(1.002002-(dep*2.-1.),.000001);
                vec2 ndc=(vec2(pix)+.5)/sizeF*2.-1.;
                vec3 hit=eye+qz*(f+cameraTanHalf*(right*ndc.x*aspect+up*ndc.y));
                vec3 delta=hit-p;
                float dist2=dot(delta,delta);
                if(dist2<.025*.025||dist2>=radius*radius)continue;
                float dist=sqrt(dist2);
                vec3 d=delta/dist;
                // Reject samples tangent to or below the receiving surface.
                float facing=dot(n,d);
                if(facing<=.04)continue;
                float normalWeight=smoothstep(.04,.18,facing);
                float fade=(1.-smoothstep(.22,radius,dist))*normalWeight;
                // A finite-distance occluder only partially raises the horizon.
                float c=mix(-1.,clamp(dot(V,d),-1.,1.),fade);
                maxCos=max(maxCos,c);
            }
            horizons[side]=acos(clamp(maxCos,-1.,1.));
        }
        visible+=weight*(aoArc(horizons[0],-gamma)+aoArc(horizons[1],gamma));
        full+=weight*(aoArc(PI,-gamma)+aoArc(PI,gamma));
    }
    return clamp(visible/max(full,.0001),.18,1.);
}

void main(){
    ivec2 pixel=ivec2(gl_FragCoord.xy);
    float raw=texelFetch(aoDepthMap,pixel,0).r;
    vec3 enc=texelFetch(geometryMap,pixel,0).rgb;
    if(raw>=.999999){color=vec4(.5,.5,.5,1);return;}
    vec3 f=normalize(vec3(sin(yaw)*cos(pitch),sin(pitch),-cos(yaw)*cos(pitch)));
    vec3 right=normalize(cross(f,vec3(0,1,0))),up=cross(right,f);
    float z=.02002002/max(1.002002-(raw*2.-1.),.000001);
    vec2 ndc=gl_FragCoord.xy/viewportSize*2.-1.;
    vec3 p=cameraEye+z*(f+cameraTanHalf*(right*ndc.x*aspect+up*ndc.y));
    vec3 n=normalize(enc*2.-1.);
    color=vec4(enc,horizonAO(p,n));
}
