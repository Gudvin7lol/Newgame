#version 300 es
precision highp float;
layout(location=0) in vec3 position;
layout(location=1) in vec3 normal;
layout(location=2) in vec3 baseColor;
layout(location=3) in vec2 finishUV;
layout(location=4) in vec4 finishParams;
layout(location=5) in float rowStagger;
uniform mat4 viewProjection;
uniform mat4 lightVP;
out vec3 worldPos;
out vec3 worldNormal;
out vec3 albedo;
out vec2 surfaceUV;
flat out vec4 surfaceFinish;
flat out float surfaceStagger;
out vec4 lightClip;
void main(){
    gl_Position=viewProjection*vec4(position,1.);
    worldPos=position;worldNormal=normal;albedo=baseColor;
    surfaceUV=finishUV;surfaceFinish=finishParams;surfaceStagger=rowStagger;lightClip=lightVP*vec4(position,1.);
}
