#version 300 es
precision highp float;
precision highp int;
uniform sampler2D image;
uniform vec2 size;
out vec4 color;
#define A_GPU 1
#define A_GLSL 1
#define FSR_EASU_F 1
#include "ffx_a.h"
#include "ffx_fsr1.h"
vec4 gatherChannel(vec2 p,int channel){
 ivec2 dims=textureSize(image,0);
 ivec2 q=ivec2(floor(p*vec2(dims)-.5));
 ivec2 hi=dims-1;
 return vec4(texelFetch(image,clamp(q+ivec2(0,1),ivec2(0),hi),0)[channel],
 texelFetch(image,clamp(q+ivec2(1,1),ivec2(0),hi),0)[channel],
 texelFetch(image,clamp(q+ivec2(1,0),ivec2(0),hi),0)[channel],
 texelFetch(image,clamp(q,ivec2(0),hi),0)[channel]);
}
AF4 FsrEasuRF(AF2 p){return gatherChannel(p,0);}
AF4 FsrEasuGF(AF2 p){return gatherChannel(p,1);}
AF4 FsrEasuBF(AF2 p){return gatherChannel(p,2);}
void main(){
 vec2 d=vec2(textureSize(image,0));
 uvec4 a,b,c,e;
 FsrEasuCon(a,b,c,e,d.x,d.y,d.x,d.y,size.x,size.y);
 vec3 rgb;
 FsrEasuF(rgb,uvec2(gl_FragCoord.xy),a,b,c,e);
 color=vec4(clamp(rgb,0.,1.),1.);
}
