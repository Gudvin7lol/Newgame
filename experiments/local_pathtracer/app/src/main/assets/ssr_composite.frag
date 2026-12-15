#version 300 es
precision highp float;
precision highp int;
uniform highp sampler2D image,deltaImage,depthMap,normalMap;
out vec4 color;
float linearDepth(float d){return .02002002/max(1.002002-(d*2.-1.),.000001);}
vec3 octDecode(vec2 v){
    vec2 f=v*2.-1.;
    vec3 n=vec3(f,1.-abs(f.x)-abs(f.y));
    if(n.z<0.)n.xy=(1.-abs(f.yx))*mix(vec2(-1),vec2(1),greaterThanEqual(f,vec2(0)));
    return normalize(n);
}
void main(){
    ivec2 pixel=ivec2(gl_FragCoord.xy),full=textureSize(image,0),halfSize=textureSize(deltaImage,0);
    vec3 base=texelFetch(image,pixel,0).rgb;
    color=vec4(base,1);
    vec4 mat=texelFetch(normalMap,pixel,0);
    if(mat.a<.5)return;
    float z=linearDepth(texelFetch(depthMap,pixel,0).r);
    vec3 n=octDecode(mat.xy);
    vec2 uv=gl_FragCoord.xy/vec2(full),p=uv*vec2(halfSize)-.5,f=fract(p);
    ivec2 lo=ivec2(floor(p));
    vec3 sum=vec3(0);float total=0.;
    for(int y=0;y<2;y++)for(int x=0;x<2;x++){
        ivec2 q=clamp(lo+ivec2(x,y),ivec2(0),halfSize-1);
        // Same representative full-res texel as the ray pass.
        ivec2 src=clamp(ivec2((vec2(q)+.5)/vec2(halfSize)*vec2(full)),ivec2(0),full-1);
        vec4 m=texelFetch(normalMap,src,0);
        if(m.a<.5)continue;
        float qz=linearDepth(texelFetch(depthMap,src,0).r);
        float dz=abs(qz-z);
        float nd=max(dot(n,octDecode(m.xy)),0.);
        float dr=abs(mat.b-m.b);
        if(dz>max(.04,.035*z)||nd<.8||dr>.15)continue;
        float spatial=(x==0?1.-f.x:f.x)*(y==0?1.-f.y:f.y);
        float w=spatial*exp(-dz/max(.015,.012*z))*pow(nd,16.)*exp(-dr*12.);
        sum+=w*texelFetch(deltaImage,q,0).rgb;
        total+=w;
    }
    // Fade unreliable reconstruction instead of borrowing another surface.
    color=vec4(max(base+sum/max(total,.12),vec3(0)),1);
}
