#version 300 es
precision highp float;
uniform highp sampler2D image,previous;
uniform float dt;
uniform int valid,photographic;
out vec4 color;
void main(){
    // 12x8 center-weighted log-luminance samples. No CPU readback.
    float logSum=0.,weightSum=0.;vec3 grey=vec3(0);float mass=0.;
    float weights[24];float logs[24];
    for(int i=0;i<24;i++){weights[i]=0.;logs[i]=0.;}
    for(int y=0;y<8;y++)for(int x=0;x<12;x++){
        vec2 uv=(vec2(float(x),float(y))+.5)/vec2(12.,8.);
        vec3 rgb=max(texture(image,uv).rgb,vec3(0));
        float l=clamp(dot(rgb,vec3(.2126,.7152,.0722)),.003,32.);
        vec2 d=(uv-.5)*2.;
        float w=1./(1.+2.*dot(d,d));
        float logL=log2(l);
        vec3 relative=rgb/l;
        float neutrality=1.-smoothstep(.15,.55,length(relative-1.));
        float vote=w*neutrality*smoothstep(.02,.16,l)*(1.-smoothstep(1.2,3.8,l));
        grey+=relative*vote;mass+=vote;
        logSum+=w*logL;weightSum+=w;
        if(photographic==1){
            int bin=clamp(int(floor((logL+9.)*(24./14.))),0,23);
            weights[bin]+=w;logs[bin]+=w*logL;
        }
    }
    float target=clamp(.24/exp2(logSum/weightSum),.25,4.);
    if(photographic==1){
        // Weighted log histogram, trimmed by mass rather than by number
        // of pixels. Discard dark extremes and the brightest window pixels.
        float lo=weightSum*.10,hi=weightSum*.85;
        float cumulative=0.,trimLog=0.,trimWeight=0.;
        for(int i=0;i<24;i++){
            float next=cumulative+weights[i];
            float retained=max(0.,min(next,hi)-max(cumulative,lo));
            if(weights[i]>1e-6){
                trimLog+=retained*logs[i]/weights[i];trimWeight+=retained;
            }
            cumulative=next;
        }
        target=clamp(.25/exp2(trimLog/max(trimWeight,1e-6)),.25,4.);
    }
    float prev=valid==1?clamp(texelFetch(previous,ivec2(0),0).r,.25,4.):target;
    // Faster adaptation toward a bright scene than toward a dark one.
    float tau=target<prev?.35:1.1;
    float a=1.-exp(-clamp(dt,.001,.1)/tau);
    // P71: suppress small metering fluctuations without delaying large
    // exposure changes. Operate in stops so the threshold is relative.
    float change=log2(target)-log2(prev);
    if(photographic==1&&valid==1)a*=smoothstep(.025,.12,abs(change));
    vec3 gains=clamp((mass+1.)/(grey+1.),vec3(.88),vec3(1.14));
    color=vec4(exp2(log2(prev)+a*change),mix(vec3(1.),gains,.68));
}
