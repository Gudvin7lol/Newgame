#version 300 es
precision highp float;
uniform highp sampler2D image,autoExposure,bloomImage,volumeImage,volumeDepth;
uniform int volumeEnabled;
uniform int autoEnabled,bloomEnabled;
uniform vec2 outputSize;
uniform int spatialAA,linearHDR,photographic;
uniform float exposure;
out vec4 color;
float luma(vec3 x){return dot(x,vec3(.299,.587,.114));}
// P48: a smooth neutral photographic display curve, with explicit
// toe and asymptotic shoulder. No per-channel highlight clipping.
float photographicCurve(float l){
    l=max(l,0.);
    if(l<.08){
        float t=l/.08;
        return l*(.65+.35*t*t*(3.-2.*t));
    }
    const float knee=.50;
    if(l<=knee)return l;
    float d=l-knee;
    return knee+.5*d/(d+.5);
}
vec3 photographicColor(vec3 x){
    const vec3 w=vec3(.2126,.7152,.0722);
    float l=dot(x,w);
    if(l<=1e-7)return vec3(0);
    float mapped=photographicCurve(l);
    vec3 hue=x*(mapped/l);
    float hi=max(hue.r,max(hue.g,hue.b));
    // P71: soft gamut shoulder. Compress only the chromatic excursion
    // near the display limit, retaining luminance and hue direction.
    // The knee is relative to the available headroom, not a fixed RGB cap.
    float headroom=max(1.-mapped,0.);
    float excursion=max(hi-mapped,0.);
    float knee=.80*headroom;
    float tail=headroom-knee;
    float sat=1.;
    if(excursion>knee){
        float excess=excursion-knee;
        float compressed=knee+tail*excess/max(tail+excess,1e-7);
        sat=clamp(compressed/max(excursion,1e-7),0.,1.);
    }
    return clamp(mix(vec3(mapped),hue,sat),0.,1.);
}
// Luminance-based filmic shoulder preserves relative hue in bright materials.
vec3 cameraColor(vec3 rgb,float ev){
    if(linearHDR==0)return rgb;
    vec3 x=max(rgb*ev,vec3(0));
    if(photographic==1){
        vec3 display=photographicColor(x);
        return mix(12.92*display,1.055*pow(display,vec3(1./2.4))-.055,greaterThan(display,vec3(.0031308)));
    }
    float l=dot(x,vec3(.2126,.7152,.0722));
    float mapped=clamp(l*(2.51*l+.03)/(l*(2.43*l+.59)+.14),0.,1.);
    vec3 hue=x*(mapped/max(l,1e-6));
    // Compress out-of-gamut highlights toward neutral rather than channel clip.
    float hi=max(hue.r,max(hue.g,hue.b));
    float sat=hi>1.?clamp((1.-mapped)/max(hi-mapped,1e-6),0.,1.):1.;
    vec3 display=clamp(mix(vec3(mapped),hue,sat),0.,1.);
    return mix(12.92*display,1.055*pow(display,vec3(1./2.4))-.055,greaterThan(display,vec3(.0031308)));
}
float volumeZ(float d){return .02002002/max(1.002002-(2.*d-1.),1e-6);}
vec4 filteredVolume(vec2 uv){
    ivec2 size=textureSize(volumeImage,0);
    vec2 p=uv*vec2(size)-.5,f=fract(p);
    ivec2 base=ivec2(floor(p));
    float z=volumeZ(texture(volumeDepth,uv).r);
    vec4 sum=vec4(0);float total=0.;
    for(int y=0;y<2;y++)for(int x=0;x<2;x++){
        ivec2 q=clamp(base+ivec2(x,y),ivec2(0),size-1);
        float spatial=(x==0?1.-f.x:f.x)*(y==0?1.-f.y:f.y);
        if(spatial<=0.)continue;
        vec2 st=(vec2(q)+.5)/vec2(size);
        float qz=volumeZ(texture(volumeDepth,st).r);
        float w=spatial*exp(-abs(qz-z)/max(.06,.035*z));
        sum+=w*texelFetch(volumeImage,q,0);total+=w;
    }
    // Reject across a depth discontinuity rather than bleeding bright shafts.
    return total>.001?sum/total:vec4(0,0,0,1);
}
vec3 sampleColor(vec2 uv,float ev){
    vec3 rgb=texture(image,uv).rgb;
    if(volumeEnabled==1){vec4 fog=filteredVolume(uv);rgb=rgb*fog.a+fog.rgb;}
    if(bloomEnabled==1)rgb+=texture(bloomImage,uv).rgb*(photographic==1?.035:.065);
    return cameraColor(rgb,ev);
}
void main(){
    vec2 uv=gl_FragCoord.xy/outputSize;
    vec2 px=1./vec2(textureSize(image,0));
    // Exposure is uniform across this pixel's spatial-AA taps.
    float ev=exposure*(autoEnabled==1?texelFetch(autoExposure,ivec2(0),0).r:1.);
    vec3 m=sampleColor(uv,ev);
    if(spatialAA==0){color=vec4(m,1);return;}
    float a=luma(sampleColor(uv-px,ev));
    float b=luma(sampleColor(uv+vec2(px.x,-px.y),ev));
    float c=luma(sampleColor(uv+vec2(-px.x,px.y),ev));
    float d=luma(sampleColor(uv+px,ev));
    float lm=luma(m),lo=min(lm,min(min(a,b),min(c,d))),hi=max(lm,max(max(a,b),max(c,d)));
    if(hi-lo<max(.04,.12*hi)){color=vec4(m,1);return;}
    vec2 dir=vec2(-(a+b-c-d),a+c-b-d);
    float divisor=min(abs(dir.x),abs(dir.y))+max((a+b+c+d)*.015,.008);
    dir=clamp(dir/divisor,vec2(-6),vec2(6))*px;
    vec3 inner=.5*(sampleColor(uv-dir/6.,ev)+sampleColor(uv+dir/6.,ev));
    vec3 outer=.5*inner+.25*(sampleColor(uv-dir*.5,ev)+sampleColor(uv+dir*.5,ev));
    float l=luma(outer);
    color=vec4(l<lo||l>hi?inner:outer,1);
}
