#version 300 es
precision highp float;
precision highp int;
uniform highp sampler2D image,gatherMap,depthMap,normalMap,guide;
uniform vec2 jitter;
out vec4 color;
float linearZ(float d){return .02002002/max(1.002002-(d*2.-1.),1e-6);}
vec3 decodeDiffuse(float v){
    float q=floor(v*255.+.5);
    return vec3(floor(q/32.)/7.,floor(mod(q,32.)/4.)/7.,mod(q,4.)/3.);
}
void main(){
    ivec2 pixel=ivec2(gl_FragCoord.xy),full=textureSize(image,0);
    vec3 base=texelFetch(image,pixel,0).rgb;
    vec4 g=texelFetch(guide,pixel,0);
    color=vec4(base,1);
    if(g.a<.5/255.)return;
    vec3 baked=g.rgb*g.rgb*4.;
    vec2 uv=gl_FragCoord.xy/vec2(full)-jitter*.5;
    if(any(lessThan(uv,vec2(0)))||any(greaterThanEqual(uv,vec2(1))))return;
    ivec2 ds=textureSize(depthMap,0);
    ivec2 center=clamp(ivec2(uv*vec2(ds)),ivec2(0),ds-1);
    float raw=texelFetch(depthMap,center,0).r;
    if(raw>=.999999)return;
    float z=linearZ(raw);
    vec3 n=normalize(texelFetch(normalMap,center,0).rgb*2.-1.);
    ivec2 hs=textureSize(gatherMap,0);
    vec2 p=uv*vec2(hs)-.5,f=fract(p);
    ivec2 lo=ivec2(floor(p));
    vec4 sum=vec4(0);float total=0.;
    for(int y=0;y<2;y++)for(int x=0;x<2;x++){
        ivec2 q=clamp(lo+ivec2(x,y),ivec2(0),hs-1);
        vec2 st=(vec2(q)+.5)/vec2(hs);
        ivec2 k=clamp(ivec2(st*vec2(ds)),ivec2(0),ds-1);
        float d=texelFetch(depthMap,k,0).r;
        if(d>=.999999)continue;
        float dz=abs(linearZ(d)-z);
        float nd=max(dot(n,normalize(texelFetch(normalMap,k,0).rgb*2.-1.)),0.);
        if(dz>max(.05,.04*z)||nd<.8)continue;
        float spatial=(x==0?1.-f.x:f.x)*(y==0?1.-f.y:f.y);
        float w=spatial*exp(-dz/max(.025,.025*z))*pow(nd,12.);
        vec4 v=texelFetch(gatherMap,q,0);
        sum+=w*vec4(v.rgb*v.a,v.a);total+=w;
    }
    if(sum.a<.001||total<.10)return;
    float confidence=clamp(sum.a/max(total,.12),0.,.35);
    vec3 local=decodeDiffuse(g.a)*sum.rgb/max(sum.a,.001);
    // Replace part of the existing baked diffuse term, not add another
    // full bounce. Limit corrections where screen coverage is uncertain.
    local=min(local,baked*2.+vec3(.12));
    color=vec4(max(base+confidence*(local-baked),vec3(0)),1);
}
