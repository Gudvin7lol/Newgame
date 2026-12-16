#version 300 es
precision highp float;
in vec3 worldPos;
in vec3 worldNormal;
in vec3 albedo;
uniform vec3 eye;
out vec4 color;
const float PI=3.14159265;
// Same GGX/Schlick base BRDF as P51; no demo-room probes.
vec3 brdf(vec3 n,vec3 v,vec3 l,vec3 a,float rough,float metal){
    vec3 h=normalize(v+l);
    float nl=max(dot(n,l),0.),nv=max(dot(n,v),.001),nh=max(dot(n,h),0.),vh=max(dot(v,h),0.);
    float alpha=rough*rough,a2=alpha*alpha;
    float d=a2/(PI*pow(nh*nh*(a2-1.)+1.,2.));
    float k=pow(rough+1.,2.)*.125;
    float g=nv/(nv*(1.-k)+k)*nl/(nl*(1.-k)+k);
    vec3 f0=mix(vec3(.04),a,metal);
    vec3 f=f0+(1.-f0)*pow(1.-vh,5.);
    return ((1.-f)*a*(1.-metal)/PI+d*g*f/max(4.*nv*nl,.001))*nl;
}
void main(){
    vec3 n=normalize(worldNormal),v=normalize(eye-worldPos);
    if(dot(n,v)<0.)n=-n;
    vec3 light=normalize(vec3(-.6,1.,.4));
    vec3 a=clamp(albedo,0.,1.);
    vec3 lit=a*mix(.20,.55,n.y*.5+.5)+2.4*brdf(n,v,light,a,.68,0.);
    vec3 mapped=clamp((lit*(2.51*lit+.03))/(lit*(2.43*lit+.59)+.14),0.,1.);
    color=vec4(pow(mapped,vec3(1./2.2)),1.);
}
