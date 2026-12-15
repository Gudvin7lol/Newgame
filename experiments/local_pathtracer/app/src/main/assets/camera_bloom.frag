#version 300 es
precision highp float;
uniform highp sampler2D image,autoExposure;
uniform vec2 size;
uniform int passIndex,autoEnabled;
uniform float evBias;
out vec4 color;
vec3 bright(vec2 uv,float ev){
    vec3 c=max(texture(image,uv).rgb,vec3(0));
    float l=dot(c,vec3(.2126,.7152,.0722))*ev;
    // Soft knee around the exposed highlight threshold, no per-channel clipping.
    float knee=.5;
    float soft=clamp(l-1.+knee,0.,2.*knee);
    soft=soft*soft/(4.*knee);
    float amount=max(l-1.,soft)/max(l,.0001);
    return min(c*amount,vec3(32.));
}
void main(){
    vec2 uv=gl_FragCoord.xy/size;
    if(passIndex==0){
        float ev=evBias*(autoEnabled==1?texelFetch(autoExposure,ivec2(0),0).r:1.);
        vec2 d=.25/size;
        vec3 c=bright(uv+vec2(-d.x,-d.y),ev)+bright(uv+vec2(d.x,-d.y),ev)+bright(uv+vec2(-d.x,d.y),ev)+bright(uv+d,ev);
        color=vec4(c*.25,1);
        return;
    }
    vec2 stepUV=passIndex==1?vec2(1./size.x,0):vec2(0,1./size.y);
    // Five bilinear samples approximate a normalized nine-tap Gaussian.
    vec3 c=texture(image,uv).rgb*.227027;
    c+=(texture(image,uv+stepUV*1.384615).rgb+texture(image,uv-stepUV*1.384615).rgb)*.316216;
    c+=(texture(image,uv+stepUV*3.230769).rgb+texture(image,uv-stepUV*3.230769).rgb)*.070270;
    color=vec4(c,1);
}
