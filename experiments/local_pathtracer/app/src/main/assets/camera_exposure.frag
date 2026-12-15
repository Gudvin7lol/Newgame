#version 300 es
precision highp float;
uniform highp sampler2D image,previous;
uniform float dt;
uniform int valid;
out vec4 color;
void main(){
    // 12x8 center-weighted log-luminance samples. No CPU readback.
    float logSum=0.,weightSum=0.;
    for(int y=0;y<8;y++)for(int x=0;x<12;x++){
        vec2 uv=(vec2(float(x),float(y))+.5)/vec2(12.,8.);
        vec3 rgb=max(texture(image,uv).rgb,vec3(0));
        float l=clamp(dot(rgb,vec3(.2126,.7152,.0722)),.003,32.);
        vec2 d=(uv-.5)*2.;
        float w=1./(1.+2.*dot(d,d));
        logSum+=w*log2(l);weightSum+=w;
    }
    float target=clamp(.24/exp2(logSum/weightSum),.25,4.);
    float prev=valid==1?clamp(texelFetch(previous,ivec2(0),0).r,.25,4.):target;
    // Faster adaptation toward a bright scene than toward a dark one.
    float tau=target<prev?.35:1.1;
    float a=1.-exp(-clamp(dt,.001,.1)/tau);
    color=vec4(exp2(mix(log2(prev),log2(target),a)),0,0,1);
}
