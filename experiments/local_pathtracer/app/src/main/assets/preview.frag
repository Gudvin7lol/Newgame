#version 300 es
uniform highp float cameraTanHalf;
uniform highp vec3 cameraEye;
precision highp float;
precision highp int;
in vec3 worldPos;
in vec3 worldNormal;
in vec3 albedo;
flat in int kind;
flat in int materialKind;
in vec2 refUV;
flat in vec4 projectFinish;
flat in float projectStagger;
uniform int projectPlanView,projectTopView,projectElevationView;
uniform vec4 elevationFrame,elevationBounds;
float cameraDepthA(){return projectPlanView==1?150.01/149.99:1.002002;}
float cameraDepthB(){return projectPlanView==1?3./149.99:.02002002;}
uniform int projectMode,projectTexturesReady,projectNormalReady,projectOrmReady;
uniform int projectWindowCount,projectShadowTiles;
uniform vec4 projectWindowCenter[8],projectWindowAxis[8];
uniform int projectLampCount;
uniform vec3 lampTint;
uniform int blockerCount;
uniform vec4 shadowBox[14],shadowAxes[14];
#ifndef PLAN_EDITOR
uniform highp sampler2D planarMap;
uniform int mirrorMode;
uniform vec4 mirrorPlane;
#endif
// Analytic approximate penumbra against measured furniture footprints.
float objectLight(vec3 p,vec3 ray){
    float result=1.;
    for(int k=0;k<14;k++){
        if(k>=blockerCount)break;
        vec4 b=shadowBox[k],a=shadowAxes[k];
        vec2 d=p.xz-b.xy;
        mat2 local=mat2(a.x,-a.y,a.y,a.x);
        vec3 o=vec3(local*d,p.y-(b.z+b.w)*.5);
        vec3 h=vec3(a.zw,(b.w-b.z)*.5);
        if(all(lessThan(abs(o),h+.009)))continue;
        vec3 v=vec3(local*ray.xz,ray.y);
        vec3 iv=1./mix(v,vec3(.00001),lessThan(abs(v),vec3(.00001)));
        vec3 u=(-h-o)*iv,w=(h-o)*iv;
        vec3 lo=min(u,w),hi=max(u,w);
        float near=max(.001,max(max(lo.x,lo.y),lo.z));
        float far=min(.99,min(min(hi.x,hi.y),hi.z));
        float softness=.002+.089*near;
        result*=1.-.91*smoothstep(-softness,softness,far-near);
        if(result<.12)break;
    }
    return result;
}
uniform int occluderCount;
uniform vec4 occluder[32];
uniform vec2 heights[32];
float cross2p(vec2 a,vec2 b){return a.x*b.y-a.y*b.x;}
bool lampBlocked(vec3 p,vec3 ray){
    for(int k=0;k<32;k++){
        if(k>=occluderCount)break;
        vec4 wall=occluder[k];
        vec2 uv=wall.xy-p.xz;
        float denom=cross2p(ray.xz,wall.zw);
        if(abs(denom)<.00001)continue;
        float t=cross2p(uv,wall.zw)/denom;
        if(t<=.001||t>=.999)continue;
        float u=cross2p(uv,ray.xz)/denom;
        float h=p.y+ray.y*t;
        if(u>=0.&&u<=1.&&h>heights[k].x&&h<heights[k].y)return true;
    }
    return false;
}
uniform vec4 projectLampPosition[16],projectLampDirection[16];
uniform highp sampler2DArray referenceBase,referenceNormal,referenceOrm;
uniform int gameMaterials; // 0 A, 1 P7, 2 P8, 3 P9, 4 P12, 5 P15
uniform highp sampler2D shadowAtlas;
uniform int atlasReady,softWindow,motionShadow;
uniform highp sampler3D giVolume;
uniform int giScene,giVisibilityEnabled,giCombinedMode,giFast;
uniform highp sampler2D giVisibilityMap;
uniform highp sampler2DArray reflectionMap;
uniform int reflectionCombinedMode;
uniform int reflectionScene;
uniform int mapsReady,roomMapsReady,scanMaterials,roomScanReady;
uniform highp sampler2DArray roomMap;
uniform highp sampler2D fabricMap,woodMap;
uniform int lampOn,linearHDR,lampShadowReady;
uniform float dayScale;
uniform vec3 daylight;
uniform int aoEnabled,aoMode,cachedAoReady;
uniform highp sampler2D aoDepthMap,cachedAoMap;
uniform vec2 viewportSize,jitterNdc;
uniform float yaw,pitch,aspect;
uniform int shadowEnabled;
uniform highp sampler2D shadowMap;
layout(location=0) out vec4 color;
#ifndef PLAN_EDITOR
layout(location=1) out vec4 ssrNormal;
layout(location=2) out vec4 ssrResponse;
layout(location=3) out vec4 giGuide;
#endif
uniform int ssrOutput,giOutput;
const float PI=3.14159265;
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
// P46: analytic fine relief with explicit screen-footprint filtering.
// Height derivatives in metres; no extra texture reads or displacement.
bool microResolved(vec2 dx,vec2 dy,vec2 frequency){
    vec2 k=frequency*6.28318530718;
    return max(abs(dot(dx,k)),abs(dot(dy,k)))<3.14159265;
}
vec2 microWave(vec2 uv,vec2 dx,vec2 dy,vec2 frequency,float height,float phase){
    vec2 k=frequency*6.28318530718;
    float footprint=max(abs(dot(dx,k)),abs(dot(dy,k)));
    float fade=1.-smoothstep(.7,3.14159265,footprint);
    if(fade<=0.)return vec2(0);
    return height*k*cos(dot(uv,k)+phase)*fade;
}
// P45: dielectric coat and fibre response. All inputs are linear.
float coatFresnel(float c){
    float f=1.-clamp(c,0.,1.);float f2=f*f;
    return .04+.96*f2*f2*f;
}
float coatTransmission(float amount,float nv,float nl){
    return (1.-amount*coatFresnel(nv))*(1.-amount*coatFresnel(nl));
}
vec3 coatingSpecular(vec3 n,vec3 v,vec3 l,float rough,float amount){
    float nl=max(dot(n,l),0.),nv=max(dot(n,v),.001);
    if(nl<=0.||amount<=0.)return vec3(0);
    vec3 h=normalize(v+l);
    float nh=max(dot(n,h),0.),vh=max(dot(v,h),0.);
    float a=rough*rough,a2=a*a;
    float d=a2/(PI*pow(nh*nh*(a2-1.)+1.,2.));
    float k=pow(rough+1.,2.)*.125;
    float g=nv/(nv*(1.-k)+k)*nl/(nl*(1.-k)+k);
    return vec3(amount*coatFresnel(vh)*d*g/max(4.*nv,.004));
}
vec3 woodTangent(vec3 n,vec3 axis){
    vec3 t=axis-n*dot(axis,n);
    if(dot(t,t)<.001)t=cross(n,abs(n.y)<.9?vec3(0,1,0):vec3(1,0,0));
    return normalize(t);
}
vec3 anisotropicBase(vec3 n,vec3 v,vec3 l,vec3 a,float rough,float metal,vec3 t,float anisotropy){
    float nv=max(dot(n,v),.001),nl=max(dot(n,l),0.);
    if(nl<=0.)return vec3(0);
    vec3 h=normalize(v+l),b=normalize(cross(n,t));
    float alpha=rough*rough,aspect=sqrt(1.-.9*anisotropy);
    float ax=max(.025,alpha/aspect),ay=max(.025,alpha*aspect);
    float nh=max(dot(n,h),0.),vh=max(dot(v,h),0.);
    float th=dot(t,h)/ax,bh=dot(b,h)/ay;
    float denom=th*th+bh*bh+nh*nh;
    float d=1./max(PI*ax*ay*denom*denom,1e-7);
    float lv=length(vec3(ax*dot(t,v),ay*dot(b,v),nv));
    float ll=length(vec3(ax*dot(t,l),ay*dot(b,l),nl));
    float vis=.5/max(nl*lv+nv*ll,.001);
    vec3 f0=mix(vec3(.04),a,metal);
    vec3 f=f0+(1.-f0)*pow(1.-vh,5.);
    return ((1.-f)*a*(1.-metal)/PI+d*vis*f)*nl;
}
vec3 fibreSheen(vec3 n,vec3 v,vec3 l,vec3 a,float rough,float amount){
    float nl=max(dot(n,l),0.),nv=max(dot(n,v),.001);
    if(nl<=0.||amount<=0.)return vec3(0);
    vec3 h=normalize(v+l);
    float nh=clamp(dot(n,h),0.,1.);
    float inv=1./max(rough*rough,.12);
    // Charlie-type distribution, bounded Neubelt visibility for mobile stability.
    float d=(2.+inv)*pow(max(1.-nh*nh,0.),.5*inv)/(2.*PI);
    float vis=1./max(4.*(nl+nv-nl*nv),.08);
    return mix(a,vec3(.8),.22)*min(d*vis*nl*amount,.12);
}
vec3 filmic(vec3 x){return clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.);}
// Conservative analytic occluders for the current catalog scene.
// Window opening and mullions are evaluated at the rear wall plane.
float blockedBox(vec3 p,vec3 d,vec3 lo,vec3 hi){
    vec3 inv=1./mix(d,vec3(1e-6),lessThan(abs(d),vec3(1e-6)));
    vec3 a=(lo-p)*inv,b=(hi-p)*inv;
    vec3 nearT=min(a,b),farT=max(a,b);
    float t0=max(max(nearT.x,nearT.y),nearT.z);
    float t1=min(min(farT.x,farT.y),farT.z);
    return float(t1>=max(t0,.002)&&t0<.998&&t0>.002);
}
float visibility(vec3 p,vec3 n,vec3 target){
    vec3 o=p+n*.004,d=target-o;
    if(target.z<-2.1&&d.z<0.){
        float t=(-2.04-o.z)/d.z;
        if(t>0.&&t<1.){
            vec3 q=o+d*t;
            if(gameMaterials>=2){
                // Filter aperture boundaries instead of abrupt four-sample transitions.
                float border=(1.-smoothstep(.85,.95,abs(q.x)))*smoothstep(.80,.90,q.y)*(1.-smoothstep(2.20,2.30,q.y));
                float frame=smoothstep(.008,.045,abs(q.x))*smoothstep(.008,.045,abs(q.y-1.545));
                return border*frame;
            }
            if(abs(q.x)>.9||q.y<.85||q.y>2.25||abs(q.x)<.025||abs(q.y-1.545)<.025)return 0.;
        }
    }
    // Disable mismatched catalog proxy shadows until mesh shadow maps are available.
    return 1.;
}
// First-bounce diffuse approximation using fixed surface patches.
// Patch radiance is estimated from the window and optional ceiling lamp.
vec3 bouncePatch(vec3 p,vec3 n,vec3 q,vec3 qn,vec3 reflectance,float area){
    vec3 d=q-p;float d2=max(dot(d,d),.09);vec3 l=d*inversesqrt(d2);
    float form=max(dot(n,l),0.)*max(dot(qn,-l),0.)*area/(PI*d2+area);
    if(form<=0.)return vec3(0.);
    vec3 w=vec3(0,1.55,-2.11)-q;float w2=max(dot(w,w),.05);vec3 wl=w*inversesqrt(w2);
    vec3 e=daylight*2.52*max(dot(qn,wl),0.)*max(-wl.z,0.)/w2*visibility(q,qn,q+w);
    if(lampOn==1){
        vec3 a=vec3(0,2.60,0)-q;float a2=max(dot(a,a),.05);vec3 al=a*inversesqrt(a2);
        e+=vec3(15.,10.,6.)*.48*max(dot(qn,al),0.)*max(al.y,0.)/a2*visibility(q,qn,q+a);
    }
    return reflectance*e*(form/PI)*visibility(p,n,q);
}
// Center shadow map reused only when the independent window atlas is ready.
float ceilingShadow(vec3 p,vec3 n){
    if(lampShadowReady==0)return 1.;
    vec3 d=p+n*.009-vec3(0,2.60,0);
    float z=-d.y;
    if(z<.02)return 1.;
    vec2 uv=d.xz/(3.*z)*.5+.5;
    if(any(lessThan(uv,vec2(.004)))||any(greaterThan(uv,vec2(.996))))return 1.;
    float depth=1.002004-.01002004/z;
    float bias=max(.00020,.00045/max(z,.4));
    if(softWindow==0){
        float sum=0.;
        for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){
            float sampled=texture(shadowMap,uv+vec2(float(x),float(y))*2./1024.).r;
            sum+=step(depth-bias,sampled);
        }
        return sum/9.;
    }
    // Approximate PCSS: search four nearby blocker depths and expand
    // the filter according to the emitter size and blocker distance.
    float blocker=0.,count=0.;
    vec2 search=clamp(vec2(.4,.3)/(6.*max(z,.12))*1024.*.35,vec2(2),vec2(20))/1024.;
    for(int i=0;i<4;i++){
        vec2 signOffset=vec2(i%2==0?-1.:1.,i<2?-1.:1.);
        float raw=texture(shadowMap,clamp(uv+search*signOffset,vec2(.0005),vec2(.9995))).r;
        if(raw<depth-bias){blocker+=.01002004/max(1.002004-raw,.0001);count+=1.;}
    }
    float center=texture(shadowMap,uv).r;
    if(center<depth-bias){blocker+=.01002004/max(1.002004-center,.0001);count+=1.;}
    if(count==0.)return 1.;
    float avg=blocker/count;
    float ratio=max(z-avg,0.)/max(avg,.08);
    vec2 radius=clamp(vec2(.4,.3)*ratio/(6.*z)*1024.,vec2(1.5),vec2(32))/1024.;
    float sum=0.;
    // P73: retain blocker search and penumbra radius; use a subset of
    // the same disk only while the automatic walk budget is active.
    int filterCount=motionShadow==1&&softWindow==2?4:8;
    for(int i=0;i<8;i++){
        if(i>=filterCount)break;
        int tap=filterCount==4?i*2:i;
        float angle=float(tap)*2.39996323;
        vec2 offset=vec2(cos(angle),sin(angle))*sqrt((float(tap)+.5)/8.)*radius;
        float raw=texture(shadowMap,clamp(uv+offset,vec2(.0005),vec2(.9995))).r;
        sum+=step(depth-bias,raw);
    }
    return sum/float(filterCount);
}
float meshShadow(vec3 p,vec3 n){
    if(shadowEnabled==0)return 1.;
    vec3 origin=gameMaterials>=2?vec3(.45,1.90,-2.11):vec3(0,1.55,-2.11);
    vec3 d=p+n*.012-origin;
    if(d.z<=.02)return 1.;
    vec2 uv=vec2(d.x/3.,d.y/2.)/d.z*.5+.5;
    if(any(lessThan(uv,vec2(.004)))||any(greaterThan(uv,vec2(.996))))return 1.;
    float depth=(1.004008-.02004008/d.z)*.5+.5;
    if(gameMaterials>=2){
        // Blocker-distance-dependent filter. One cached window shadow map.
        // Approximate penumbra, not a full multi-source area-light solution.
        float blockers=0.,blockerZ=0.;
        float bias=max(.00012,.00032/max(d.z,.5));
        for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){
            float z=texture(shadowMap,uv+vec2(float(x),float(y))*3./1024.).r;
            if(z<depth-bias){
                blockerZ+=.01002004/max(1.002004-z,.0001);
                blockers+=1.;
            }
        }
        float avg=blockerZ/max(blockers,1.);
        float radius=blockers>0.?clamp(2.+12.*max(d.z-avg,0.)/max(avg,.15),2.,18.):2.;
        float result=0.;
        for(int i=0;i<12;i++){
            float angle=float(i)*2.39996323;
            vec2 off=vec2(cos(angle),sin(angle))*sqrt((float(i)+.5)/12.)*radius/1024.;
            result+=step(depth-bias,texture(shadowMap,uv+off).r);
        }
        return result/12.;
    }
    float sum=0.;
    for(int y=-2;y<=2;y++)for(int x=-2;x<=2;x++){
        float z=texture(shadowMap,uv+vec2(float(x),float(y))*1.5/1024.).r;
        sum+=step(depth-.00035,z);
    }
    return sum/25.;
}
// P26: each quadrature light represents a finite patchExtent of the window.
// Estimate blocker depth, then scale the penumbra in projected atlas units.
// Keep the original eight-tap P15 filter as A/B.
float atlasDepth(vec2 uv,vec2 tile){
    return texture(shadowAtlas,(clamp(uv,vec2(.0005),vec2(.9995))+tile)*.5).r;
}
float windowLinearDepth(float depth){
    return .01002004/max(1.002004-depth,1e-6);
}
float softPatchShadow(vec2 uv,vec2 tile,float receiver,vec3 n,vec3 lightDir){
    // Depth is measured along +Z in the shadow projection, not ray length.
    float slope=1.-clamp(dot(n,lightDir),0.,1.);
    float bias=.008+.012*slope;
    vec2 patchExtent=vec2(.45,.35)/vec2(6.,4.);
    vec2 search=clamp(patchExtent*.25/max(receiver,.12),vec2(2./1024.),vec2(22./1024.));
    float sum=0.,count=0.;
    const vec2 taps[8]=vec2[8](vec2(-.61,-.35),vec2(.28,-.73),vec2(.77,.18),vec2(-.19,.67),vec2(-.87,.38),vec2(.05,.05),vec2(.42,.82),vec2(.83,-.55));
    for(int i=0;i<8;i++){
        float z=windowLinearDepth(atlasDepth(uv+taps[i]*search,tile));
        if(z<receiver-bias){sum+=z;count+=1.;}
    }
    float blocker=sum/max(count,1.);
    float penumbra=count>0.?max(receiver-blocker,0.)/max(receiver*blocker,.025):0.;
    vec2 radius=clamp(patchExtent*penumbra,vec2(1.5/1024.),vec2(42./1024.));
    // Stable disk pattern to reduce structured banding without temporal noise.
    float result=0.;
    for(int i=0;i<12;i++){
        float angle=float(i)*2.39996323;
        vec2 disk=vec2(cos(angle),sin(angle))*sqrt((float(i)+.5)/12.);
        float z=windowLinearDepth(atlasDepth(uv+disk*radius,tile));
        result+=step(receiver-bias,z);
    }
    return result/12.;
}
// P37: compare stored depths directly against the encoded receiver bias.
// The reciprocal is needed only for actual blocker samples. Precomputed disk
// retains the P26 pattern; uniform tiny kernels can stop after four taps.
float fastPatchShadow(vec2 uv,vec2 tile,float receiver,vec3 n,vec3 lightDir){
    float slope=1.-clamp(dot(n,lightDir),0.,1.);
    float bias=.008+.012*slope;
    float threshold=1.002004-.01002004/max(receiver-bias,1e-6);
    vec2 patchExtent=vec2(.45,.35)/vec2(6.,4.);
    vec2 search=clamp(patchExtent*.25/max(receiver,.12),vec2(2./1024.),vec2(22./1024.));
    const vec2 taps[8]=vec2[8](vec2(-.61,-.35),vec2(.28,-.73),vec2(.77,.18),vec2(-.19,.67),vec2(-.87,.38),vec2(.05,.05),vec2(.42,.82),vec2(.83,-.55));
    float sum=0.,count=0.;
    for(int i=0;i<8;i++){
        float raw=atlasDepth(uv+taps[i]*search,tile);
        if(raw<threshold){sum+=windowLinearDepth(raw);count+=1.;}
    }
    float blocker=sum/max(count,1.);
    float penumbra=count>0.?max(receiver-blocker,0.)/max(receiver*blocker,.025):0.;
    vec2 radius=clamp(patchExtent*penumbra,vec2(1.5/1024.),vec2(42./1024.));
    const vec2 disk[12]=vec2[12](vec2(0.204124145,0.000000000),vec2(0.328594540,0.428593391),vec2(-0.191063596,0.710747050),vec2(-0.822442487,0.339492301),vec2(-0.260699267,0.238821884),vec2(0.039904202,-0.454687792),vec2(-0.603011395,-0.106664226),vec2(0.571225035,-0.363366609),vec2(-0.364378996,-0.701589586),vec2(0.790556672,0.288710031),vec2(0.396471627,-0.847236832),vec2(0.292982443,0.934074206));
    float result=0.;
    if(motionShadow==1){
        // Six deterministic taps across the original disk. No per-frame
        // randomization, no changed blocker bias, and no new textures.
        for(int i=0;i<6;i++)result+=step(threshold,atlasDepth(uv+disk[i*2]*radius,tile));
        return result/6.;
    }
    for(int i=0;i<4;i++)result+=step(threshold,atlasDepth(uv+disk[i]*radius,tile));
    // Heuristic limited to small kernels. Keep P26 as a reference for thin
    // occluders that may not be seen by the first four taps.
    if(max(radius.x,radius.y)<=3./1024.&&(result==0.||result==4.))return result*.25;
    for(int i=4;i<12;i++)result+=step(threshold,atlasDepth(uv+disk[i]*radius,tile));
    return result/12.;
}
// Four separately cached visibility maps, each matching its quadrature light.
float windowShadow(vec3 p,vec3 n,vec3 light,vec3 lightDir,int index){
    vec3 d=p+n*.009-light;
    if(d.z<=.02)return 1.;
    vec2 uv=vec2(d.x/3.,d.y/2.)/d.z*.5+.5;
    if(any(lessThan(uv,vec2(.004)))||any(greaterThan(uv,vec2(.996))))return 1.;
    float depth=(1.004008-.02004008/d.z)*.5+.5;
    float bias=max(.00010,.00025/max(d.z,.5));
    vec2 tile=vec2(float(index%2),float(index/2));
    if(softWindow==2)return fastPatchShadow(uv,tile,d.z,n,lightDir);
    if(softWindow==1)return softPatchShadow(uv,tile,d.z,n,lightDir);
    float result=0.;
    // Eight fixed PCF taps; clamp within a tile to avoid cross-light leakage.
    const vec2 taps[8]=vec2[8](vec2(-.5,-1.5),vec2(1.5,-.5),vec2(.5,1.5),vec2(-1.5,.5),vec2(-2.5,-.5),vec2(.5,-2.5),vec2(2.5,.5),vec2(-.5,2.5));
    int count=giFast==1?4:8;
    for(int k=0;k<8;k++){
        if(k>=count)break;
        vec2 local=clamp(uv+taps[k]*2./1024.,vec2(.0005),vec2(.9995));
        float z=texture(shadowAtlas,(local+tile)*.5).r;
        result+=step(depth-bias,z);
    }
    return result/float(count);
}
float hash21(vec2 p){return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453);}
float noise2(vec2 p){
    vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
    return mix(mix(hash21(i),hash21(i+vec2(1,0)),f.x),mix(hash21(i+vec2(0,1)),hash21(i+vec2(1,1)),f.x),f.y);
}
float filteredWave(float phase){
    return sin(phase)*(1.-smoothstep(.6,3.14,fwidth(phase)));
}
vec3 bumpNormal(vec3 p,vec3 n,float h){
    vec3 dx=dFdx(p),dy=dFdy(p);
    vec3 r1=cross(dy,n),r2=cross(n,dx);
    float det=dot(dx,r1);
    vec3 grad=sign(det)*(dFdx(h)*r1+dFdy(h)*r2);
    return normalize(max(abs(det),1e-10)*n-grad);
}
// P53: decorrelate large-scale repetition without extra texture storage.
// Both samples use explicit gradients; translations do not influence LOD.
// Mixing the packed normal XY and roughness uses the same weight as albedo.
float materialBlend(vec2 uv){
    return smoothstep(.18,.82,noise2(uv*.37+vec2(13.71,7.19)));
}
vec4 variedWood(vec2 uv,vec2 dx,vec2 dy){
    vec4 a=textureGrad(woodMap,uv,dx,dy);
    if(gameMaterials<13)return a;
    // Source grain runs along V. No arbitrary rotation of the grain.
    const vec2 scale=vec2(.79,.617);
    float w=materialBlend(uv);
    if(w<.005)return a;
    vec4 b=textureGrad(woodMap,uv*scale+vec2(.381,.723),dx*scale,dy*scale);
    return mix(a,b,w);
}
vec4 variedPlaster(vec2 uv,float layer,vec2 dx,vec2 dy){
    vec4 a=textureGrad(roomMap,vec3(uv,layer),dx,dy);
    if(gameMaterials<13||layer!=1.)return a;
    // Rotate secondary isotropic plaster by 90 degrees; transform its
    // tangent-space normal back to the original surface coordinates.
    vec2 uv2=vec2(-uv.y,uv.x)*.731+vec2(.293,.817);
    vec2 dx2=vec2(-dx.y,dx.x)*.731,dy2=vec2(-dy.y,dy.x)*.731;
    float w=materialBlend(uv*1.7);
    if(w<.005)return a;
    vec4 b=textureGrad(roomMap,vec3(uv2,layer),dx2,dy2);
    vec2 n=b.rg*2.-1.;
    b.rg=vec2(n.y,-n.x)*.5+.5;
    return mix(a,b,w);
}
// Sample seamless world-space textures with explicit gradients for mip filtering.
// The three projected normal gradients are blended in world space, then projected
// onto the surface tangent plane. This avoids dependence on missing GLB UVs.
// P61: omit tiny triplanar weights continuously, then renormalize.
// Exactly flat faces sample just one axis. Texture derivatives are supplied
// by the caller, so divergent branches do not use implicit derivatives.
vec3 sparseWeights(vec3 n){
    vec3 w=n*n;w=w*w*w;
    w/=max(dot(w,vec3(1)),.0001);
    w*=smoothstep(vec3(.002),vec3(.008),w);
    return w/max(dot(w,vec3(1)),.0001);
}
vec4 sampleMaterial(highp sampler2D map,vec3 p,vec3 n,vec3 dx,vec3 dy,out vec3 grad){
    vec3 w;
    if(gameMaterials>=14)w=sparseWeights(n);
    else{w=pow(abs(n),vec3(6.));w/=max(dot(w,vec3(1.)),.0001);}
    vec4 x=vec4(.5,.5,0.,0.),y=x,z=x;
    if(gameMaterials<14||w.x>0.)x=textureGrad(map,p.zy,dx.zy,dy.zy);
    if(gameMaterials<14||w.y>0.)y=textureGrad(map,p.xz,dx.xz,dy.xz);
    if(gameMaterials<14||w.z>0.)z=textureGrad(map,p.xy,dx.xy,dy.xy);
    vec2 nx=x.rg*2.-1.,ny=y.rg*2.-1.,nz=z.rg*2.-1.;
    grad=w.x*vec3(0.,nx.y,nx.x)+w.y*vec3(ny.x,0.,ny.y)+w.z*vec3(nz.x,nz.y,0.);
    return w.x*x+w.y*y+w.z*z;
}
// Scanned veneer grain runs along source V; align it with table length
// or cabinet height. Explicit derivatives keep mip selection stable.
vec4 sampleScannedWood(vec3 p,vec3 n,vec3 dx,vec3 dy,bool vertical,out vec3 grad){
    vec3 w;
    if(gameMaterials>=14)w=sparseWeights(n);
    else{w=pow(abs(n),vec3(6.));w/=max(dot(w,vec3(1.)),.0001);}
    vec2 uvX=p.zy,uvY=p.zx,uvZ=vertical?p.xy:p.yx;
    vec2 dxZ=vertical?dx.xy:dx.yx,dyZ=vertical?dy.xy:dy.yx;
    vec4 x=vec4(.5,.5,0.,0.),y=x,z=x;
    if(gameMaterials<14||w.x>0.)x=variedWood(uvX,dx.zy,dy.zy);
    if(gameMaterials<14||w.y>0.)y=variedWood(uvY,dx.zx,dy.zx);
    if(gameMaterials<14||w.z>0.)z=variedWood(uvZ,dxZ,dyZ);
    vec2 nx=x.rg*2.-1.,ny=y.rg*2.-1.,nz=z.rg*2.-1.;
    grad=w.x*vec3(0.,nx.y,nx.x)+w.y*vec3(ny.y,0.,ny.x)+w.z*(vertical?vec3(nz.x,nz.y,0.):vec3(nz.y,nz.x,0.));
    return w.x*x+w.y*y+w.z*z;
}
// Screen-space hemisphere occlusion using reconstructed camera-space positions.
float screenAO(vec3 p,vec3 n){
    if(aoEnabled==0)return 1.;
    vec3 f=normalize(vec3(sin(yaw)*cos(pitch),sin(pitch),-cos(yaw)*cos(pitch)));
    vec3 r=normalize(cross(f,vec3(0,1,0))),u=cross(r,f);
    float z=dot(p-cameraEye,f);
    vec2 uv=gl_FragCoord.xy/viewportSize-jitterNdc*.5;
    float occ=0.,count=0.;
    for(int i=0;i<8;i++){
        float angle=float(i)*.78539816;
        vec2 dir=vec2(cos(angle),sin(angle));
        for(int j=1;j<=2;j++){
            float reach=projectMode==1&&projectFinish.x<-.5?(j==1?.033:.16):.18*float(j);
            vec2 q=uv+dir*(reach/max(z,.1)) / (2.*cameraTanHalf*vec2(aspect,1.));
            if(any(lessThan(q,vec2(0.)))||any(greaterThan(q,vec2(1.))))continue;
            float dep=texture(aoDepthMap,q).r;
            if(dep>=.999999)continue;
            float qz=cameraDepthB()/(cameraDepthA()-(dep*2.-1.));
            vec2 ndc=q*2.-1.;
            vec3 hit=cameraEye+qz*(f+cameraTanHalf*(r*ndc.x*aspect+u*ndc.y));
            vec3 d=hit-p;float dist=length(d);
            if(dist>.025&&dist<.65)occ+=max(dot(n,d/max(dist,.001))-.12,0.)*(1.-smoothstep(.15,.65,dist));
            count+=1.;
        }
    }
    return clamp(1.-2.4*occ/max(count,1.),.38,1.);
}
// Horizon-based AO (GTAO-style angular integration). This is a finite-radius
// screen-space approximation, not ray-traced ambient occlusion.
// Integrate cos(theta-gamma)*sin(theta) over a positive angular interval.
float aoPrimitive(float theta,float gamma){
    float st=sin(theta);
    return .5*cos(gamma)*st*st+sin(gamma)*(.5*theta-.25*sin(2.*theta));
}
float aoArc(float horizon,float gamma){
    float lo=max(0.,gamma-PI*.5);
    float hi=min(horizon,min(PI,gamma+PI*.5));
    return hi>lo?max(aoPrimitive(hi,gamma)-aoPrimitive(lo,gamma),0.):0.;
}
float horizonAO(vec3 p,vec3 n){
    if(aoEnabled==0)return 1.;
    vec3 eye=cameraEye;
    const float radius=.65;
    vec3 f=normalize(vec3(sin(yaw)*cos(pitch),sin(pitch),-cos(yaw)*cos(pitch)));
    vec3 right=normalize(cross(f,vec3(0,1,0))),up=cross(right,f);
    vec3 V=normalize(eye-p);
    float z=dot(p-eye,f);
    if(z<.04)return 1.;
    vec2 uv=gl_FragCoord.xy/viewportSize-jitterNdc*.5;
    ivec2 size=textureSize(aoDepthMap,0);
    vec2 sizeF=vec2(size);
    float visible=0.,full=0.;
    // P67: four stable azimuths, two sides, an extra near-contact tap.
    // Nearest actual depth texel is reconstructed at its own center.
    for(int i=0;i<4;i++){
        float angle=(float(i)+.5)*PI*.25;
        vec2 axis=vec2(cos(angle),sin(angle));
        vec3 T=right*axis.x+up*axis.y;
        T-=V*dot(T,V);
        float t2=dot(T,T);
        if(t2<1e-8)continue;
        T*=inversesqrt(t2);
        float nv=dot(n,V),nt=dot(n,T);
        float weight=length(vec2(nv,nt));
        if(weight<.001)continue;
        float gamma=atan(nt,max(nv,0.00001));
        float horizons[2];
        for(int side=0;side<2;side++){
            float signSide=side==0?-1.:1.;
            float maxCos=-1.;
            ivec2 lastPix=ivec2(-1);
            for(int j=0;j<4;j++){
                float s=float(j)/3.;
                float stepM=j==0?.045:.055+radius*.80*s*s;
                if(projectMode==1&&projectFinish.x<-.5)stepM=j==0?.033:.024+radius*.66*s*s;
                vec2 q=uv+signSide*axis*stepM/(max(z,.1)*(2.*cameraTanHalf*vec2(aspect,1.)));
                if(any(lessThanEqual(q,vec2(0)))||any(greaterThanEqual(q,vec2(1))))continue;
                ivec2 pix=clamp(ivec2(q*sizeF),ivec2(0),size-1);
                // Quantized taps can collapse at distance. Keep unique
                // depth samples rather than fetching the same texel twice.
                if(all(equal(pix,lastPix)))continue;
                lastPix=pix;
                float dep=texelFetch(aoDepthMap,pix,0).r;
                if(dep>=.999999)continue;
                float qz=cameraDepthB()/max(cameraDepthA()-(dep*2.-1.),.000001);
                vec2 ndc=(vec2(pix)+.5)/sizeF*2.-1.;
                vec3 hit=eye+qz*(f+cameraTanHalf*(right*ndc.x*aspect+up*ndc.y));
                vec3 delta=hit-p;
                float dist2=dot(delta,delta);
                if(dist2<.025*.025||dist2>=radius*radius)continue;
                float dist=sqrt(dist2);
                vec3 d=delta/dist;
                // Reject samples tangent to or below the receiving surface.
                float facing=dot(n,d);
                if(facing<=.04)continue;
                float normalWeight=smoothstep(.04,.18,facing);
                float fade=(1.-smoothstep(.22,radius,dist))*normalWeight;
                // A finite-distance occluder only partially raises the horizon.
                float c=mix(-1.,clamp(dot(V,d),-1.,1.),fade);
                maxCos=max(maxCos,c);
            }
            horizons[side]=acos(clamp(maxCos,-1.,1.));
        }
        visible+=weight*(aoArc(horizons[0],-gamma)+aoArc(horizons[1],gamma));
        full+=weight*(aoArc(PI,-gamma)+aoArc(PI,gamma));
    }
    return clamp(visible/max(full,.0001),.18,1.);
}
// P39: reconstruct a cached horizon integral on the receiving geometry.
// Use both normal and depth to avoid borrowing occlusion across silhouettes.
float cachedHorizonAO(vec3 p,vec3 n){
    if(cachedAoReady==0)return horizonAO(p,n);
    ivec2 sz=textureSize(cachedAoMap,0);
    vec2 uv=gl_FragCoord.xy/viewportSize-jitterNdc*.5;
    vec2 texel=uv*vec2(sz)-.5,fraction=fract(texel);
    ivec2 base=ivec2(floor(texel));
    vec3 forward=vec3(sin(yaw)*cos(pitch),sin(pitch),-cos(yaw)*cos(pitch));
    float z=dot(p-cameraEye,forward);
    float sum=0.,total=0.;
    for(int y=0;y<2;y++)for(int x=0;x<2;x++){
        ivec2 q=clamp(base+ivec2(x,y),ivec2(0),sz-1);
        float raw=texelFetch(aoDepthMap,q,0).r;
        if(raw>=.999999)continue;
        float qz=cameraDepthB()/max(cameraDepthA()-(raw*2.-1.),.000001);
        float dz=abs(qz-z);
        if(dz>max(.04,.04*z))continue;
        vec4 packedAo=texelFetch(cachedAoMap,q,0);
        float nd=max(dot(n,normalize(packedAo.rgb*2.-1.)),0.);
        if(nd<.80)continue;
        float spatial=(x==0?1.-fraction.x:fraction.x)*(y==0?1.-fraction.y:fraction.y);
        float w=spatial*exp(-dz/max(.025,.025*z))*pow(nd,12.);
        sum+=w*packedAo.a;total+=w;
    }
    // When no representative texel belongs to this surface, fall back
    // to the original per-fragment integral instead of losing thin contacts.
    return total>.10?clamp(sum/total,.18,1.):horizonAO(p,n);
}
// Trilinear interpolation in a coefficient-separated 3D texture.
// The half-texel inset prevents interpolation into neighboring coefficient blocks.
vec4 probe(vec3 p,int coeff){
    vec3 q=clamp((p-vec3(-2.30,.18,-1.78))/vec3(4.60,2.34,3.56),0.,1.);
    vec3 uv=(q*vec3(8,4,6)+.5)/vec3(9,5,7);
    uv.x=(uv.x+float(giScene*8+coeff))/16.;
    return texture(giVolume,uv);
}
vec3 probeGroup(vec3 p,vec3 n,int g,out float confidence){
    int k=g*4;
    vec4 c=probe(p,k);
    vec3 irradiance=c.rgb+n.x*probe(p,k+1).rgb+n.y*probe(p,k+2).rgb+n.z*probe(p,k+3).rgb;
    confidence=c.a;
    return max(irradiance/max(c.a,.001),vec3(0));
}
// P44: probe-distance moments, visibility-weighted trilinear interpolation.
// Use a narrow directional kernel baked from the same scene geometry.
vec2 probeOct(vec3 d){
    d/=max(abs(d.x)+abs(d.y)+abs(d.z),1e-6);
    vec2 uv=d.xy;
    if(d.z<0.)uv=(1.-abs(uv.yx))*mix(vec2(-1),vec2(1),greaterThanEqual(uv,vec2(0)));
    return uv*.5+.5;
}
vec4 probeAt(ivec3 cell,int k){
    int group=giCombinedMode>0?(giCombinedMode-1)*8+giScene*4+k:giScene*8+k;
    return texelFetch(giVolume,ivec3(cell.x+group*9,cell.y,cell.z),0);
}
float probeVisibility(ivec3 cell,vec3 delta){
    float distance=length(delta);
    if(distance<.04)return 1.;
    vec2 oct=probeOct(delta/distance);
    vec2 tile=vec2(float(cell.x),float(giScene*35+cell.z*5+cell.y))*8.;
    // Inset the tile to avoid interpolating into the next probe.
    vec2 uv=(tile+clamp(oct*8.,vec2(.5),vec2(7.5)))/vec2(72.,560.);
    vec2 moments=texture(giVisibilityMap,uv).rg;
    float variance=max(moments.y-moments.x*moments.x,.0025);
    float excess=max(distance-moments.x-.08,0.);
    float probability=variance/(variance+excess*excess);
    return probability*probability*probability;
}
// P81 tetrahedral interpolation: at most four nonzero vertices,
 // preserves affine fields and continuous weights across cell boundaries.
