#version 300 es
precision highp float;
uniform sampler2D image;
uniform sampler2D guideDepth;
uniform sampler2D guideNormal;
uniform sampler2D guideAlbedo;
uniform sampler2D lowDepth;
uniform sampler2D lowNormal;
uniform sampler2D lowAlbedo;
uniform vec2 size;
out vec4 color;
float depth(vec4 d){return d.x+d.y;}
void main(){
    vec2 uv=gl_FragCoord.xy/size;
    ivec2 dims=textureSize(image,0);
    vec2 p=uv*vec2(dims)-.5;
    ivec2 base=ivec2(floor(p));
    vec4 gd=texture(guideDepth,uv);
    vec3 gn=texture(guideNormal,uv).xyz;
    vec3 ga=texture(guideAlbedo,uv).rgb;
    vec3 sum=vec3(0);float total=0.;
    for(int y=-1;y<=2;y++)for(int x=-1;x<=2;x++){
        ivec2 q=clamp(base+ivec2(x,y),ivec2(0),dims-1);
        vec4 ld=texelFetch(lowDepth,q,0);
        vec3 ln=texelFetch(lowNormal,q,0).xyz;
        vec3 la=texelFetch(lowAlbedo,q,0).rgb;
        if(abs(gd.z-ld.z)>.25)continue;
        float dz=abs(depth(gd)-depth(ld));
        float w=exp(-dot(vec2(q)-p,vec2(q)-p)*.8-dz/max(.015,.025*depth(gd))-12.*dot(ga-la,ga-la));
        if(depth(gd)>0.)w*=pow(max(dot(gn,ln),0.),16.);
        sum+=texelFetch(image,q,0).rgb*w;total+=w;
    }
    vec3 c=total>1e-5?sum/total:texture(image,uv).rgb;
    c=max(c,vec3(0));
    color=vec4(pow(clamp(c/(1.+c),0.,1.),vec3(1./2.2)),1.);
}
