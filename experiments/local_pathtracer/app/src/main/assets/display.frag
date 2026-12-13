#version 300 es
precision highp float;
uniform sampler2D image;
uniform vec2 size;
uniform int lowPrecision;
out vec4 color;
void main(){
    vec3 c=texture(image,gl_FragCoord.xy/size).rgb;
    if(lowPrecision==0)c=c/(1.+c);
    color=vec4(pow(clamp(c,0.,1.),vec3(1./2.2)),1.);
}
