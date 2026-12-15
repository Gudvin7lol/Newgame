#version 300 es
precision highp float;
precision highp int;
uniform sampler2D image;
uniform float sharpness;
out vec4 color;
#define A_GPU 1
#define A_GLSL 1
#define FSR_RCAS_F 1
#include "ffx_a.h"
#include "ffx_fsr1.h"
AF4 FsrRcasLoadF(ASU2 p){return texelFetch(image,clamp(p,ivec2(0),textureSize(image,0)-1),0);}
void FsrRcasInputF(inout AF1 r,inout AF1 g,inout AF1 b){}
void main(){
 uvec4 con; FsrRcasCon(con,sharpness);
 vec3 rgb; FsrRcasF(rgb.r,rgb.g,rgb.b,uvec2(gl_FragCoord.xy),con);
 color=vec4(clamp(rgb,0.,1.),1.);
}
