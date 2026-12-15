#version 300 es
precision highp float;
uniform float yaw,pitch;
uniform int linearHDR,photoEnvironment;
uniform highp sampler2D environmentMap;
uniform vec2 viewportSize,jitterNdc;
out vec4 color;
float hash(vec2 p){return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453);}
float noise(vec2 p){
    vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+vec2(1,1)),f.x),f.y);
}
void main(){
    vec3 f=normalize(vec3(sin(yaw)*cos(pitch),sin(pitch),-cos(yaw)*cos(pitch)));
    vec3 r=normalize(cross(f,vec3(0,1,0))),up=cross(r,f);
    vec2 q=(gl_FragCoord.xy/viewportSize*2.-1.-jitterNdc)*vec2(viewportSize.x/viewportSize.y,1.);
    vec3 d=normalize(f+.63*(r*q.x+up*q.y));
    if(photoEnvironment==1){
        vec2 uv=vec2(atan(d.x,d.z)/(2.*3.14159265)+.5,acos(clamp(d.y,-1.,1.))/3.14159265);
        vec3 light=texture(environmentMap,uv).rgb;
        vec3 x=light*(2.51*light+.03)/(light*(2.43*light+.59)+.14);
        color=linearHDR==1?vec4(light,1.):vec4(pow(clamp(x,0.,1.),vec3(1./2.2)),1.);
        return;
    }
    // Static analytic sky, not a photographic HDRI or an additional light source.
    float h=max(d.y,0.);
    vec3 sky=mix(vec3(.74,.82,.91),vec3(.27,.53,.83),pow(h,.45));
    vec2 uv=vec2(atan(d.x,-d.z),d.y)*7.;
    float clouds=noise(uv)+.38*noise(uv*2.7)+.15*noise(uv*6.4);
    float mask=smoothstep(.70,1.12,clouds)*smoothstep(-.03,.12,d.y);
    sky=mix(sky,vec3(.93,.95,.97),mask*.68);
    sky=mix(vec3(.74,.79,.80),sky,smoothstep(-.14,.015,d.y));
    // Analytic sky is still an approximation, but now has scene-linear
    // headroom instead of being clipped to display RGB before exposure.
    color=linearHDR==1?vec4(3.*pow(clamp(sky,0.,1.),vec3(2.2)),1.):vec4(clamp(sky,0.,1.),1.);
}
