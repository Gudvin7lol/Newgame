#version 300 es
precision highp float;
layout(location=0) in vec3 position;
layout(location=1) in vec3 normal;
layout(location=2) in vec3 baseColor;
layout(location=4) in vec4 finishParams;
uniform mat4 viewProjection,lightVP;
out vec3 worldPos,worldNormal,albedo;
out vec4 lightClip;
flat out float metallic;
void main(){
    gl_Position=viewProjection*vec4(position,1.);
    worldPos=position;worldNormal=normal;albedo=baseColor;
    lightClip=lightVP*vec4(position,1.);
    metallic=finishParams.x<-.5?clamp(finishParams.z,0.,1.):0.;
}
