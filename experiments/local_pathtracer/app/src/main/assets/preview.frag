#version 300 es
precision highp float;
precision highp int;
in vec3 worldPos;
in vec3 worldNormal;
in vec3 albedo;
flat in int kind;
uniform int lampOn;
out vec4 color;
void main(){
    vec3 p=worldPos,n=normalize(worldNormal),a=albedo;
    if(!gl_FrontFacing)n=-n;
    if(dot(n,vec3(.65,1.55,1.77)-p)<0.)n=-n;
    if(kind==1){
        float row=floor((p.z+2.0)/.19);
        vec2 uv=vec2((p.x+2.5+mod(row,2.0)*.6)/1.2,(p.z+2.0)/.19);
        float seam=min(min(fract(uv.x),1.-fract(uv.x)),min(fract(uv.y),1.-fract(uv.y)));
        float v=fract(sin(dot(floor(uv),vec2(12.9898,78.233)))*43758.5453);
        a*= (.8+.35*v)*mix(.52,1.,smoothstep(.004,.016,seam));
    }
    vec3 w=vec3(0,1.55,-2.1)-p;
    float direct=max(dot(n,normalize(w)),0.)/(1.+.22*dot(w,w));
    vec3 l=vec3(0,2.68,0)-p;
    float lamp=lampOn==1?max(dot(n,normalize(l)),0.)/(1.+.35*dot(l,l)):0.;
    vec3 lit=a*(vec3(.29,.27,.25)+vec3(1.3,1.4,1.5)*direct+vec3(1.7,1.2,.75)*lamp);
    color=vec4(pow(clamp(lit/(1.+lit),0.,1.),vec3(1./2.2)),1.);
}