float tetraWeight(vec3 f,ivec3 corner){
    float lower=1.,upper=0.;
    for(int k=0;k<3;k++){
        if(corner[k]==1)lower=min(lower,f[k]);
        else upper=max(upper,f[k]);
    }
    return max(lower-upper,0.);
}
vec3 visibleProbeGI(vec3 p,vec3 n,out float confidence){
    const vec3 lo=vec3(-2.30,.18,-1.78),span=vec3(4.60,2.34,3.56),steps=vec3(8,4,6);
    vec3 q=clamp((p-lo)/span,0.,1.)*steps;
    ivec3 base=min(ivec3(floor(q)),ivec3(7,3,5));
    vec3 f=q-vec3(base);
    vec3 sum=vec3(0);float total=0.;
    for(int z=0;z<2;z++)for(int y=0;y<2;y++)for(int x=0;x<2;x++){
        ivec3 cell=base+ivec3(x,y,z);
        float w=giFast==1?tetraWeight(f,ivec3(x,y,z)):(x==0?1.-f.x:f.x)*(y==0?1.-f.y:f.y)*(z==0?1.-f.z:f.z);
        if(w<.001)continue;
        vec4 c=probeAt(cell,0);
        if(c.a<.5)continue;
        vec3 center=lo+vec3(cell)/steps*span;
        vec3 delta=p-center;
        w*=probeVisibility(cell,delta);
        if(w<.001)continue;
        vec3 value=c.rgb+n.x*probeAt(cell,1).rgb+n.y*probeAt(cell,2).rgb+n.z*probeAt(cell,3).rgb;
        if(giCombinedMode==0){
            value*=dayScale;
            if(lampOn==1)value+=probeAt(cell,4).rgb+n.x*probeAt(cell,5).rgb+n.y*probeAt(cell,6).rgb+n.z*probeAt(cell,7).rgb;
        }
        sum+=w*max(value,vec3(0));total+=w;
    }
    confidence=total;
    return sum/max(total,.001);
}
// Box-projected static reflection probes. Blend neighboring x positions.
// Projection corrects the room envelope, not individual furniture surfaces.
// P51: a single box projection per reflection ray. Day/lamp layers
// share the exact same projected direction and texture coordinates.
vec3 probeBoxHit(vec3 p,vec3 r){
    const vec3 lo=vec3(-2.5,0.,-2.),hi=vec3(2.5,2.7,2.);
    vec3 origin=clamp(p,lo+.001,hi-.001);
    vec3 safe=mix(vec3(-1.),vec3(1.),greaterThanEqual(r,vec3(0.)))*max(abs(r),vec3(.00001));
    vec3 wall=mix(lo,hi,greaterThanEqual(r,vec3(0.)));
    vec3 distance=(wall-origin)/safe;
    float t=min(distance.x,min(distance.y,distance.z));
    return clamp(origin+r*max(t,.001),lo,hi);
}
vec3 reflectProbeAt(vec3 hit,float lod,int i){
    vec3 d=normalize(hit-vec3(float(i)*1.5-1.5,1.3,.4));
    vec2 uv=vec2(atan(d.x,d.z)/(2.*PI)+.5,acos(clamp(d.y,-1.,1.))/PI);
    // Combined mip chains retain the original spatial and roughness
    // interpolation. The only approximation is FP16 rounding at bake time.
    if(reflectionCombinedMode>0){
        float layer=float((reflectionCombinedMode-1)*6+reflectionScene*3+i);
        return textureLod(reflectionMap,vec3(uv,layer),lod).rgb;
    }
    float layer=float(reflectionScene*6+i);
    vec3 result=dayScale*textureLod(reflectionMap,vec3(uv,layer),lod).rgb;
    if(lampOn==1)result+=textureLod(reflectionMap,vec3(uv,layer+3.),lod).rgb;
    return result;
}
vec3 reflectionRadiance(vec3 p,vec3 r,float rough){
    float cell=clamp((p.x+1.5)/1.5,0.,2.);
    int i=min(int(floor(cell)),1);
    float blend=cell-float(i);
    // P86: broad, low-frequency reflections can use one local probe
    // away from a smooth transition region. Keep glossy and reference
    // paths unchanged; SSR is not requested by the fast GI budget.
    if(giFast==1){
        float broad=smoothstep(.55,.80,rough);
        blend=mix(blend,smoothstep(.30,.70,blend),broad);
    }
    vec3 hit=probeBoxHit(p,r);
    float lod=clamp(rough,0.,1.)*4.;
    // Exactly zero-weight probes need no texture lookup.
    if(blend<=0.)return reflectProbeAt(hit,lod,i);
    if(blend>=1.)return reflectProbeAt(hit,lod,i+1);
    return mix(reflectProbeAt(hit,lod,i),reflectProbeAt(hit,lod,i+1),blend);
}
// Analytic approximation to split-sum GGX integration (not an exact BRDF LUT).
vec2 envBRDF(float rough,float nv){
    vec4 r=rough*vec4(-1.,-.0275,-.572,.022)+vec4(1.,.0425,1.04,-.04);
    float a004=min(r.x*r.x,exp2(-9.28*nv))*r.x+r.y;
    return vec2(-1.04,1.04)*a004+r.zw;
}
vec2 octEncode(vec3 n){
    n/=max(abs(n.x)+abs(n.y)+abs(n.z),1e-6);
    vec2 v=n.xy;
    if(n.z<0.)v=(1.-abs(v.yx))*mix(vec2(-1),vec2(1),greaterThanEqual(v,vec2(0)));
    return v*.5+.5;
}
float projectHashCell(vec2 p){return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453);}
// Same P91 scanned plank material, expressed in the project's measured UVs.
// Invert the exact two-rectangle herringbone motif from herringbone_layout.dart.
// Two columns and one candidate row per orientation cover the whole field.
// Coordinates are measured metres, before texture variation.
vec2 herringboneBoard(vec2 p,vec2 dims,out vec2 id,out mat2 axes){
    const float k=.7071067811865475;
    float r=dims.x*k,q=dims.y*k;
    float col0=floor(p.x/(2.*r));
    for(int c=0;c<2;c++){
        float col=col0+float(c),x=p.x-col*2.*r;
        for(int side=0;side<2;side++){
            float row;vec2 local;
            if(side==0){
                row=floor((p.y-x)/(2.*q));
                float y=p.y-row*2.*q;
                local=vec2(x+y,y-x)*k;
                axes=mat2(k,-k,k,k);
            }else{
                float xx=x-(r-q);
                row=floor((p.y+x-2.*(r-q))/(2.*q));
                float yy=p.y-row*2.*q-(r-q);
                local=vec2(xx-yy,xx+yy)*k;
                axes=mat2(k,k,-k,k);
            }
            vec2 uv=local/dims;
            if(all(greaterThanEqual(uv,vec2(-.00001)))&&all(lessThanEqual(uv,vec2(1.00001)))){
                id=vec2(col*2.+float(side),row);
                return clamp(uv,vec2(0.),vec2(.999999));
            }
        }
    }
    // Only roundoff exactly on a joint should reach this fallback.
    axes=mat2(1.);id=floor(p/dims);return fract(p/dims);
}
void projectBoard(vec2 uv,vec2 dims,float stagger,bool herringbone,out vec2 board,out vec2 id,out vec2 texUV,out vec2 flip,out vec2 span,out mat2 axes){
    axes=mat2(1.);
    if(herringbone)board=herringboneBoard(uv,dims,id,axes);
    else{board=uv/dims;board.x-=floor(board.y)*stagger;id=floor(board);}
    span=vec2(mix(.69,.94,projectHashCell(id+vec2(31.,11.))),mix(.68,.92,projectHashCell(id+vec2(9.,53.))));
    flip=mix(vec2(-1.),vec2(1.),greaterThan(vec2(projectHashCell(id+vec2(3.,41.)),projectHashCell(id+vec2(17.,29.))),vec2(.5)));
    texUV=fract(board)*span*flip+vec2(projectHashCell(id),projectHashCell(id+vec2(19.,7.)));
}
vec3 projectBoardTint(vec2 id){
    float tint=projectHashCell(id+vec2(23.,71.))-.5;
    return mix(.89,1.10,projectHashCell(id))*vec3(1.+.075*tint,1.+.025*tint,1.-.065*tint);
}
vec3 ceramic(vec3 albedo,vec2 cell,vec2 local,vec2 dims,float footprint,float seam,out float rough);
vec3 projectFinishColor(vec3 a,out float rough,out float relief){

    rough=projectFinish.x<-.5?clamp(projectFinish.y,.045,1.):.68;relief=0.;
    if(projectFinish.x<.5||projectFinish.x>1.5)return a;
    vec2 size=max(projectFinish.yz,vec2(.005));
    vec2 uv=refUV/size;
    uv.x-=floor(uv.y)*projectStagger;
    vec2 cell=floor(uv);
    vec2 local=fract(uv);
    vec2 edge=min(local,1.-local)*size;
    vec2 width=max(fwidth(refUV),vec2(.0001));
    float grout=projectFinish.w*.5;
    vec2 line=vec2(1.)-smoothstep(vec2(grout)-width,vec2(grout)+width,edge);
    float seam=max(line.x,line.y);
    if(projectTopView==1&&projectFinish.x<1.5){
        // A measured grout joint may be subpixel in a whole-apartment view.
        // Keep a readable minimum screen footprint without changing its size.
        vec2 visibleWidth=max(vec2(grout),width*.65);
        seam=max((1.-smoothstep(visibleWidth*.35,visibleWidth+width,edge)).x,
                 (1.-smoothstep(visibleWidth*.35,visibleWidth+width,edge)).y);
    }
    vec2 shoulder=1.-smoothstep(vec2(grout)-width,vec2(grout+.0016)+width,edge);
    relief=-.00052*seam-.00048*max(shoulder.x,shoulder.y);
    return ceramic(a,cell,local,size,max(width.x,width.y),seam,rough);
}
// Match the CPU atlas projection exactly. Sample only completed tiles;
// preserve a graceful fallback while the static atlas is generated.
float projectWindowShadow(int i,vec3 p,vec3 n,vec3 planeNormal){
    vec4 c=projectWindowCenter[i],w=projectWindowAxis[i];
    vec3 wn=vec3(-w.y,0.,w.x);
    float side=dot(p-c.xyz,wn)>=0.?1.:-1.;
    int tile=i*2+(side<0.?1:0);
    if(tile>=projectShadowTiles)return 1.;
    vec3 origin=c.xyz+wn*side*(c.w+.025);
    // The nearest stored texel represents a different light ray. On a
    // sloped surface, comparing all taps with a single receiver depth
    // produces alternating false shadows ("shadow acne").
    vec3 lightForward=wn*side,lightRight=vec3(w.x,0.,w.y);
    vec3 d=p+planeNormal*.004-origin;
    float z=dot(d,lightForward);
    if(z<=.035)return 1.;
    vec2 uv=vec2(dot(d,lightRight),d.y)*(.09/z)+.5;
    if(any(lessThan(uv,vec2(.004)))||any(greaterThan(uv,vec2(.996))))return 1.;
    vec2 offset=vec2(float(tile%4),float(tile/4));
    vec2 pixel=uv*512.-.5,base=floor(pixel),blend=fract(pixel);
    float lit=0.;
    float plane=dot(planeNormal,d);
    // Stationary receiver-plane tent. Motion retains bilinear four-tap PCF.
    bool soft=motionShadow==0&&softWindow!=0;
    // uv is inside [0.004,0.996], so the entire 4x4 footprint lies
    // inside this 512 tile. Fetch the exact same texel centres, no atlas bleed.
    float totalWeight=0.;
    ivec2 originPixel=ivec2(offset)*512+ivec2(base);
    vec2 slope=vec2(dot(planeNormal,lightRight),planeNormal.y);
    float normalF=dot(planeNormal,lightForward);
    int lo=soft?-1:0,hi=soft?3:2;
    for(int y=lo;y<hi;y++)for(int x=lo;x<hi;x++){
        vec2 ij=vec2(float(x),float(y));
        vec2 q=(base+ij+.5)/512.;
        vec2 screen=(q-.5)/.09;
        float denominator=normalF+dot(screen,slope);
        float receiverZ=z;
        if(abs(denominator)>.0001){
            float intersection=plane/denominator;
            // Do not extrapolate an almost tangent plane across the room.
            if(intersection>.035&&abs(intersection-z)<max(.035,z*.08))receiverZ=intersection;
        }
        float depth=.5*(1.0011673476-.0700408572/receiverZ)+.5;
        float stored=texelFetch(shadowAtlas,originPixel+ivec2(x,y),0).r;
        float weight=mix(1.-blend.x,blend.x,ij.x)*mix(1.-blend.y,blend.y,ij.y);
        if(soft){
            vec2 tent=max(vec2(0.),vec2(2.)-abs(ij-blend));
            weight=tent.x*tent.y;
        }
        totalWeight+=weight;
        lit+=weight*step(depth-.00007,stored);
    }
    return lit/max(totalWeight,.001);
}

