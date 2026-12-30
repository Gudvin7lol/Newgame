#version 300 es
uniform highp float cameraTanHalf;
precision highp float;
uniform float yaw,pitch,aspect,dayScale;
uniform vec2 viewportSize,jitterNdc;
uniform int linearHDR;
out vec4 color;
// One generated courtyard plate, graded in scene-linear light. Mirror across
// opposing azimuths to avoid a hard join. No implicit derivatives on path rays.
uniform highp sampler2D courtyard;
uniform int courtyardReady;
vec3 outsideView(vec3 d,float day){
    float h=asin(clamp(d.y,-1.,1.));
    float evening=1.-smoothstep(.64,1.,day);
    float night=1.-smoothstep(.012,.10,day);
    float dusk=1.-smoothstep(.08,.65,day);
    float u=acos(clamp(dot(d.xz/max(length(d.xz),.0001),vec2(.7071068,.7071068)),-1.,1.))*.318309886;
    float v=.492-.765*h;
    vec3 zenith=mix(vec3(.24,.51,.94),vec3(.09,.18,.38),evening);
    vec3 horizon=mix(vec3(1.48,1.63,1.71),vec3(1.36,.63,.36),evening);
    vec3 sky=mix(horizon,zenith,smoothstep(-.04,.7,h));
    if(courtyardReady==0)return mix(vec3(.09,.13,.084),sky,smoothstep(-.11,.02,h))*max(.035,day);
    vec3 rgb=textureLod(courtyard,vec2(u,clamp(v,.001,.999)),.45).rgb;
    float above=1.-smoothstep(.436,.535,v);
    vec3 linear=rgb*rgb;
    vec3 sunColor=mix(vec3(1.08,1.07,1.04),vec3(1.28,.77,.50),evening);
    vec3 plate=linear*sunColor*(.74+.61*above);
    plate=mix(plate,linear*vec3(.49,.65,1.05),dusk);
    plate=mix(plate,sky,1.-smoothstep(.0,.13,v));
    plate=mix(plate,vec3(.036,.065,.037),smoothstep(.89,1.08,v));
    vec3 moonlight=plate*vec3(.036,.057,.091)+vec3(.003,.005,.011)*above;
    float lamp=smoothstep(.15,.43,rgb.r-rgb.b)*smoothstep(.51,.91,rgb.r)*smoothstep(.52,.61,v);
    return mix(plate*max(.105,day),moonlight,night)+dusk*lamp*vec3(1.25,.62,.22);
}
void main(){
    vec3 f=vec3(sin(yaw)*cos(pitch),sin(pitch),-cos(yaw)*cos(pitch));
    vec3 r=normalize(cross(f,vec3(0,1,0))),up=cross(r,f);
    vec2 s=(gl_FragCoord.xy/viewportSize*2.-1.-jitterNdc)*vec2(aspect,1.);
    vec3 c=outsideView(normalize(f+cameraTanHalf*(s.x*r+s.y*up)),dayScale);
    if(linearHDR==0)c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(1./2.2));
    color=vec4(c,1.);
}
