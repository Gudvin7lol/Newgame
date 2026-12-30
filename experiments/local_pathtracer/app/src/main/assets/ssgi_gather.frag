#version 300 es
uniform highp float cameraTanHalf;
precision highp float;
precision highp int;
uniform highp sampler2D image,depthMap,normalMap,guide,history,historyMeta;
uniform int samples,tracking,phase,motionBudget;
uniform vec2 size,angles,jitter,previousAngles;
uniform vec3 cameraEye,previousEye;
uniform float aspect;
layout(location=0) out vec4 color;
layout(location=1) out vec4 metadata;
const float PI=3.14159265;
float linearZ(float d){return .02002002/max(1.002002-(d*2.-1.),1e-6);}
bool inside(vec2 uv){return all(greaterThan(uv,vec2(.002)))&&all(lessThan(uv,vec2(.998)));}
vec3 position(vec2 uv,float z){return z*vec3((uv*2.-1.)*vec2(cameraTanHalf*aspect,cameraTanHalf),1.);}
vec2 project(vec3 p){return (p.xy/(max(p.z,.001)*vec2(cameraTanHalf*aspect,cameraTanHalf)))*.5+.5;}
mat3 camera(vec2 a){
    vec3 f=normalize(vec3(sin(a.x)*cos(a.y),sin(a.y),-cos(a.x)*cos(a.y)));
    vec3 r=normalize(cross(f,vec3(0,1,0)));
    return mat3(r,cross(r,f),f);
}
vec4 reprojectHistory(vec3 worldNormal,vec3 point,mat3 currentCamera,out float trust){
    trust=0.;
    vec3 oldPoint=transpose(camera(previousAngles))*(currentCamera*point+cameraEye-previousEye);
    if(oldPoint.z<.04)return vec4(0);
    vec2 uv=project(oldPoint);
    if(!inside(uv))return vec4(0);
    ivec2 dims=textureSize(history,0);
    vec2 pos=uv*vec2(dims)-.5,fraction=fract(pos);
    ivec2 base=ivec2(floor(pos));
    vec4 weighted=vec4(0);float total=0.;
    for(int y=0;y<2;y++)for(int x=0;x<2;x++){
        ivec2 q=base+ivec2(x,y);
        if(any(lessThan(q,ivec2(0)))||any(greaterThanEqual(q,dims)))continue;
        vec4 m=texelFetch(historyMeta,q,0);
        if(m.a<=.04)continue;
        float dz=abs(m.a-oldPoint.z);
        if(dz>max(.04,.025*oldPoint.z))continue;
        float spatial=(x==0?1.-fraction.x:fraction.x)*(y==0?1.-fraction.y:fraction.y);
        if(spatial<=0.)continue;
        float nd=max(dot(worldNormal,normalize(m.rgb*2.-1.)),0.);
        if(nd<.9)continue;
        float w=spatial*exp(-dz/max(.015,.012*oldPoint.z))*pow(nd,16.);
        vec4 h=texelFetch(history,q,0);
        weighted+=w*vec4(h.rgb*h.a,h.a);
        total+=w;
    }
    if(total<.15||weighted.a<.0001)return vec4(0);
    trust=clamp(total,0.,1.);
    return vec4(weighted.rgb/weighted.a,weighted.a/total);
}
void main(){
    color=vec4(0);metadata=vec4(0);
    vec2 uv=gl_FragCoord.xy/size;
    ivec2 dims=textureSize(depthMap,0);
    ivec2 pixel=clamp(ivec2(uv*vec2(dims)),ivec2(0),dims-1);
    uv=(vec2(pixel)+.5)/vec2(dims);
    float raw=texelFetch(depthMap,pixel,0).r;
    vec2 current=uv+jitter*.5;
    if(raw>=.999999||!inside(current)||texture(guide,current).a<.5/255.)return;
    vec3 f=normalize(vec3(sin(angles.x)*cos(angles.y),sin(angles.y),-cos(angles.x)*cos(angles.y)));
    vec3 r=normalize(cross(f,vec3(0,1,0))),up=cross(r,f);
    mat3 currentCamera=mat3(r,up,f);
    mat3 toView=transpose(currentCamera);
    vec3 worldNormal=normalize(texelFetch(normalMap,pixel,0).rgb*2.-1.);
    vec3 n=normalize(toView*worldNormal);
    float z=linearZ(raw);
    vec3 p=position(uv,z);
    metadata=vec4(worldNormal*.5+.5,z);
    vec3 sum=vec3(0);float total=0.;
    const float radius=1.05;
    // Local form-factor approximation, 16 samples in two screen-space rings.
    for(int i=0;i<16;i++){
        if(motionBudget==1&&i>=8)break;
        // Four azimuths in each ring, alternate the omitted directions.
        int tap=motionBudget==1?(i/4)*8+(i%4)*2+phase%2:i;
        float angle=(float(tap%8)+.5*float(tap/8)+float(phase)*.125)*PI*.25;
        float metres=tap<8?.23:.68;
        vec2 st=uv+vec2(cos(angle),sin(angle))*metres/(max(z,.12)*(2.*cameraTanHalf*vec2(aspect,1.)));
        if(!inside(st))continue;
        ivec2 q=clamp(ivec2(st*vec2(dims)),ivec2(0),dims-1);
        st=(vec2(q)+.5)/vec2(dims);
        float dep=texelFetch(depthMap,q,0).r;
        vec2 source=st+jitter*.5;
        if(dep>=.999999||!inside(source))continue;
        vec3 hit=position(st,linearZ(dep)),delta=hit-p;
        float d2=dot(delta,delta);
        if(d2<.0064||d2>radius*radius)continue;
        vec3 dir=delta*inversesqrt(d2);
        // P66: reject back-facing receivers before fetching source maps.
        // Both rejected cases previously contributed exactly zero.
        float receiver=max(dot(n,dir),0.);
        if(receiver<=0.)continue;
        if(texture(guide,source).a<.5/255.)continue;
        vec3 qn=normalize(toView*(texelFetch(normalMap,q,0).rgb*2.-1.));
        float cosines=receiver*max(dot(qn,-dir),0.);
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
        if(motionBudget==1)w*=2.;
        sum+=radiance*w;total+=w;
    }
    // Accumulate confidence-premultiplied radiance over up to eight
    // rotated patterns. The host invalidates history on view/light changes.
    float confidence=min(.35,total*.55);
    vec3 estimate=total>.001?sum/total:vec3(0);
    vec4 weighted=vec4(estimate*confidence,confidence);
    if(samples>0){
        if(tracking==1){
            // No current support means history cannot be blended.
            // Avoid all reprojection reads in that case, retain metadata.
            float trust=0.;
            vec4 old=vec4(0);
            if(confidence>.005)old=reprojectHistory(worldNormal,p,currentCamera,trust);
            // Do not carry screen-space light into an area with no current
            // supporting samples. Bound the estimate against current radiance.
            if(trust>0.&&confidence>.005&&old.a>.001){
                vec3 span=max(vec3(.12),estimate*.6);
                old.rgb=clamp(old.rgb,max(estimate-span,vec3(0)),estimate+span);
                old.a=min(old.a,confidence*1.5);
                weighted=mix(weighted,vec4(old.rgb*old.a,old.a),.65*trust);
            }
        }else{
            vec4 old=texelFetch(history,ivec2(gl_FragCoord.xy),0);
            weighted=mix(vec4(old.rgb*old.a,old.a),weighted,1./float(samples+1));
        }
    }
    color=weighted.a>.0001?vec4(weighted.rgb/weighted.a,weighted.a):vec4(0);
}
