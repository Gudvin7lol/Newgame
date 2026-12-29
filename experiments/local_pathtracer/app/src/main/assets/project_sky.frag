#version 300 es
precision highp float;
uniform float yaw,pitch,aspect,dayScale;
uniform vec2 viewportSize,jitterNdc;
uniform int linearHDR;
out vec4 color;
// Distant analytical horizon, expressed in world directions. No baked room.
vec3 outsideView(vec3 d,float day){
    float twilight=1.-smoothstep(.12,.98,day);
    float h=d.y,az=atan(d.z,d.x);
    float sun=pow(max(0.,dot(d,normalize(vec3(-.69,.2,.7)))),12.);
    vec3 zenith=mix(vec3(.32,.68,1.3),vec3(.11,.18,.39),twilight);
    vec3 horizon=mix(vec3(1.48,1.63,1.71),vec3(1.36,.63,.36),twilight);
    vec3 sky=mix(horizon,zenith,smoothstep(-.04,.7,h));
    sky+=sun*vec3(.67,.48,.26);
    float ridge=-.043+.023*sin(az*7.)+.013*cos(az*11.);
    vec3 hills=mix(vec3(.29,.40,.48),vec3(.50,.57,.60),smoothstep(-.12,.04,h));
    float angle=floor(az*35.);
    float blocks=-.11+.088*fract(sin(angle*41.7)*835.1);
    float roof=1.-smoothstep(blocks-.004,blocks+.004,h);
    vec3 land=mix(vec3(.10,.18,.115),vec3(.30,.39,.29),smoothstep(-.24,-.07,h));
    vec3 distant=mix(hills,vec3(.44,.45,.43)*(.76+.24*cos(angle)),roof);
    float trees=-.134+.018*cos(az*21.)+.007*sin(az*112.)+.003*sin(az*230.);
    distant=mix(land,distant,smoothstep(trees-.007,trees+.007,h));
    float night=1.-smoothstep(.012,.078,day);
    vec2 uv=vec2(az*93.,h*104.);
    vec2 cell=fract(uv);
    float seed=fract(sin(dot(floor(uv),vec2(17.39,43.72)))*4839.38);
    float windows=step(.24,cell.x)*step(cell.x,.70)*step(.18,cell.y)*step(cell.y,.68);
    float built=roof*smoothstep(trees-.01,trees+.01,h);
    distant*=mix(.67,1.,step(.28,cell.x)*step(.24,cell.y)*built+1.-built);
    distant+=built*windows*step(.69,seed)*night*vec3(3.2,1.98,.85);
    vec2 q=d.xz/max(.06,h+.07);
    float clouds=sin(q.x*.64+sin(1.46*q.y))+sin(q.y*1.6+.4*sin(2.*q.x));
    sky=mix(sky,vec3(1.7,1.62,1.53),.19*smoothstep(.15,1.73,clouds)*smoothstep(.0,.13,h));
    sky=mix(sky,vec3(.052,.105,.25)+.19*pow(max(0.,d.y),.4),night);
    return mix(distant,sky,smoothstep(ridge-.012,ridge+.012,h))*max(.044,day);
}

void main(){
    vec3 f=vec3(sin(yaw)*cos(pitch),sin(pitch),-cos(yaw)*cos(pitch));
    vec3 r=normalize(cross(f,vec3(0,1,0))),up=cross(r,f);
    vec2 s=(gl_FragCoord.xy/viewportSize*2.-1.-jitterNdc)*vec2(aspect,1.);
    vec3 c=outsideView(normalize(f+.63*(s.x*r+s.y*up)),dayScale);
    if(linearHDR==0)c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(1./2.2));
    color=vec4(c,1.);
}
