#version 300 es
precision highp float;
layout(location=0) in vec3 position;
layout(location=1) in vec3 normal;
layout(location=2) in vec3 baseColor;
uniform mat4 viewProjection;
out vec3 worldPos;
out vec3 worldNormal;
out vec3 albedo;
void main(){
    gl_Position=viewProjection*vec4(position,1.);
    worldPos=position;worldNormal=normal;albedo=baseColor;
}
