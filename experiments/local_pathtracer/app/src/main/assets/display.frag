#version 300 es
precision highp float;
precision highp int;
uniform sampler2D image;
uniform vec2 size;
uniform int lowPrecision;
uniform int denoise;
uniform int samples;
out vec4 color;

vec3 mapped(vec3 c){
    return lowPrecision==0?c/(1.+c):c;
}
void main(){
    vec2 uv=gl_FragCoord.xy/size;
    vec3 center=mapped(texture(image,uv).rgb);
    vec3 c=center;
    if(denoise==1 && samples>=4){
        vec2 stepUV=1./vec2(textureSize(image,0));
        float strength=clamp(sqrt(128./float(samples)),.35,1.5);
        float sigma=.035+.09*strength;
        vec3 sum=center;
        float weight=1.;
        for(int y=-1;y<=1;y++){
            for(int x=-1;x<=1;x++){
                if(x==0&&y==0)continue;
                vec3 v=mapped(texture(image,uv+vec2(float(x),float(y))*stepUV).rgb);
                vec3 delta=v-center;
                float w=exp(-dot(delta,delta)/(2.*sigma*sigma)-.55*float(x*x+y*y));
                sum+=v*w;
                weight+=w;
            }
        }
        c=mix(center,sum/weight,.85);
    }
    color=vec4(pow(clamp(c,0.,1.),vec3(1./2.2)),1.);
}
