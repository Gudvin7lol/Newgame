#version 300 es
precision highp float;
precision highp int;
uniform highp sampler2D history;
out vec4 color;
void main(){
    if(texelFetch(history,ivec2(gl_FragCoord.xy),0).a<0.)discard;
    color=vec4(0.);
}
