#version 300 es
precision highp float;
uniform sampler2D image,history;
uniform float weight;
out vec4 color;
void main(){
    ivec2 pixel=ivec2(gl_FragCoord.xy);
    vec3 c=texelFetch(image,pixel,0).rgb;
    if(weight>=.999){color=vec4(c,1);return;}
    vec3 h=texelFetch(history,pixel,0).rgb;
    // Accumulate in approximately linear display light, then encode again.
    // The source is already tone mapped, so this is not HDR TAA.
    color=vec4(pow(mix(pow(h,vec3(2.2)),pow(c,vec3(2.2)),weight),vec3(1./2.2)),1);
}
