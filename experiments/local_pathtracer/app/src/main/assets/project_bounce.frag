#version 300 es
precision highp float;
in vec3 worldPos,worldNormal,albedo;
in vec4 lightClip;
flat in float metallic;
in vec2 modelUV;
flat in float baseLayer;
uniform highp sampler2DArray baseColorMaps;
uniform int baseColorEnabled;
uniform vec3 eye;
uniform highp sampler2D shadowMap;
uniform int shadowEnabled;
layout(location=0) out vec4 bounceGuide;
vec2 octEncode(vec3 n){
    n/=max(abs(n.x)+abs(n.y)+abs(n.z),1e-6);
    vec2 p=n.xy;
    if(n.z<0.)p=(1.-abs(p.yx))*mix(vec2(-1.),vec2(1.),step(vec2(0.),p));
    return p*.5+.5;
}
void main(){
    vec3 n=normalize(worldNormal);
    if(dot(n,eye-worldPos)<0.)n=-n;
    vec3 l=normalize(vec3(-.6,1.,.4));
    float vis=1.;
    if(shadowEnabled!=0){
        vec3 q=lightClip.xyz/lightClip.w*.5+.5;
        if(all(greaterThanEqual(q,vec3(0.)))&&all(lessThanEqual(q,vec3(1.))))
            vis=step(q.z-max(.0004,.0018*(1.-max(dot(n,l),0.))),texture(shadowMap,q.xy).r);
    }
    // Linear outgoing diffuse radiance; encode one bounce only, never feedback.
    vec3 base=albedo;
    if(baseColorEnabled!=0&&baseLayer>=0.)base*=texture(baseColorMaps,vec3(modelUV,baseLayer)).rgb;
    vec3 radiance=clamp(base*(1.-metallic)*(.14+.76*max(dot(n,l),0.)*vis),0.,1.);
    vec2 code=floor(octEncode(n)*15.+.5);
    bounceGuide=vec4(radiance,(code.x+16.*code.y)/255.);
}
