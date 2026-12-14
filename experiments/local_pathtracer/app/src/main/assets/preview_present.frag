#version 300 es
precision highp float;
uniform sampler2D image;
uniform vec2 outputSize;
uniform int spatialAA;
out vec4 color;
float luma(vec3 x){return dot(x,vec3(.299,.587,.114));}
void main(){
    vec2 uv=gl_FragCoord.xy/outputSize;
    vec2 px=1./vec2(textureSize(image,0));
    vec3 m=texture(image,uv).rgb;
    if(spatialAA==0){color=vec4(m,1);return;}
    float a=luma(texture(image,uv-px).rgb);
    float b=luma(texture(image,uv+vec2(px.x,-px.y)).rgb);
    float c=luma(texture(image,uv+vec2(-px.x,px.y)).rgb);
    float d=luma(texture(image,uv+px).rgb);
    float lm=luma(m),lo=min(lm,min(min(a,b),min(c,d))),hi=max(lm,max(max(a,b),max(c,d)));
    if(hi-lo<max(.04,.12*hi)){color=vec4(m,1);return;}
    vec2 dir=vec2(-(a+b-c-d),a+c-b-d);
    float divisor=min(abs(dir.x),abs(dir.y))+max((a+b+c+d)*.015,.008);
    dir=clamp(dir/divisor,vec2(-6),vec2(6))*px;
    vec3 inner=.5*(texture(image,uv-dir/6.).rgb+texture(image,uv+dir/6.).rgb);
    vec3 outer=.5*inner+.25*(texture(image,uv-dir*.5).rgb+texture(image,uv+dir*.5).rgb);
    float l=luma(outer);
    color=vec4(l<lo||l>hi?inner:outer,1);
}
