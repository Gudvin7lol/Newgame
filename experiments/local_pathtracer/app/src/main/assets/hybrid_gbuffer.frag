#version 300 es
uniform highp vec3 cameraEye;
precision highp float;
precision highp int;
in vec3 worldPos;
in vec3 worldNormal;
in vec3 albedo;
flat in int kind;
flat in int materialKind;
layout(location=0) out vec4 cachedDepth;
layout(location=1) out vec4 cachedNormal;
layout(location=2) out vec4 cachedGeometric;
layout(location=3) out vec4 cachedAlbedo;
void main(){
    vec3 ray=worldPos-cameraEye;
    float t=length(ray);
    vec3 d=ray/max(t,1e-8);
    vec3 g=normalize(cross(dFdx(worldPos),dFdy(worldPos)));
    if(dot(g,d)>0.)g=-g;
    vec3 n=normalize(worldNormal);
    if(dot(n,g)<0.)n=-n;
    if(dot(n,d)>=0.||dot(n,g)<.25)n=g;
    float coarse=floor(t*128.)/128.;
    int m=materialKind>0?materialKind%10:kind;
    int id=kind==9&&m==6?11:kind;
    // P77: material ID in the unused depth channel for edge classification.
    cachedDepth=vec4(coarse,t-coarse,float(id),float(m));
    cachedNormal=vec4(n,0.);
    cachedGeometric=vec4(g,0.);
    cachedAlbedo=vec4(albedo,float(m));
}