// A physical-scale veneer scan, with a much lighter response on authored PBR.
void veneer(vec2 uv, bool authored, float footprint,inout vec3 albedo,inout float rough){
    vec2 q=uv*(authored?vec2(1.):vec2(.79,2.38));
    float lod=clamp(log2(max(footprint*1219.,1.)),0.,9.);
    vec4 texel=roomMapsReady==1?textureLod(roomMap,vec3(q,0.),lod):vec4(.5,.5,.5,.57);
    float grain=texel.b-.5;
    float pore=(texel.a-.57);
    albedo*=1.+grain*(authored?.19:1.06);
    rough=clamp(rough+(authored?.08:.34)*pore-.075*grain,.19,.91);
}
// Desynchronise the stone pattern at each cut while preserving the joint pitch.
vec3 ceramic(vec3 albedo,vec2 cell,vec2 local,vec2 dims,float footprint,float seam,out float rough){
    float seed=projectHashCell(cell);
    vec2 uv=local*dims*.82+vec2(seed,fract(19.7*seed));
    float lod=clamp(log2(max(420.*footprint,1.)),0.,9.);
    vec4 mineral=roomMapsReady==1?textureLod(roomMap,vec3(uv,1.),lod):vec4(.5);
    float body=.962+.076*seed+.24*(mineral.b-.5);
    rough=mix(clamp(.365+.16*(mineral.a-.5)+.055*(seed-.5),.29,.53),.88,seam);
    return mix(albedo*body,mix(albedo*.63,vec3(.55,.53,.49),.42),seam);
}
// Reserved GLB material tags: (0,1] fabric, 1.25 timber, 1.5 glaze.
void detailFinish(vec3 p,float tag,float footprint,inout vec3 a,inout vec3 n,inout float rough,float metal){
    float fade=1.-smoothstep(.0007,.0025,footprint);
    if(tag>0.&&tag<=1.){
        vec3 axis=abs(n.y)<.8?vec3(0,1,0):vec3(0,0,1);
        vec3 t=normalize(cross(axis,n)),b=cross(n,t);
        float fibre=sin(3450.*p.x+3030.*p.z+93.*p.y);
        float weft=sin(2870.*p.y+3210.*p.z-52.*p.x);
        float mottling=sin(21.*p.x+9.*p.z)*sin(11.*p.y-16.*p.z);
        a*=1.+.024*mottling+.071*fibre*weft*fade;
        n=normalize(n+fade*.096*(t*fibre+b*weft));
        rough=clamp(rough+.04*weft*fade,.56,.98);
    }else if(abs(tag-1.5)<.02){
        rough=clamp(.83*rough,.12,.32);
    }else if(metal>.5){
        rough=clamp(rough*(1.+.09*sin(1670.*p.y+18.*p.x)*fade),.045,1.);
    }
}
void main(){
#ifndef PLAN_EDITOR
    ssrNormal=vec4(0);ssrResponse=vec4(0);giGuide=vec4(0);
#endif
    vec3 p=worldPos,n=normalize(worldNormal),a=albedo;
#ifndef PLAN_EDITOR
    if(projectMode==1&&mirrorMode==1&&dot(p.xz-mirrorPlane.xy,mirrorPlane.zw)<.006)discard;
    if(projectMode==1&&mirrorMode==2&&projectFinish.x<-.5&&projectStagger>1.8
       &&abs(dot(p.xz-mirrorPlane.xy,mirrorPlane.zw))<.035){
        vec2 tc=gl_FragCoord.xy/viewportSize;
        vec3 imageColor=texture(planarMap,vec2(1.-tc.x,tc.y)).rgb;
        if(linearHDR==1){
            vec3 u=pow(imageColor,vec3(2.2));
            vec3 b=.03-.59*u;
            imageColor=(-b+sqrt(b*b+.56*u*(2.51-2.43*u)))/(2.*(2.51-2.43*u));
        }
        color=vec4(.94*imageColor+vec3(.009,.011,.012),1.);return;
    }
#endif
    if(projectElevationView==1){
        float u=dot(p.xz-elevationFrame.xy,elevationFrame.zw);
        if(abs(u)>elevationBounds.x*.5||p.y<-.001||p.y>elevationBounds.y+.001)discard;
    }
    if(!gl_FrontFacing)n=-n;
    if(dot(n,cameraEye-p)<0.)n=-n;
#ifdef PLAN_EDITOR
    {
#else
    if(projectMode==1){
#endif
        if(projectFinish.x< -2.5){
            vec3 view=normalize(cameraEye-p);
            float edge=pow(1.-clamp(dot(n,view),0.,1.),5.);
            float fresnel=.042+.958*edge;
            float amount=clamp(projectStagger,.02,.96);
            bool veil=projectFinish.y>.975;
            vec3 ray=reflect(-view,n);
            vec3 mirror=mix(vec3(.14,.125,.11),vec3(.78,.89,1.08),.5+.5*ray.y)*dayScale;
            for(int i=0;i<8;i++){
                if(i>=projectWindowCount)break;
                vec3 r=projectWindowCenter[i].xyz-p;
                float alignment=clamp(dot(ray,r*inversesqrt(max(dot(r,r),.001))),0.,1.);
                mirror+=vec3(.92,1.,1.09)*dayScale*pow(alignment,64.);
            }
            float opacity=veil?amount:amount+(1.-amount)*fresnel;
            mirror+=.12*vec3(.75,.82,.96)*dayScale*smoothstep(.82,.99,edge);
            vec3 trans=veil?a*mix(.36,.86,dayScale):mix(a*.39,mirror,fresnel/max(opacity,.01));
            color=vec4(linearHDR==1?trans:pow(filmic(trans),vec3(1./2.2)),opacity);
            return;
        }
        if(projectTexturesReady==1&&projectFinish.x< -1.5)a*=texture(referenceBase,vec3(refUV,projectFinish.w)).rgb;
        float rough,relief; vec3 original=clamp(a,0.,1.); a=projectFinishColor(original,rough,relief);
        float metal=projectFinish.x<-.5?clamp(projectFinish.z,0.,1.):0.;
        float materialAO=1.;
        vec3 geom=n,dx=dFdx(p),dy=dFdy(p),r1=cross(dy,n),r2=cross(n,dx);
        if(projectFinish.x< -1.5){
            vec3 uvw=vec3(refUV,projectFinish.w);
            if(projectOrmReady==1){
                vec3 orm=texture(referenceOrm,uvw).rgb;
                materialAO=orm.r;rough=clamp(rough*orm.g,.045,1.);metal=clamp(metal*orm.b,0.,1.);
            }
            if(projectNormalReady==1){
                vec2 ux=dFdx(refUV),uy=dFdy(refUV);
                float uvDet=ux.x*uy.y-ux.y*uy.x;
                if(abs(uvDet)>1e-10){
                    vec3 tangent=(dx*uy.y-dy*ux.y)*sign(uvDet);
                    vec3 bitangent=(dy*ux.x-dx*uy.x)*sign(uvDet);
                    tangent-=n*dot(n,tangent);
                    if(dot(tangent,tangent)>1e-12){
                        tangent=normalize(tangent);
                        vec3 b=cross(n,tangent)*sign(dot(cross(n,tangent),bitangent));
                        vec3 nm=texture(referenceNormal,uvw).rgb*2.-1.;
                        vec3 mapped=tangent*nm.x+b*nm.y+n*nm.z;
                        if(dot(mapped,mapped)>1e-8&&dot(mapped,geom)>.1)n=normalize(mapped);
                    }
                }
            }
        }
        if(projectFinish.x<-.5&&abs(projectStagger-1.25)<.02)
            veneer(refUV,projectFinish.x< -1.5,max(length(dx),length(dy)),a,rough);
        float det=dot(dx,r1);
        if(projectFinish.x>.5&&projectFinish.x<1.5&&abs(det)>1e-9)n=normalize(abs(det)*n-sign(det)*(dFdx(relief)*r1+dFdy(relief)*r2));
        if(projectFinish.x>1.5){
            vec2 dims=max(projectFinish.yz,vec2(.005)),board,id,uv,flip,span;
            mat2 axes;projectBoard(refUV,dims,projectStagger,projectFinish.x>2.5,board,id,uv,flip,span,axes);
            vec2 ux=dFdx(refUV),uy=dFdy(refUV);
            vec4 scan=roomMapsReady==1?textureGrad(roomMap,vec3(uv,0.),(axes*ux)/dims*span*flip,(axes*uy)/dims*span*flip):vec4(.5,.5,.5,.58);
            vec2 local=fract(board),edge=min(local,1.-local)*dims;
            vec2 width=clamp(abs(axes*ux)+abs(axes*uy),vec2(.0018),vec2(.035));
            vec2 bevel=clamp(edge/width,0.,1.),smoothEdge=bevel*bevel*(3.-2.*bevel);
            a=original*projectBoardTint(id)*mix(.72,1.,smoothEdge.x*smoothEdge.y)*
                (roomScanReady==1?.5+scan.b:mix(.65,1.35,scan.b));
            vec2 xy=(scan.rg*2.-1.)*flip;
            float nz=sqrt(max(1.-dot(xy,xy),.01));
            rough=clamp(scan.a+.085*(1.-nz)+.055*(scan.b-.5),.28,.98);
            vec2 slope=.00045*6.*bevel*(1.-bevel)/width*
                mix(vec2(1.),vec2(-1.),greaterThan(local,vec2(.5)))*smoothEdge.yx;
            float uvDet=ux.x*uy.y-ux.y*uy.x;
            if(abs(uvDet)>1e-10){
                vec3 t=(dx*uy.y-dy*ux.y)*sign(uvDet);
                vec3 b=(dy*ux.x-dx*uy.x)*sign(uvDet);
                t-=geom*dot(geom,t);b-=geom*dot(geom,b);
                if(dot(t,t)>1e-12&&dot(b,b)>1e-12){
                    vec2 localNormal=transpose(axes)*(xy-slope);
                    vec3 mapped=geom*nz+normalize(t)*localNormal.x+normalize(b)*localNormal.y;
                    if(dot(mapped,geom)>.1)n=normalize(mapped);
                }
            }
        }
        // P91 room scan layer 1, with the selected project color retained.
        // Paint uses the same source with less relief and contrast.
        if(projectFinish.x>.1&&projectFinish.x<.4){
            float strength=clamp(projectFinish.y,0.,1.);
            rough=mix(.78,.88,strength);
            if(roomMapsReady==1){
                vec3 tangent=abs(geom.y)>.8?vec3(1,0,0):normalize(cross(vec3(0,1,0),geom));
                vec3 bitangent=abs(geom.y)>.8?vec3(0,0,1):vec3(0,1,0);
                float scale=roomScanReady==1?.5:1./.45;
                vec2 uv=vec2(dot(p,tangent),dot(p,bitangent))*scale;
                vec2 ux=vec2(dot(dx,tangent),dot(dx,bitangent))*scale;
                vec2 uy=vec2(dot(dy,tangent),dot(dy,bitangent))*scale;
                vec4 scan=variedPlaster(uv,1.,ux,uy);
                float broad=noise2(uv*.51+vec2(7.7,11.3));
                float grain=roomScanReady==1?.5+scan.b:mix(.65,1.35,scan.b);
                a=original*mix(1.,grain*mix(.976,1.024,broad),strength);
                vec2 xy=(scan.rg*2.-1.)*strength*mix(.68,1.08,strength);
                float nz=sqrt(max(1.-dot(xy,xy),.01));
                vec3 mapped=geom*nz+tangent*xy.x+bitangent*xy.y;
                if(dot(mapped,geom)>.1)n=normalize(mapped);
                rough=clamp(mix(.78,scan.a+.052*(broad-.5)+.16*(1.-nz)+.07*(grain-1.),strength),.28,.98);
            }
        }
        vec3 v=projectElevationView==1?vec3(elevationBounds.z,0,elevationBounds.w):projectTopView==1?vec3(0,1,0):normalize(cameraEye-p),l=normalize(vec3(-.6,1.,.4));
#ifdef PLAN_EDITOR
        // Only the presentation lighting below is needed by the fixed camera.
        float ao=1.;
        vec2 br=envBRDF(rough,max(dot(n,v),.001));
        vec3 spec=clamp(mix(vec3(.04),a,metal)*br.x+br.y,0.,1.)*.22;
        vec3 lit=vec3(0.);
#else
        vec3 face=cross(dx,dy);
        vec3 planeNormal=dot(face,face)>1e-14?normalize(face):geom;
        if(dot(planeNormal,geom)<0.)planeNormal=-planeNormal;
        float ao=aoEnabled==0||aoMode==2?1.:cachedAoReady==1&&aoMode==3?cachedHorizonAO(p,geom):aoMode>=1?horizonAO(p,geom):screenAO(p,geom);
        if(isnan(ao)||isinf(ao))ao=1.;
        ao=pow(clamp(ao,0.,1.),1.18);
        vec3 f0=mix(vec3(.04),a,metal);
        vec2 br=envBRDF(rough,max(dot(n,v),.001));
        // Approximate window irradiance in realtime; the photo path below
        // samples the same apertures with actual BVH visibility.
        float fuzz=projectFinish.x<-.5&&projectStagger<=1.?max(0.,projectStagger):0.;
        if(projectFinish.x<-.5&&motionShadow==0)
            detailFinish(p,projectStagger,max(length(dx),length(dy)),a,n,rough,metal);
        float indirectLamp=0.;
        if(fuzz>0.)rough=max(rough,mix(.58,.82,clamp(fuzz,0.,1.)));
        float glow=0.;
        if(projectFinish.x<-.5&&projectStagger<0.&&projectStagger>=-16.){
            for(int j=0;j<16;j++){
                if(j>=projectLampCount)break;
                if(abs(projectLampDirection[j].w+projectStagger)<.25){glow=1.;break;}
            }
        }
        vec3 windowColor=mix(vec3(6.,3.7,2.4),vec3(4.5,5.,5.6),smoothstep(.10,.96,dayScale));
        vec3 reflection=reflect(-v,n);
        vec3 windowSpec=vec3(0);
        vec3 artificial=vec3(0);
        vec3 direct=vec3(0);float windowBounce=0.;
        vec3 sun=normalize(vec3(-.44,dayScale>.8?.65:.28,-.85));
        float shaft=0.;
        for(int i=0;i<8;i++){
            if(i>=projectWindowCount)break;
            vec4 c=projectWindowCenter[i],w=projectWindowAxis[i];
            vec3 delta=c.xyz-p;float d2=max(dot(delta,delta),.09);
            vec3 dir=delta*inversesqrt(d2),wn=vec3(-w.y,0.,w.x);
            float area=4.*w.z*w.w;
            float weight=min(2.5,area*abs(dot(wn,dir))/(d2+area*.5));
            float visible=projectWindowShadow(i,p,geom,planeNormal);
            if(visible<.001)continue;
            // A window covers a solid angle. Broaden the specular lobe
            // instead of treating its entire radiance as one pin-point light.
            float extent=area/(area+3.141593*d2);
            float areaRough=projectFinish.x<-.5?sqrt(sqrt(min(1.,rough*rough*rough*rough+.32*extent))):rough;
            vec3 responseWindow=brdf(n,v,dir,a,areaRough,metal);
            if(fuzz>0.)responseWindow+=fibreSheen(n,v,dir,a,.70,fuzz);
            direct+=responseWindow*windowColor*weight*visible;
            float denom=dot(wn,sun);
            if(dayScale>.3&&abs(denom)>.02&&dot(n,sun)>0.){
                float q=dot(delta,wn)/denom;
                vec3 rel=q*sun-delta;
                float fall=min(w.z-abs(dot(rel.xz,w.xy)),w.w-abs(rel.y));
                if(q>.03&&fall>-.06)
                    shaft=max(shaft,smoothstep(-.014-.012*q,.014+.012*q,fall)*visible);
            }
            if(rough<.76&&motionShadow==0&&dot(n,dir)>0.){
                float facing=dot(reflection,wn);
                float t=dot(delta,wn)/(abs(facing)>.001?facing:.001);
                vec3 hit=t*reflection-delta;
                float spread=.02+rough*rough*abs(t);
                vec2 edgeDist=abs(vec2(dot(hit.xz,w.xy),hit.y))-w.zw;
                float mask=1.-smoothstep(-spread,spread,max(edgeDist.x,edgeDist.y));
                if(t>0.&&abs(facing)>.001)windowSpec+=mask*visible*(1.-rough)*windowColor*.18;
            }
            windowBounce+=weight*mix(.18,1.,visible);
        }
        if(shaft>.001)direct+=shaft*brdf(n,v,sun,a,rough,metal)*mix(vec3(5.,2.2,1.),vec3(4.,3.55,2.77),smoothstep(.62,1.,dayScale));
        // Measured point fixtures. Realtime uses distance and directional falloff;
        // the photo integrator additionally traces occlusion rays.
        for(int i=0;i<16;i++){
            if(i>=projectLampCount)break;
            if(projectFinish.x<-.5&&abs(100.+projectLampDirection[i].w+projectStagger)<.25)continue;
            vec4 source=projectLampPosition[i];vec3 delta=source.xyz-p;
            float d2=max(dot(delta,delta),.025);
            if(source.w/(d2+.18)<.018||lampBlocked(p,delta))continue;
            vec3 dir=delta*inversesqrt(d2);
            float beam=.085+.915*pow(max(dot(-dir,projectLampDirection[i].xyz),0.),1.85);
            indirectLamp+=source.w/(d2+1.6)*(.036+.048*beam);
            if(dot(n,dir)<=0.)continue;
            vec3 lampTerm=brdf(n,v,dir,a,max(rough,.15),metal);
            if(fuzz>0.)lampTerm+=fibreSheen(n,v,dir,a,.70,fuzz);
            artificial+=lampTerm*lampTint*objectLight(p,delta)*(source.w*beam/(d2+.18))*mix(.65,1.,ao);
        }
        // Neutral diffuse fill for the realtime approximation only. The photo
        // path still integrates actual window light; the GI guide below uses
        // this exact baseline rather than applying a second exposure boost.
        vec3 ambient=a*(1.-metal)*(.145+.19*clamp(windowBounce,0.,1.5))*mix(.55,1.,ao)*mix(.65,1.,materialAO);
        if(projectFinish.x<-.5){
            float rim=1.-clamp(dot(n,v),0.,1.);
            ambient*=mix(.48,1.,ao)*(.94+.12*geom.y);
            ambient+=mix(a,vec3(.8),.28)*fuzz*rim*rim*.39*ao;
        }
        // Store the very same indirect BRDF response used in the HDR base.
        // The shared SSR pass replaces only this term, never direct lighting.
        vec3 response=clamp(max(f0*br.x+br.y,vec3(0))*mix(ao,1.,1.-rough),0.,1.);
        // The SSR resolve replaces only its uniform .22 baseline.
        vec3 spec=response*.22+response*min(windowSpec,vec3(1.2));
        vec3 floorBounce=vec3(1.,.83,.63)*max(-geom.y,0.);
        ambient+=a*(1.-metal)*(.029*floorBounce+.017*vec3(1.,.94,.88))*ao*min(1.,windowBounce);
        if(ssrOutput==1&&rough<.65){
            ssrNormal=vec4(octEncode(n),rough,1.);
            ssrResponse=vec4(response,1.);
        }
        // The shared SSGI resolve replaces a fraction of this approximate
        // diffuse ambient term with local transport from visible geometry.
        // Match the P91 RGB332 receiver and sqrt RGB baseline guide exactly.
        if(giOutput==1){
            vec3 diffuse=clamp(a*(1.-metal)*mix(.65,1.,materialAO),0.,1.);
            vec3 q=floor(diffuse*vec3(7,7,3)+.5);
            float packedDiffuse=q.x*32.+q.y*4.+q.z;
            giGuide=vec4(sqrt(clamp(ambient*dayScale*.25,0.,1.)),packedDiffuse/255.);
        }
        artificial+=min(.29,indirectLamp)*a*(1.-metal)*lampTint*mix(.47,1.,ao);
        vec3 lit=dayScale*(ambient+spec+direct+(projectWindowCount==0?.75:0.)*brdf(n,v,l,a,rough,metal))+artificial+glow*3.8*lampTint;
        if(projectFinish.x<-.5&&projectStagger== -65.)lit+=a*vec3(.32,.276,.218);
        if(projectFinish.x<-.5&&projectStagger== -66.)lit+=vec3(3.2,2.65,1.93);
#endif
        // Presentation lighting is exclusive to the cutaway plan; the interior
        // walk and photo retain measured daylight and the actual materials.
        if(projectPlanView==1){
            vec3 key=normalize(vec3(-.6,1.,.4)),fill=normalize(vec3(.8,.65,-.5));
            lit=a*(1.-metal)*(.34+.22*max(dot(n,fill),0.))*mix(.48,1.,ao)*materialAO
                +1.25*brdf(n,v,key,a,rough,metal)+.28*spec;
        }
        // Isolated invalid BRDF values must not turn a whole surface black.
        if(any(isnan(lit))||any(isinf(lit)))lit=max(a,vec3(0.))*.145;
        lit=max(lit,vec3(0.));
        color=linearHDR==1?vec4(lit,1.):vec4(pow(filmic(lit),vec3(1./2.2)),1.);
        return;
    }
#ifndef PLAN_EDITOR
    // The catalog GLBs contain positions but no authored vertex normals.
    // Trimesh's generated smooth normals round off the sides of hard boxes.
    // Preserve legacy previews; P9 uses the actual triangle plane for this catalog.
    if(gameMaterials>=3&&kind==6){
        vec3 face=cross(dFdx(p),dFdy(p));
        float len2=dot(face,face);
        if(len2>1e-20){
            face*=inversesqrt(len2);
            if(dot(face,cameraEye-p)<0.)face=-face;
            n=face;
        }
    }
    vec3 geometricNormal=n;
    float heightField=0.,roughnessOffset=0.;
    bool newFinish=gameMaterials>=8&&roomMapsReady==1&&((kind==1&&abs(n.y)>.8)||(kind==2&&dot(albedo,vec3(.2126,.7152,.0722))>.25)||(kind==4&&abs(n.y)>.8));
    if(kind==1&&!newFinish){
        float row=floor((p.z+2.0)/.19);
        vec2 uv=vec2((p.x+2.5+mod(row,2.0)*.6)/1.2,(p.z+2.0)/.19);
        float seam=min(min(fract(uv.x),1.-fract(uv.x)),min(fract(uv.y),1.-fract(uv.y)));
        float v=fract(sin(dot(floor(uv),vec2(12.9898,78.233)))*43758.5453);
        float grainPhase=p.z*420.+8.*noise2(p.xz*vec2(3.,16.))+v*12.;
        float grain=filteredWave(grainPhase);
        float broad=noise2(p.xz*vec2(5.,65.));
        a*= (.8+.35*v)*mix(.52,1.,smoothstep(.004,.016,seam))*(.88+.18*broad+.045*grain);
        heightField=.00008*grain+.00012*broad-.00045*(1.-smoothstep(.004,.016,seam));
        roughnessOffset=.12*(broad-.5);
    }
    // Subtle plaster grain on vertical room surfaces; world-space projection.
    if(kind==2&&!newFinish){
        vec2 uv=abs(n.x)>.5?p.zy:p.xy;
        float detail=noise2(uv*180.);
        float fade=1.-smoothstep(.3,1.2,max(length(dFdx(uv*180.)),length(dFdy(uv*180.))));
        a*=1.+.045*(detail-.5)*fade;
        heightField=.00012*(detail-.5)*fade;
        roughnessOffset=.06*(detail-.5)*fade;
    }
    // World-space, footprint-filtered detail for catalog materials.
    int m=kind;
    if(gameMaterials!=0&&materialKind>0){
        if(materialKind>=100){
            m=gameMaterials==1?materialKind/100:gameMaterials==2?(materialKind/10)%10:materialKind%10;
        }else{
            m=materialKind>=10?(gameMaterials>=2?materialKind%10:materialKind/10):materialKind;
        }
    }
    bool mapped=!newFinish&&gameMaterials>=4&&mapsReady==1&&(m==1||m==3||m==4||m==5||m==8);
    if(gameMaterials!=0&&!mapped&&!newFinish){
        if(m==3||m==4){
            vec3 w=abs(geometricNormal);w*=w;w/=max(dot(w,vec3(1.)),.001);
            float weave=dot(w,vec3(filteredWave(p.y*1600.)*filteredWave(p.z*1600.),filteredWave(p.x*1600.)*filteredWave(p.z*1600.),filteredWave(p.x*1600.)*filteredWave(p.y*1600.)));
            float slub=noise2(p.xz*90.);
            a*=1.+.055*weave+.035*(slub-.5);
            heightField+=.000035*weave;
        }else if(m==5||m==8){
            vec2 uv=abs(geometricNormal.y)>.5?p.xz:abs(geometricNormal.x)>.5?p.zy:p.xy;
            float grain=filteredWave(uv.y*290.+9.*noise2(uv*vec2(4.,22.)));
            float broad=noise2(uv*vec2(4.,36.));
            a*=.94+.12*broad+.035*grain;
            heightField+=.00005*grain;
            roughnessOffset+=.08*(broad-.5);
        }
    }
    n=bumpNormal(p,geometricNormal,heightField);
    vec3 v=normalize(cameraEye-p);
    float rough=clamp((kind==1?.38:kind==3?.88:kind==6?.62:.78)+roughnessOffset,.15,.95);
    float metal=0.;
    if(gameMaterials!=0){
        if(m==3||m==4)rough=.91;
        if(m==5||m==8)rough=clamp((m==5?.34:.48)+roughnessOffset,.2,.85);
        if(m==7){metal=.85;rough=.32;}
        if(kind==9&&m==2)rough=.52;
        if(gameMaterials>=2&&m==5)rough=clamp(.48+roughnessOffset,.35,.85);
        if(gameMaterials>=3&&(m==5||m==8))rough=clamp(.76+roughnessOffset,.65,.90);
    }
    // Derivatives evaluated outside material-dependent control flow.
    vec3 dpdx=dFdx(p),dpdy=dFdy(p);
    if(newFinish){
        vec2 uv,dx,dy;
        vec3 t,b;
        float layer;
        vec2 normalSign=vec2(1.);
        if(kind==1){
            // 1.2m by 190mm staggered planks. Each plank has a stable texture
            // offset, but explicit derivatives do not include the discontinuity.
            float row=floor((p.z+2.)/.19);
            vec2 board=vec2((p.x+2.5+mod(row,2.)*.6)/1.2,(p.z+2.)/.19);
            vec2 id=floor(board);
            float variation=hash21(id);
            uv=p.xz/vec2(.60,.19)+vec2(variation,hash21(id+vec2(19.,7.)));
            dx=dpdx.xz/vec2(.60,.19);dy=dpdy.xz/vec2(.60,.19);
            if(gameMaterials>=13){
                // One nonrepeating sample span per plank, stable under
                // camera movement. Only axial flips, never cross-grain rotation.
                vec2 scale=vec2(mix(.69,.94,hash21(id+vec2(31.,11.))),mix(.68,.92,hash21(id+vec2(9.,53.))));
                normalSign=mix(vec2(-1.),vec2(1.),greaterThan(vec2(hash21(id+vec2(3.,41.)),hash21(id+vec2(17.,29.))),vec2(.5)));
                uv=fract(board)*scale*normalSign+vec2(variation,hash21(id+vec2(19.,7.)));
                dx=dpdx.xz/vec2(1.2,.19)*scale*normalSign;
                dy=dpdy.xz/vec2(1.2,.19)*scale*normalSign;
            }
            t=vec3(1,0,0);b=vec3(0,0,1);layer=0.;
            vec2 dims=vec2(1.2,.19);
            vec2 f=fract(board);
            vec2 edge=min(f,1.-f)*dims;
            vec2 width=clamp(abs(dpdx.xz)+abs(dpdy.xz),vec2(.0018),vec2(.035));
            vec2 bevel=clamp(edge/width,0.,1.);
            vec2 smoothEdge=bevel*bevel*(3.-2.*bevel);
            a*=mix(.82,1.15,variation)*mix(.72,1.,smoothEdge.x*smoothEdge.y);
            if(gameMaterials>=13){
                // Subtle plank-to-plank color variation, in linear light.
                float tint=hash21(id+vec2(23.,71.))-.5;
                a*=vec3(1.+.075*tint,1.+.025*tint,1.-.065*tint);
            }
            // 0.45 mm recess, footprint-filtered bevel gradient.
            vec2 slope=.00045*6.*bevel*(1.-bevel)/width*mix(vec2(1.),vec2(-1.),greaterThan(f,vec2(.5)));
            n=normalize(n-t*slope.x*smoothEdge.y-b*slope.y*smoothEdge.x);
        }else if(kind==2){
            // Axis-aligned plaster/ceiling; dark window frame is excluded.
            if(abs(geometricNormal.y)>.5){t=vec3(1,0,0);b=vec3(0,0,1);}
            else if(abs(geometricNormal.x)>.5){t=vec3(0,0,1);b=vec3(0,1,0);}
            else{t=vec3(1,0,0);b=vec3(0,1,0);}
            float tileSize=roomScanReady==1?2.:.45;
            uv=vec2(dot(p,t),dot(p,b))/tileSize;
            dx=vec2(dot(dpdx,t),dot(dpdx,b))/tileSize;
            dy=vec2(dot(dpdy,t),dot(dpdy,b))/tileSize;layer=1.;
        }else{
            uv=p.xz/.24;dx=dpdx.xz/.24;dy=dpdy.xz/.24;
            t=vec3(1,0,0);b=vec3(0,0,1);layer=2.;
            vec2 edge=min(p.xz-vec2(-1.95,-.82),vec2(.65,1.03)-p.xz);
            float seam=min(edge.x,edge.y);
            float aa=max(.001,max(length(dpdx.xz),length(dpdy.xz)));
            float binding=1.-smoothstep(.018-aa,.018+aa,seam);
            a*=mix(1.,.79,binding);
        }
        vec4 finish=variedPlaster(uv,layer,dx,dy);
        vec2 tangentN=(finish.rg*2.-1.)*normalSign;
        float normalZ=sqrt(max(1.-dot(tangentN,tangentN),.01));
        n=normalize(n*normalZ+t*tangentN.x+b*tangentN.y);
        a*=roomScanReady==1&&kind!=4?(.5+finish.b):mix(.65,1.35,finish.b);
        // Normal variance lost in the mips widens the specular lobe.
        rough=clamp(finish.a+.10*(1.-normalZ),.28,.98);
        if(gameMaterials>=13&&kind==2){
            // Low-amplitude broad mottling, not a second high-frequency bump.
            float broad=noise2(uv*.51+vec2(7.7,11.3));
            a*=mix(.965,1.035,broad);
            rough=clamp(rough+.025*(broad-.5),.28,.98);
        }
        metal=0.;
    }
    if(mapped){
        vec3 grad;vec4 packedMap;
        bool cloth=m==3||m==4;
        // A fabric tile covers ~0.32 m; a wood tile covers 1.2 x 0.35 m.
        // Stretch the wood's grain along the horizontal boards.
        vec3 scale=cloth?vec3(3.125):vec3(.833,2.857,2.857);
        if(m==8)scale=vec3(2.857,.833,2.857);
        if(cloth)packedMap=sampleMaterial(fabricMap,p*scale,geometricNormal,dpdx*scale,dpdy*scale,grad);
        else if(scanMaterials==1)packedMap=sampleScannedWood(p*scale,geometricNormal,dpdx*scale,dpdy*scale,m==8,grad);
        else packedMap=sampleMaterial(woodMap,p*scale,geometricNormal,dpdx*scale,dpdy*scale,grad);
        grad-=geometricNormal*dot(grad,geometricNormal);
        n=normalize(n+grad*(scanMaterials==1?(cloth?.75:.50):(cloth?.45:.30)));
        a*=scanMaterials==1?(.5+packedMap.b):mix(.72,1.28,packedMap.b);
        rough=scanMaterials==1?clamp(packedMap.a,cloth?.65:.28,.98):clamp(packedMap.a,.45,.96);
    }
    // Reference GLB: preserve source UVs and independent PBR texture channels.
    // Compute a tangent frame from position/UV gradients, including mirrored UVs.
    vec2 ux=dFdx(refUV),uy=dFdy(refUV);
    float sourceAO=1.;
    if(kind>=10){
        float layer=float(kind-10);
        a=textureGrad(referenceBase,vec3(refUV,layer),ux,uy).rgb;
        vec3 orm=textureGrad(referenceOrm,vec3(refUV,layer),ux,uy).rgb;
        sourceAO=orm.r;rough=clamp(orm.g,.08,1.);metal=clamp(orm.b,0.,1.);
        float det=ux.x*uy.y-ux.y*uy.x;
        if(abs(det)>1e-12){
            vec3 t=(dpdx*uy.y-dpdy*ux.y)/det;
            vec3 b=(dpdy*ux.x-dpdx*uy.x)/det;
            t-=geometricNormal*dot(t,geometricNormal);
            if(dot(t,t)>1e-12&&dot(b,b)>1e-12){
                t=normalize(t);
                vec3 bt=cross(geometricNormal,t);
                bt*=dot(bt,b)<0.?-1.:1.;
                vec3 tn=textureGrad(referenceNormal,vec3(refUV,layer),ux,uy).xyz*2.-1.;
                n=normalize(mat3(t,bt,geometricNormal)*tn);
            }
        }
    }
    if(gameMaterials>=12&&kind<10){
        bool textile=(m==3||m==4||kind==4);
        bool wood=(kind==1||m==5||m==8)&&!textile;
        bool plaster=kind==2&&dot(albedo,vec3(.2126,.7152,.0722))>.25&&!wood&&!textile;
        if(textile||wood||plaster){
            vec3 t=woodTangent(geometricNormal,wood&&m==8&&kind!=1?vec3(0,1,0):vec3(1,0,0));
            vec3 b=normalize(cross(geometricNormal,t));
            vec2 uv=vec2(dot(p,t),dot(p,b));
            vec2 dx=vec2(dot(dpdx,t),dot(dpdx,b)),dy=vec2(dot(dpdy,t),dot(dpdy,b));
            vec2 slope=vec2(0);
            if(textile){
                float phase=(microResolved(dx,dy,vec2(920.,0.))||microResolved(dx,dy,vec2(0.,780.)))?3.*noise2(uv*37.):0.;
                slope+=microWave(uv,dx,dy,vec2(920.,0.),.000011,phase);
                slope+=microWave(uv,dx,dy,vec2(0.,780.),.000014,phase*.63);
            }else if(wood){
                float phase=(microResolved(dx,dy,vec2(3.1,310.))||microResolved(dx,dy,vec2(8.7,580.)))?5.*noise2(uv*vec2(7.,23.)):0.;
                slope+=microWave(uv,dx,dy,vec2(3.1,310.),.000022,phase);
                slope+=microWave(uv,dx,dy,vec2(8.7,580.),.000008,phase*.71);
            }else{
                float phase=(microResolved(dx,dy,vec2(137.,93.))||microResolved(dx,dy,vec2(-261.,177.)))?6.*noise2(uv*42.):0.;
                slope+=microWave(uv,dx,dy,vec2(137.,93.),.000035,phase);
                slope+=microWave(uv,dx,dy,vec2(-261.,177.),.000012,phase*.57);
            }
            // P68: medium-scale relief bridges scanned surface detail and
            // the sub-millimetre fibres that disappear at normal room distance.
            // Keep the older material presets as an A/B reference.
            if(gameMaterials>=17){
                if(textile){
                    float phase=(microResolved(dx,dy,vec2(360.,0.))||microResolved(dx,dy,vec2(0.,300.)))?2.*noise2(uv*vec2(19.,23.)):0.;
                    slope+=microWave(uv,dx,dy,vec2(360.,0.),.000024,phase);
                    slope+=microWave(uv,dx,dy,vec2(0.,300.),.000028,phase*.83);
                }else if(wood){
                    float phase=(microResolved(dx,dy,vec2(1.7,105.))||microResolved(dx,dy,vec2(3.4,167.)))?4.*noise2(uv*vec2(3.,11.)):0.;
                    slope+=microWave(uv,dx,dy,vec2(1.7,105.),.000045,phase);
                    slope+=microWave(uv,dx,dy,vec2(3.4,167.),.000022,phase*.73);
                }else{
                    float phase=(microResolved(dx,dy,vec2(43.,29.))||microResolved(dx,dy,vec2(-73.,51.)))?4.*noise2(uv*17.):0.;
                    slope+=microWave(uv,dx,dy,vec2(43.,29.),.000085,phase);
                    slope+=microWave(uv,dx,dy,vec2(-73.,51.),.000045,phase*.61);
                }
                // Clamp only the combined extreme slopes; avoid destabilizing
                // the specular response at overlapping microstructure peaks.
                float slope2=dot(slope,slope);
                if(slope2>.16)slope*=.4*inversesqrt(slope2);
            }
            n=normalize(n-t*slope.x-b*slope.y);
            // Approximate normal variance compensation at a distance.
            float footprint=max(length(dx),length(dy));
            float lost=smoothstep(.00045,.003,footprint);
            float variance=lost*(textile?.012:wood?.008:.015);
            if(gameMaterials>=17){
                // Small residual lobe broadening as the medium-scale pattern
                // becomes subpixel. Never sharpen unresolved microgeometry.
                variance+=smoothstep(.0012,.012,footprint)*(textile?.004:wood?.002:.004);
            }
            rough=clamp(sqrt(rough*rough+variance),.08,1.);
        }
    }
    // Authored catalog materials only. Reference GLB PBR channels stay intact.
    bool layered=gameMaterials>=11&&kind<10;
    bool fibre=layered&&(m==3||m==4);
    bool timber=layered&&(kind==1||m==5||m==8)&&!fibre;
    float coat=timber?(kind==1?.28:m==5?.48:.35):0.;
    float coatRough=clamp(.17+.18*rough,.18,.37);
    float anisotropy=timber?(kind==1?.22:.35):0.;
    vec3 grainT=timber?woodTangent(n,m==8&&kind!=1?vec3(0,1,0):vec3(1,0,0)):vec3(1,0,0);
    // Broad coat uses the less perturbed geometry normal; it is not a second
    // normal map. View-dependent IBL lobe width is a mobile approximation.
    vec3 coatN=timber?normalize(mix(geometricNormal,n,.35)):geometricNormal;
    float coatNv=max(dot(coatN,v),.001);
    float baseTransmission=coatTransmission(coat,coatNv,.5)*(fibre?.94:1.);
    float iblRough=rough;
    if(timber){
        float along=abs(dot(v,grainT));
        iblRough=clamp(rough*(1.+anisotropy*(along-.5)*.45),.08,.98);
    }
    if(kind==9&&m==6&&lampOn==1&&geometricNormal.y<-.3){
        vec3 emission=vec3(15.,10.,6.);
        color=linearHDR==1?vec4(emission,1.):vec4(pow(filmic(emission),vec3(1./2.2)),1.);
        return;
    }
    vec3 lit=vec3(0.);
    float shadow=atlasReady==1?1.:meshShadow(p,geometricNormal);
    // P83: stable opposite-corner quadrature under the low GPU budget.
    // Preserve total emitter area; full quality still uses all four points.
    int lightCount=giFast==1?2:4;
    float lightWeight=4./float(lightCount);
    for(int j=0;j<4;j++){
        if(j>=lightCount)break;
        int i=lightCount==2?j*3:j;
        vec3 light=vec3(i%2==0?-.45:.45,i<2?1.2:1.9,-2.11);
        vec3 delta=light-p;
        float d2=max(dot(delta,delta),.01);vec3 l=delta*inversesqrt(d2);
        // No daylight contribution on a back-facing material normal or
        // for a fully metallic probe-lit surface. Avoid shadow taps entirely.
        if((softWindow==2||giFast==1)&&(dot(n,l)<=0.||-l.z<=0.||(reflectionScene>=0&&metal>=1.)))continue;
        if(gameMaterials>=14&&l.z>=0.)continue;
        float vis=atlasReady==1?windowShadow(p,geometricNormal,light,dot(delta,delta)<.01?normalize(delta):l,i):shadow*visibility(p,n,light);
        if(gameMaterials>=14&&vis<=0.)continue;
        vec3 directTerm;
        if(reflectionScene>=0){
            // Daylight sky is already included in the reflection probes.
            // Keep only the diffuse window contribution to avoid double specular.
            vec3 h=normalize(v+l);
            vec3 f0=mix(vec3(.04),a,metal);
            vec3 f=f0+(1.-f0)*pow(1.-max(dot(v,h),0.),5.);
            directTerm=(1.-f)*a*(1.-metal)*max(dot(n,l),0.)/PI;
        }else directTerm=timber?anisotropicBase(n,v,l,a,rough,metal,grainT,anisotropy):brdf(n,v,l,a,rough,metal);
        if(layered){
            directTerm*=coatTransmission(coat,coatNv,max(dot(coatN,l),0.))*(fibre?.94:1.);
            // With reflection probes, window specular belongs to IBL.
            if(reflectionScene<0)directTerm+=coatingSpecular(coatN,v,l,coatRough,coat);
            if(fibre)directTerm+=fibreSheen(n,v,l,a,rough,.16);
        }
        lit+=directTerm*daylight*(lightWeight*.63*max(-l.z,0.)/d2)*vis;
    }
    if(lampOn==1&&p.y<2.60){
        float vis=ceilingShadow(p,geometricNormal);
        if(vis>0.)for(int j=0;j<4;j++){
            if(j>=lightCount)break;
            int i=lightCount==2?j*3:j;
            vec3 delta=vec3(i%2==0?-.20:.20,2.60,i<2?-.15:.15)-p;
            float d2=max(dot(delta,delta),.05);
            vec3 l=delta*inversesqrt(d2);
            if(dot(n,l)<=0.||l.y<=0.)continue;
            vec3 term=timber?anisotropicBase(n,v,l,a,rough,metal,grainT,anisotropy):brdf(n,v,l,a,rough,metal);
            if(layered){
                term*=coatTransmission(coat,coatNv,max(dot(coatN,l),0.))*(fibre?.94:1.);
                term+=coatingSpecular(coatN,v,l,coatRough,coat);
                if(fibre)term+=fibreSheen(n,v,l,a,rough,.16);
            }
            lit+=term*vec3(15.,10.,6.)*(lightWeight*.12*max(l.y,0.)/d2)*vis;
        }
    }
    // Analytic ambient approximation, not traced GI.
    float ao=mix(.58,1.,smoothstep(0.,.32,min(p.y,2.7-p.y)));
    vec3 indirect=vec3(0.);
    if(giScene<0){
    indirect+=bouncePatch(p,n,vec3(0,.02,-.65),vec3(0,1,0),vec3(.40,.23,.11),4.);
    indirect+=bouncePatch(p,n,vec3(0,.02,1.15),vec3(0,1,0),vec3(.40,.23,.11),4.);
    indirect+=bouncePatch(p,n,vec3(-2.49,1.35,0),vec3(1,0,0),vec3(.75,.68,.58),5.);
    indirect+=bouncePatch(p,n,vec3(2.49,1.35,0),vec3(-1,0,0),vec3(.75,.68,.58),5.);
    indirect+=bouncePatch(p,n,vec3(0,1.35,1.99),vec3(0,0,-1),vec3(.75,.68,.58),6.);
    indirect+=bouncePatch(p,n,vec3(0,2.69,0),vec3(0,-1,0),vec3(.82),8.);
    }
    float visibilityAO=aoMode==2?1.:aoMode==3?cachedHorizonAO(p,geometricNormal):aoMode==1?horizonAO(p,geometricNormal):ao*screenAO(p,geometricNormal);
    float ambientOcclusion=visibilityAO*sourceAO;
    vec3 ambient=vec3(.055,.055,.06);
    if(gameMaterials>=2){
        // Low-frequency room fill, especially for surfaces facing the floor.
        // Still analytic, deliberately not represented as measured GI.
        ambient+=mix(vec3(.12,.085,.055),vec3(.045,.055,.07),clamp(n.y*.5+.5,0.,1.));
    }
    ambient*=dayScale;
    if(lampOn==1)ambient+=vec3(.023,.016,.010);
    if(giScene>=0){
        float confidence,extra;
        vec3 q=p+geometricNormal*.16;
        // P75: evaluate the existing directional irradiance on a bounded
        // shading normal. Keep visibility and probe lookup position tied
        // to geometry, not the normal map. No extra light or probe reads.
        vec3 diffuseN=geometricNormal;
        if(gameMaterials>=18){
            vec3 tangent=n-geometricNormal*dot(n,geometricNormal);
            float slope=length(tangent);
            if(slope>1e-5){
                float amount=min(slope*.65,.35);
                diffuseN=normalize(geometricNormal+tangent*(amount/slope));
            }
        }
        vec3 gi;
        if(giVisibilityEnabled==1)gi=visibleProbeGI(q,diffuseN,confidence);
        else{
            gi=dayScale*probeGroup(q,diffuseN,0,confidence);
            if(lampOn==1)gi+=probeGroup(q,diffuseN,1,extra);
        }
        // Embedded probes have zero weight; near uncertain cells blend into
        // a low ambient floor. Contact AO remains a conservative correction.
        vec3 fill=mix(ambient,gi,smoothstep(.15,.65,confidence));
        vec3 diffuse=a*(1.-metal)*baseTransmission;
        vec3 baked=diffuse*fill*mix(1.,ambientOcclusion,(aoMode==1||aoMode==3)?.68:.45);
        lit+=baked;
        if(fibre){
            float grazing=pow(1.-clamp(dot(n,v),0.,1.),3.);
            lit+=fill*mix(a,vec3(.8),.22)*(.055*grazing)*ambientOcclusion;
        }
        if(giOutput==1&&all(lessThanEqual(baked,vec3(4.)))){
            // P41 compact linear guide: sqrt-encoded baked RGB in [0,4],
            // RGB332 diffuse in alpha; zero means preserve baked lighting.
            vec3 q=floor(clamp(diffuse,0.,1.)*vec3(7,7,3)+.5);
            float packedDiffuse=q.x*32.+q.y*4.+q.z;
            giGuide=vec4(sqrt(clamp(baked*.25,0.,1.)),packedDiffuse/255.);
        }
    }else lit+=a*(1.-metal)*(ambient+indirect)*ambientOcclusion*baseTransmission;
    if(reflectionScene>=0){
        vec3 f0=mix(vec3(.04),a,metal);
        vec2 br=envBRDF(iblRough,max(dot(n,v),.001));
        vec3 response=max(f0*br.x+br.y,vec3(0));
        response*=mix(ambientOcclusion,1.,.20)*baseTransmission;
        // A zero BRDF response cannot contribute reflected light.
        if(max(response.r,max(response.g,response.b))>0.)
            lit+=reflectionRadiance(p,reflect(-v,n),iblRough)*response;
        if(coat>0.){
            vec2 cb=envBRDF(coatRough,coatNv);
            float coatResponse=coat*max(.04*cb.x+cb.y,0.);
            // Coat remains probe-based: SSR replaces only the base lobe.
            if(coatResponse>0.)
                lit+=reflectionRadiance(p,reflect(-v,coatN),coatRough)*coatResponse*mix(ambientOcclusion,1.,.35);
        }
        if(ssrOutput==1&&iblRough<.65){
            ssrNormal=vec4(octEncode(n),iblRough,1.);
            ssrResponse=vec4(clamp(response,0.,1.),1.);
        }
    }else if(gameMaterials!=0){
        // Approximate rough window reflection; not SSR or traced reflection.
        vec3 r=reflect(-v,n);
        float rz=min(r.z,-.0001);
        float t=(-2.04-p.z)/rz;
        vec2 q=(p+r*t).xy;
        float blur=.05+rough*rough*.8;
        float windowMask=(1.-smoothstep(.9-blur,.9+blur,abs(q.x)))*(1.-smoothstep(.7-blur,.7+blur,abs(q.y-1.55)));
        windowMask*=step(.001,t)*step(r.z,-.001);
        vec3 f0=mix(vec3(.04),a,metal);
        vec3 fresnel=f0+(max(vec3(1.-rough),f0)-f0)*pow(1.-max(dot(n,v),0.),5.);
        vec3 env=dayScale*(vec3(.12,.13,.15)+vec3(.85,.96,1.08)*windowMask*(1.-.75*rough));
        float specWeight=gameMaterials>=2?(m==3||m==4?.12:m==7?1.:.55):1.;
        if(gameMaterials>=3&&(m==5||m==8))specWeight=.25;
        lit+=fresnel*env*ambientOcclusion*specWeight;
    }
    if(!layered&&mapped&&(m==3||m==4)){
        // Small broad cloth sheen, not a sharp plastic-like specular lobe.
        float grazing=pow(1.-clamp(dot(n,v),0.,1.),3.);
        lit+=a*grazing*.065*ambientOcclusion;
    }
    color=linearHDR==1?vec4(clamp(lit,vec3(0),vec3(1000)),1.):vec4(pow(filmic(lit),vec3(1./2.2)),1.);
#endif
}
