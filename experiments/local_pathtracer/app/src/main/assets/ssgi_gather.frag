#version 300 es
precision highp float;
precision highp int;
uniform highp sampler2D image,depthMap,normalMap,guide,history;
uniform int samples;
uniform vec2 size,angles,jitter;
uniform float aspect;
out vec4 color;
const float PI=3.14159265;
float linearZ(float d){return .02002002/max(1.002002-(d*2.-1.),1e-6);}
bool inside(vec2 uv){return all(greaterThan(uv,vec2(.002)))&&all(lessThan(uv,vec2(.998)));}
vec3 position(vec2 uv,float z){return z*vec3((uv*2.-1.)*vec2(.63*aspect,.63),1.);}
vec2 project(vec3 p){return (p.xy/(max(p.z,.001)*vec2(.63*aspect,.63)))*.5+.5;}
void main(){
    color=vec4(0);
    vec2 uv=gl_FragCoord.xy/size;
    ivec2 dims=textureSize(depthMap,0);
    ivec2 pixel=clamp(ivec2(uv*vec2(dims)),ivec2(0),dims-1);
    uv=(vec2(pixel)+.5)/vec2(dims);
    float raw=texelFetch(depthMap,pixel,0).r;
    vec2 current=uv+jitter*.5;
    if(raw>=.999999||!inside(current)||texture(guide,current).a<.5/255.)return;
    vec3 f=normalize(vec3(sin(angles.x)*cos(angles.y),sin(angles.y),-cos(angles.x)*cos(angles.y)));
    vec3 r=normalize(cross(f,vec3(0,1,0))),up=cross(r,f);
    mat3 toView=transpose(mat3(r,up,f));
    vec3 n=normalize(toView*(texelFetch(normalMap,pixel,0).rgb*2.-1.));
    float z=linearZ(raw);
    vec3 p=position(uv,z);
    vec3 sum=vec3(0);float total=0.;
    const float radius=1.05;
    // Local form-factor approximation, 16 samples in two screen-space rings.
    for(int i=0;i<16;i++){
        float angle=(float(i%8)+.5*float(i/8)+float(samples)*.125)*PI*.25;
        float metres=i<8?.23:.68;
        vec2 st=uv+vec2(cos(angle),sin(angle))*metres/(max(z,.12)*vec2(1.26*aspect,1.26));
        if(!inside(st))continue;
        ivec2 q=clamp(ivec2(st*vec2(dims)),ivec2(0),dims-1);
        st=(vec2(q)+.5)/vec2(dims);
        float dep=texelFetch(depthMap,q,0).r;
        vec2 source=st+jitter*.5;
        if(dep>=.999999||!inside(source)||texture(guide,source).a<.5/255.)continue;
        vec3 hit=position(st,linearZ(dep)),delta=hit-p;
        float d2=dot(delta,delta);
        if(d2<.0064||d2>radius*radius)continue;
        vec3 dir=delta*inversesqrt(d2);
        vec3 qn=normalize(toView*(texelFetch(normalMap,q,0).rgb*2.-1.));
        float cosines=max(dot(n,dir),0.)*max(dot(qn,-dir),0.);
        if(cosines<.002)continue;
        // Reject blockers across the segment, not just at its midpoint.
        bool blocked=false;
        for(int k=1;k<=3;k++){
            vec3 middle=mix(p,hit,float(k)*.25);
            vec2 mid=project(middle);
            if(!inside(mid)){blocked=true;break;}
            float occluder=linearZ(texture(depthMap,mid).r);
            if(occluder<middle.z-max(.045,.025*middle.z)){blocked=true;break;}
        }
        if(blocked)continue;
        float w=min(.18,cosines*.055/max(d2,.035))*(1.-smoothstep(.65,radius,sqrt(d2)));
        vec3 radiance=clamp(texture(image,source).rgb,vec3(0),vec3(4));
        sum+=radiance*w;total+=w;
    }
    // Accumulate confidence-premultiplied radiance over up to eight
    // rotated patterns. The host invalidates history on view/light changes.
    float confidence=min(.35,total*.55);
    vec3 estimate=total>.001?sum/total:vec3(0);
    vec4 weighted=vec4(estimate*confidence,confidence);
    if(samples>0){
        vec4 old=texelFetch(history,ivec2(gl_FragCoord.xy),0);
        weighted=mix(vec4(old.rgb*old.a,old.a),weighted,1./float(samples+1));
    }
    color=weighted.a>.0001?vec4(weighted.rgb/weighted.a,weighted.a):vec4(0);
}
