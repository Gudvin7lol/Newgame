#version 300 es
precision highp float;
in vec3 worldPos;
in vec3 worldNormal;
in vec3 albedo;
uniform vec3 eye;
uniform highp sampler2DArray baseColorMaps;
uniform int baseColorEnabled;
uniform highp sampler2D shadowMap;
uniform int shadowEnabled;
uniform highp sampler2D sceneDepth;
uniform int aoEnabled,bounceEnabled;
uniform highp sampler2D bounceGuide;
uniform mat4 inverseVP,viewProjection;
uniform vec2 viewportSize;
in vec2 surfaceUV;
flat in vec4 surfaceFinish;
flat in float surfaceStagger;
in vec4 lightClip;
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
float visibility(vec3 n,vec3 l){
    if(shadowEnabled==0)return 1.;
    vec3 q=lightClip.xyz/lightClip.w*.5+.5;
    if(any(lessThan(q,vec3(0.)))||any(greaterThan(q,vec3(1.))))return 1.;
    vec2 stepUV=1./vec2(textureSize(shadowMap,0));
    float bias=max(.0004,.0018*(1.-max(dot(n,l),0.)));
    float sum=0.;
    for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){
        float z=texture(shadowMap,q.xy+vec2(float(x),float(y))*stepUV).r;
        sum+=step(q.z-bias,z);
    }
    return sum/9.;
}
// Shared depth gather for contact AO and approximate screen-space diffuse bounce.
vec3 octDecode(float encodedNormal){
    float code=floor(encodedNormal*255.+.5);
    vec2 xy=vec2(mod(code,16.),floor(code/16.))/15.*2.-1.;
    vec3 n=vec3(xy,1.-abs(xy.x)-abs(xy.y));
    if(n.z<0.)n.xy=(1.-abs(n.yx))*mix(vec2(-1.),vec2(1.),step(vec2(0.),n.xy));
    return normalize(n);
}
float contactAO(vec3 p,vec3 n,out vec3 indirect){
    indirect=vec3(0.);
    if(aoEnabled==0)return 1.;
    vec4 clip=viewProjection*vec4(p,1.);
    if(clip.w<=0.)return 1.;
    vec2 uv=gl_FragCoord.xy/viewportSize;
    ivec2 dim=textureSize(sceneDepth,0);
    vec2 texel=1./vec2(dim);
    float occ=0.;
    const vec2 directions[4]=vec2[4](vec2(1.,0.),vec2(.707,.707),vec2(0.,1.),vec2(-.707,.707));
    for(int i=0;i<12;i++){
        if(i>=8&&bounceEnabled==0)break;
        vec2 dir=directions[i%4]*(i<4?1.:i<8?-1.:1.);
        // Four long-range taps cover the full circle; avoid a one-sided GI bias.
        if(i>=8){
            int k=i-8;
            dir=vec2(k==0||k==3?1.:-1.,k<2?1.:-1.)*.70710678;
        }
        float radius=i>=8?.85:(i%2==0?.12:.35);
        float pixels=radius*viewportSize.y/(.890457*clip.w);
        vec2 q=uv+dir*max(vec2(pixels)/viewportSize,texel);
        if(any(lessThanEqual(q,vec2(0.)))||any(greaterThanEqual(q,vec2(1.))))continue;
        ivec2 at=clamp(ivec2(q*vec2(dim)),ivec2(0),dim-1);
        // Reconstruct from the actual depth texel centre, not the requested UV.
        q=(vec2(at)+.5)*texel;
        float z=texelFetch(sceneDepth,at,0).r;
        if(z>=.999999)continue;
        vec4 h=inverseVP*vec4(q*2.-1.,z*2.-1.,1.);
        if(abs(h.w)<1e-6)continue;
        vec3 delta=h.xyz/h.w-p;
        float dist=length(delta);
        if(dist<.012||dist>1.3)continue;
        vec3 direction=delta/dist;
        float receiver=max(dot(n,direction)-.08,0.);
        if(i<8&&dist<.48)occ+=receiver*(1.-smoothstep(.06,.48,dist));
        if(bounceEnabled==0||receiver<=0.||dist<.04)continue;
        vec4 guide=texelFetch(bounceGuide,at,0);
        float source=max(dot(octDecode(guide.a),-direction)-.05,0.);
        float weight=receiver*source*(1.-smoothstep(.15,1.3,dist));
        indirect+=guide.rgb*weight;
    }
    // Conservative fixed normalization, no amplification when just one tap hits.
    indirect=min(indirect*.16,vec3(.30));
    return clamp(1.-occ*.27,.42,1.);
}
float hashCell(vec2 p){return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453);}
vec3 floorColor(vec3 a,out float rough,out float relief){
    rough=surfaceFinish.x<-.5?clamp(surfaceFinish.y,.045,1.):.68;relief=0.;
    if(surfaceFinish.x<.5)return a;
    vec2 size=max(surfaceFinish.yz,vec2(.005));
    vec2 uv=surfaceUV/size;
    uv.x-=floor(uv.y)*surfaceStagger;
    vec2 cell=floor(uv);
    vec2 local=fract(uv);
    vec2 edge=min(local,1.-local)*size;
    vec2 width=max(fwidth(surfaceUV),vec2(.0001));
    float grout=surfaceFinish.w*.5;
    vec2 line=vec2(1.)-smoothstep(vec2(grout)-width,vec2(grout)+width,edge);
    float seam=max(line.x,line.y);
    float variation=.92+.16*hashCell(cell);
    bool tile=surfaceFinish.x<1.5;
    rough=tile?.46:.57;
    // Filter the fine wood grain by its screen footprint to avoid moire.
    if(!tile){
        float phase=surfaceUV.y*1450.+sin(surfaceUV.x*12.+hashCell(cell)*6.28)*1.8;
        float fade=1.-smoothstep(.7,3.14159,fwidth(phase));
        variation*=1.+.045*sin(phase)*fade;
    }
    relief=-seam*(tile?.00065:.00025);
    rough=mix(rough,.88,seam);
    return mix(a*variation,a*(tile?.60:.48),seam);
}
void main(){
    vec3 n=normalize(worldNormal),v=normalize(eye-worldPos);
    if(dot(n,v)<0.)n=-n;
    vec3 light=normalize(vec3(-.6,1.,.4));
    float rough,relief;
    vec3 base=clamp(albedo,0.,1.);
    if(baseColorEnabled!=0&&surfaceFinish.x< -1.5)
        base*=texture(baseColorMaps,vec3(surfaceUV,surfaceFinish.w)).rgb;
    vec3 a=floorColor(base,rough,relief);
    vec3 geom=n;
    // Derivative-based bump mapping in world space; no additional geometry.
    vec3 dx=dFdx(worldPos),dy=dFdy(worldPos);
    vec3 r1=cross(dy,n),r2=cross(n,dx);
    float det=dot(dx,r1);
    if(abs(det)>1e-9){
        vec3 grad=sign(det)*(dFdx(relief)*r1+dFdy(relief)*r2);
        n=normalize(abs(det)*n-grad);
    }
    float vis=visibility(geom,light);
    vec3 indirect;
    float ao=contactAO(worldPos,geom,indirect);
    float metal=surfaceFinish.x<-.5?clamp(surfaceFinish.z,0.,1.):0.;
    vec3 f0=mix(vec3(.04),a,metal);
    float nv=max(dot(n,v),0.);
    vec3 fresnel=f0+(max(vec3(1.-rough),f0)-f0)*pow(1.-nv,5.);
    // Analytic environment approximation until project reflection probes are available.
    vec3 reflected=reflect(-v,n);
    float sky=mix(.13,.40,clamp(reflected.y*.5+.5,0.,1.));
    float environment=mix(sky,.24,rough*rough);
    vec3 diffuse=a*(1.-metal)*(mix(.18,.37,n.y*.5+.5)*ao+indirect);
    vec3 specular=fresnel*environment*mix(ao,1.,1.-rough)*(.65+.35*(1.-rough));
    vec3 lit=diffuse+specular+2.4*vis*brdf(n,v,light,a,rough,metal);
    vec3 mapped=clamp((lit*(2.51*lit+.03))/(lit*(2.43*lit+.59)+.14),0.,1.);
    color=vec4(pow(mapped,vec3(1./2.2)),1.);
}
