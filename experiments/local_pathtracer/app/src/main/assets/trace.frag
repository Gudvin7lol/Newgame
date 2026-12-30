#version 300 es
precision highp float;
precision highp int;
uniform highp sampler2D history;
uniform vec2 resolution;
uniform int sampleIndex;
uniform int bounceLimit;
uniform float yaw;
uniform float pitch;
uniform int lampOn;
uniform float dayScale;
uniform int lowPrecision,photoPbr;
uniform int photoMapsReady,photoScanned,photoRoomReady,photoRoomScanned;
uniform highp sampler2D photoFabric,photoWood;
uniform highp sampler2DArray photoRoom;
uniform highp sampler2D bvhData;
uniform highp sampler2D triangleData;
uniform int nodeCount;

uniform int meshMode,projectMode,projectTexturesReady;
uniform int projectWindowCount;
uniform vec4 projectWindowCenter[8],projectWindowAxis[8];
uniform int projectLampCount;
uniform vec3 lampTint;
uniform vec4 projectLampPosition[16],projectLampDirection[16];
uniform highp sampler2DArray projectBaseMaps,projectNormalMaps,projectOrmMaps;
uniform int projectNormalReady,projectOrmReady;
#ifdef PRIMARY_PASS
layout(location=0) out vec4 cachedDepth;
layout(location=1) out vec4 cachedNormal;
layout(location=2) out vec4 cachedGeometric;
layout(location=3) out vec4 cachedAlbedo;
#else
out vec4 color;
uniform int batchCount;
uniform int usePrimaryCache,hybridEdgeAA;
uniform int adaptiveSampling;
uniform highp sampler2D primaryDepth;
uniform highp sampler2D primaryNormal;
uniform highp sampler2D primaryGeometric;
uniform highp sampler2D primaryAlbedo;
bool hybridEdge(ivec2 pixel,vec4 center){
    ivec2 dims=textureSize(primaryDepth,0);
    float z=center.x+center.y;
    const ivec2 offsets[4]=ivec2[4](ivec2(-1,0),ivec2(1,0),ivec2(0,-1),ivec2(0,1));
    for(int k=0;k<4;k++){
        ivec2 q=clamp(pixel+offsets[k],ivec2(0),dims-1);
        vec4 other=texelFetch(primaryDepth,q,0);
        if(abs(other.z-center.z)>.25||abs(other.w-center.w)>.25)return true;
        if(center.z>.5&&abs(other.x+other.y-z)>max(.025,.02*z))return true;
        if(projectMode==1&&center.z>.5){
            vec3 n=texelFetch(primaryGeometric,pixel,0).xyz,m=texelFetch(primaryGeometric,q,0).xyz;
            if(dot(n,m)<.92)return true;
            vec3 c=texelFetch(primaryAlbedo,pixel,0).rgb,a=texelFetch(primaryAlbedo,q,0).rgb;
            if(dot(c-a,c-a)>.035)return true;
        }
    }
    return false;
}
#endif

uint rng;
float random() {
    rng ^= rng << 13u; rng ^= rng >> 17u; rng ^= rng << 5u;
    return float(rng >> 8u) / 16777216.0;
}
struct Hit { float t; vec3 n; vec3 albedo; int id; vec3 geometric; int material; };
vec3 inverseDirection(vec3 d){
    vec3 eps=mix(vec3(-1e-8),vec3(1e-8),greaterThanEqual(d,vec3(0.)));
    return 1./mix(eps,d,greaterThan(abs(d),vec3(1e-8)));
}
bool boxHit(vec3 ro, vec3 rd, vec3 inv, vec3 lo, vec3 hi, vec3 c, int id, bool anyHit, inout Hit h) {
    vec3 a=(lo-ro)*inv,b=(hi-ro)*inv;
    vec3 mn=min(a,b),mx=max(a,b);
    float t0=max(max(mn.x,mn.y),mn.z), t1=min(min(mx.x,mx.y),mx.z);
    if(t1<max(t0,0.001))return false;
    bool entry=t0>0.001;
    float t=entry?t0:t1;
    if(t>=h.t||t<0.001)return false;
    if(anyHit){h.id=id;h.t=t;return true;}
    vec3 q=entry?mn:mx;
    float signX=inv.x>0.?1.:-1.,signY=inv.y>0.?1.:-1.,signZ=inv.z>0.?1.:-1.;
    vec3 n;
    if(q.x==t)n=vec3(signX,0.,0.);
    else if(q.y==t)n=vec3(0.,signY,0.);
    else n=vec3(0.,0.,signZ);
    if(entry)n=-n;
    h=Hit(t,n,c,id,n,id);
    return true;
}
vec4 readData(highp sampler2D tex,int index){
    return texelFetch(tex,ivec2(index & 1023,index >> 10),0);
}
bool intersectsBounds(vec3 o,vec3 inv,vec3 lo,vec3 hi,float maxT){
    vec3 a=(lo-o)*inv,b=(hi-o)*inv;
    vec3 mn=min(a,b),mx=max(a,b);
    return min(min(min(mx.x,mx.y),mx.z),maxT)>=max(max(max(mn.x,mn.y),mn.z),.001);
}
float shadowTransmission=1.;
bool triangleIntersection(vec3 o,vec3 d,int index,bool anyHit,inout float best,inout vec2 uv){
    int base=index*(projectMode==1?8:7);
    vec3 a=readData(triangleData,base).xyz;
    vec3 e1=readData(triangleData,base+1).xyz;
    vec3 e2=readData(triangleData,base+2).xyz;
    vec3 p=cross(d,e2);float det=dot(e1,p);
    if(abs(det)<1e-8)return false;
    // Test signed barycentric numerators before the reciprocal.
    float orientation=det<0.?-1.:1.;
    float denominator=abs(det);
    vec3 s=o-a;float u=dot(s,p)*orientation;
    if(u<0.||u>denominator)return false;
    vec3 q=cross(s,e1);float v=dot(d,q)*orientation;
    if(v<0.||u+v>denominator)return false;
    float t=dot(e2,q)*orientation;
    if(t<=.001*denominator||t>=best*denominator)return false;
    if(anyHit){
        if(projectMode==1){
            vec4 finish=readData(triangleData,base+7);
            if(finish.x< -2.5){
                shadowTransmission*=1.-clamp(finish.w,.01,.97);
                return shadowTransmission<.01;
            }
        }
        return true;
    }
    float invDet=1./denominator;
    best=t*invDet;uv=vec2(u,v)*invDet;return true;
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
float materialNoise(vec2 p);

// A physical-scale veneer scan, with a much lighter response on authored PBR.
void veneer(vec2 uv, bool authored, float footprint,inout vec3 albedo,inout float rough){
    vec2 q=uv*(authored?vec2(1.):vec2(.79,2.38));
    float lod=clamp(log2(max(footprint*1219.,1.)),0.,9.);
    vec4 texel=photoRoomReady==1?textureLod(photoRoom,vec3(q,0.),lod):vec4(.5,.5,.5,.57);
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
    vec4 mineral=photoRoomReady==1?textureLod(photoRoom,vec3(uv,1.),lod):vec4(.5);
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
Hit shadeTriangle(vec3 d,int index,float t,vec2 uv){
    int base=index*(projectMode==1?8:7);
    vec3 e1=readData(triangleData,base+1).xyz;
    vec3 e2=readData(triangleData,base+2).xyz;
    vec3 g=normalize(cross(e1,e2));if(dot(g,d)>0.)g=-g;
    vec3 n=readData(triangleData,base+3).xyz*(1.-uv.x-uv.y)
         +readData(triangleData,base+4).xyz*uv.x
         +readData(triangleData,base+5).xyz*uv.y;
    n=dot(n,n)>1e-8?normalize(n):g;
    if(dot(n,g)<0.)n=-n;
    if(dot(n,d)>=0.||dot(n,g)<.25)n=g;
    vec4 material=readData(triangleData,base+6);
    if(projectMode==1){
        int code=int(material.w+.5),layer=code/1024-1;
        vec3 baseColor=material.xyz;
        int scalar=code%1024;
        if(layer>=0){
            vec2 u0=vec2(readData(triangleData,base).w,readData(triangleData,base+1).w);
            vec2 u1=vec2(readData(triangleData,base+2).w,readData(triangleData,base+3).w);
            vec2 u2=vec2(readData(triangleData,base+4).w,readData(triangleData,base+5).w);
            vec3 uvw=vec3(u0*(1.-uv.x-uv.y)+u1*uv.x+u2*uv.y,float(layer));
            // A pixel subtends 1.26/resolution.y at unit depth. Convert its
            // footprint to texels via the triangle UV area and grazing angle.
            vec2 du=u1-u0,dv=u2-u0;
            float uvArea=abs(du.x*dv.y-du.y*dv.x);
            float area=max(length(cross(e1,e2)),1e-12);
            float density=sqrt(uvArea/(area*max(.15,abs(dot(g,d)))));
            float lod=max(0.,log2(max(.001,density*1.26*t*float(textureSize(projectBaseMaps,0).x)/max(1.,resolution.y))));
            if(projectTexturesReady==1)baseColor*=textureLod(projectBaseMaps,uvw,lod).rgb;
            if(projectOrmReady==1){
                vec3 orm=textureLod(projectOrmMaps,uvw,lod).rgb;
                float r=clamp(float(scalar%32)/31.*orm.g,.045,1.),m=clamp(float(scalar/32)/31.*orm.b,0.,1.);
                scalar=int(round(r*31.))+32*int(round(m*31.));
            }
            if(projectNormalReady==1){
                float det=du.x*dv.y-du.y*dv.x;
                if(abs(det)>1e-10){
                    vec3 tangent=(e1*dv.y-e2*du.y)*sign(det);
                    vec3 bitangent=(e2*du.x-e1*dv.x)*sign(det);
                    tangent-=n*dot(n,tangent);
                    if(dot(tangent,tangent)>1e-12){
                        tangent=normalize(tangent);
                        vec3 b=cross(n,tangent)*sign(dot(cross(n,tangent),bitangent));
                        vec3 nm=textureLod(projectNormalMaps,uvw,lod).rgb*2.-1.;
                        vec3 mapped=tangent*nm.x+b*nm.y+n*nm.z;
                        if(dot(mapped,mapped)>1e-8&&dot(mapped,g)>.1&&dot(mapped,d)<0.)n=normalize(mapped);
                    }
                }
            }
        }
        vec4 finish=readData(triangleData,base+7);
        if(finish.x< -2.5){
            return Hit(t,n,baseColor,finish.y>.975?13:12,g,int(round(clamp(finish.w,.01,.97)*255.)));
        }
        if(finish.x>.5){
            vec2 u0=vec2(readData(triangleData,base).w,readData(triangleData,base+1).w);
            vec2 u1=vec2(readData(triangleData,base+2).w,readData(triangleData,base+3).w);
            vec2 u2=vec2(readData(triangleData,base+4).w,readData(triangleData,base+5).w);
            vec2 measured=u0*(1.-uv.x-uv.y)+u1*uv.x+u2*uv.y;
            vec2 dims=max(finish.yz,vec2(.005));
            float footprint=clamp(1.26*t/max(resolution.y,1.)/max(abs(dot(g,d)),.15),.0001,2.);
            if(finish.x>1.5){
                vec2 board,id,texUV,flip,span;
                mat2 axes;projectBoard(measured,dims,finish.w,finish.x>2.5,board,id,texUV,flip,span,axes);
                vec2 local=fract(board),edge=min(local,1.-local)*dims;
                float width=clamp(footprint,.0018,.035);
                vec2 bevel=clamp(edge/width,0.,1.),smoothEdge=bevel*bevel*(3.-2.*bevel);
                baseColor*=projectBoardTint(id)*mix(.72,1.,smoothEdge.x*smoothEdge.y);
                if(photoRoomReady==1){
                    float lod=clamp(log2(max(footprint*max(span.x/dims.x,span.y/dims.y)*512.,1.)),0.,9.);
                    vec4 scan=textureLod(photoRoom,vec3(texUV,0.),lod);
                    baseColor*=photoRoomScanned==1?.5+scan.b:mix(.65,1.35,scan.b);
                    vec2 xy=(scan.rg*2.-1.)*flip;
                    float nz=sqrt(max(1.-dot(xy,xy),.01));
                    scalar=int(round(clamp(scan.a+.085*(1.-nz)+.055*(scan.b-.5),.28,.98)*31.));
                    vec2 slope=.00045*6.*bevel*(1.-bevel)/width*
                        mix(vec2(1.),vec2(-1.),greaterThan(local,vec2(.5)))*smoothEdge.yx;
                    vec2 du=u1-u0,dv=u2-u0;float det=du.x*dv.y-du.y*dv.x;
                    if(abs(det)>1e-10){
                        vec3 tangent=(e1*dv.y-e2*du.y)*sign(det),bitangent=(e2*du.x-e1*dv.x)*sign(det);
                        tangent-=g*dot(g,tangent);bitangent-=g*dot(g,bitangent);
                        if(dot(tangent,tangent)>1e-12&&dot(bitangent,bitangent)>1e-12){
                            vec2 localNormal=transpose(axes)*(xy-slope);
                            vec3 mapped=g*nz+normalize(tangent)*localNormal.x+normalize(bitangent)*localNormal.y;
                            if(dot(mapped,g)>.1&&dot(mapped,d)<0.)n=normalize(mapped);
                        }
                    }
                }
            }else{
                vec2 board=measured/dims,local=fract(board),edge=min(local,1.-local)*dims;
                float grout=max(0.,finish.w)*.5;
                vec2 line=vec2(1.)-smoothstep(vec2(grout-footprint),vec2(grout+footprint),edge);
                float seam=max(line.x,line.y);
                float tileRough;
                baseColor=ceramic(baseColor,floor(board),local,dims,footprint,seam,tileRough);
                scalar=int(round(tileRough*31.));
                vec2 du=u1-u0,dv=u2-u0;
                float det=du.x*dv.y-du.y*dv.x;
                if(abs(det)>1e-10){
                    vec2 border=1.-smoothstep(vec2(grout),vec2(grout+.0016+footprint),edge);
                    vec2 slope=border*(1.-line)*mix(vec2(1.),vec2(-1.),greaterThan(local,vec2(.5)));
                    vec3 tu=(e1*dv.y-e2*du.y)*sign(det),tv=(e2*du.x-e1*dv.x)*sign(det);
                    if(dot(tu,tu)>1e-12&&dot(tv,tv)>1e-12){
                        vec3 nn=normalize(g-.24*(normalize(tu)*slope.x+normalize(tv)*slope.y));
                        if(dot(nn,d)<0.)n=nn;
                    }
                }
            }
        }
        if(finish.x>.1&&finish.x<.4){
            float strength=clamp(finish.y,0.,1.),rough=mix(.78,.88,strength);
            if(photoRoomReady==1){
                vec3 p=readData(triangleData,base).xyz+e1*uv.x+e2*uv.y;
                vec3 tangent=abs(g.y)>.8?vec3(1,0,0):normalize(cross(vec3(0,1,0),g));
                vec3 bitangent=abs(g.y)>.8?vec3(0,0,1):vec3(0,1,0);
                float scale=photoRoomScanned==1?.5:1./.45;
                vec2 q=vec2(dot(p,tangent),dot(p,bitangent))*scale;
                float footprint=clamp(1.26*t/max(resolution.y,1.)/max(abs(dot(g,d)),.15),.0001,2.);
                float lod=clamp(log2(max(footprint*scale*512.,1.)),0.,9.);
                vec4 scan=textureLod(photoRoom,vec3(q,1.),lod);
                float w=smoothstep(.18,.82,materialNoise(q*1.7*.37+vec2(13.71,7.19)));
                if(w>=.005){
                    vec4 second=textureLod(photoRoom,vec3(vec2(-q.y,q.x)*.731+vec2(.293,.817),1.),max(0.,lod-.45));
                    vec2 xy=second.rg*2.-1.;second.rg=vec2(xy.y,-xy.x)*.5+.5;
                    scan=mix(scan,second,w);
                }
                float broad=materialNoise(q*.51+vec2(7.7,11.3));
                float grain=photoRoomScanned==1?.5+scan.b:mix(.65,1.35,scan.b);
                baseColor*=mix(1.,grain*mix(.976,1.024,broad),strength);
                vec2 xy=(scan.rg*2.-1.)*strength*mix(.68,1.08,strength);
                float nz=sqrt(max(1.-dot(xy,xy),.01));
                vec3 mapped=g*nz+tangent*xy.x+bitangent*xy.y;
                if(dot(mapped,g)>.1&&dot(mapped,d)<0.)n=normalize(mapped);
                rough=clamp(mix(.78,scan.a+.052*(broad-.5)+.16*(1.-nz)+.07*(grain-1.),strength),.28,.98);
            }
            scalar=int(round(rough*31.));
        }
        // Use the last exact integer bit of the FP16 material guide for cloth.
        if(finish.x<-.5&&finish.w>1.8)return Hit(t,g,vec3(.942,.958,.965),9,g,scalar);
        if(finish.x<-.5){
            vec3 wp=readData(triangleData,base).xyz+e1*uv.x+e2*uv.y;
            float rough=float(scalar%32)/31.,metal=float(scalar/32)/31.;
            vec3 nm=n;
            if(abs(finish.w-1.25)<.02){
                vec2 uv0=vec2(readData(triangleData,base).w,readData(triangleData,base+1).w);
                vec2 uv1=vec2(readData(triangleData,base+2).w,readData(triangleData,base+3).w);
                vec2 uv2=vec2(readData(triangleData,base+4).w,readData(triangleData,base+5).w);
                veneer(uv0*(1.-uv.x-uv.y)+uv1*uv.x+uv2*uv.y,layer>=0,
                    1.26*t/max(1.,resolution.y)/max(.2,abs(dot(g,d))),baseColor,rough);
            }
            detailFinish(wp,finish.w,1.26*t/max(1.,resolution.y)/max(.2,abs(dot(g,d))),baseColor,nm,rough,metal);
            if(dot(nm,d)<0.&&dot(nm,g)>.1)n=nm;
            scalar=int(round(rough*31.))+32*(scalar/32);
            if(finish.w>0.&&finish.w<=1.)scalar+=1024;
        }
        return Hit(t,n,clamp(baseColor,vec3(0),vec3(.98)),finish.x<-.5&&finish.w<0.?13+int(-finish.w+.5):10,g,scalar);
    }
    int m=int(material.w+.5)%10;
    return Hit(t,n,material.xyz,meshMode==2?(m==6?11:9):6,g,m);
}
bool meshHit(vec3 o,vec3 d,vec3 inv,bool anyHit,inout Hit h){
    int i=0,closest=-1;
    float best=h.t;
    vec2 uv=vec2(0.);
    while(i<nodeCount){
        vec4 lo=readData(bvhData,i*2),hi=readData(bvhData,i*2+1);
        int escape=int(lo.w);
        if(!intersectsBounds(o,inv,lo.xyz,hi.xyz,best)){i=escape;continue;}
        int meta=int(hi.w);
        if(meta<0){i++;continue;}
        int first=meta>>3,count=meta&7;
        for(int j=0;j<4;j++){
            if(j>=count)break;
            if(triangleIntersection(o,d,first+j,anyHit,best,uv)){
                if(anyHit)return true;
                closest=first+j;
            }
        }
        i=escape;
    }
    if(closest<0)return false;
    h=shadeTriangle(d,closest,best,uv);
    return true;
}
Hit scene(vec3 o, vec3 d, float maxT, bool anyHit) {
    Hit h=Hit(maxT,vec3(0),vec3(0),0,vec3(0),0);
    vec3 inv=inverseDirection(d);
    if(anyHit)shadowTransmission=1.;
    if(projectMode==1){if(meshHit(o,d,inv,anyHit,h)&&anyHit)h.id=10;return h;}
    vec3 wall=vec3(.75,.68,.58), fabric=vec3(.48,.35,.23), oak=vec3(.40,.23,.11);
    if(boxHit(o,d,inv,vec3(-2.6,-.12,-2.1),vec3(2.6,0,2.1),oak,1,anyHit,h)&&anyHit)return h;
    if(boxHit(o,d,inv,vec3(-2.6,2.7,-2.1),vec3(2.6,2.82,2.1),vec3(.82),2,anyHit,h)&&anyHit)return h;
    if(boxHit(o,d,inv,vec3(-2.6,0,-2.1),vec3(-2.5,2.7,2.1),wall,2,anyHit,h)&&anyHit)return h;
    if(boxHit(o,d,inv,vec3(2.5,0,-2.1),vec3(2.6,2.7,2.1),wall,2,anyHit,h)&&anyHit)return h;
    if(boxHit(o,d,inv,vec3(-2.5,0,2),vec3(2.5,2.7,2.1),wall,2,anyHit,h)&&anyHit)return h;
    // Conservative bounds for all rear wall pieces and window mullions.
    if(intersectsBounds(o,inv,vec3(-2.5,0,-2.1),vec3(2.5,2.7,-1.98),h.t)){
    // Rear wall, actual 1.8 x 1.4 m opening.
    if(boxHit(o,d,inv,vec3(-2.5,0,-2.1),vec3(-.9,2.7,-2),wall,2,anyHit,h)&&anyHit)return h;
    if(boxHit(o,d,inv,vec3(.9,0,-2.1),vec3(2.5,2.7,-2),wall,2,anyHit,h)&&anyHit)return h;
    if(boxHit(o,d,inv,vec3(-.9,0,-2.1),vec3(.9,.85,-2),wall,2,anyHit,h)&&anyHit)return h;
    if(boxHit(o,d,inv,vec3(-.9,2.25,-2.1),vec3(.9,2.7,-2),wall,2,anyHit,h)&&anyHit)return h;
    if(boxHit(o,d,inv,vec3(-.025,.85,-2.07),vec3(.025,2.25,-1.98),vec3(.12),2,anyHit,h)&&anyHit)return h;
    if(boxHit(o,d,inv,vec3(-.9,1.52,-2.07),vec3(.9,1.57,-1.98),vec3(.12),2,anyHit,h)&&anyHit)return h;
    }
    if(boxHit(o,d,inv,vec3(-1.95,.002,-.82),vec3(.65,.015,1.03),vec3(.53,.49,.42),4,anyHit,h)&&anyHit)return h;
    if(meshMode!=0){
        if(meshHit(o,d,inv,anyHit,h)&&anyHit)h.id=6;
        return h;
    }
    // Sofa: separate body, armrests, seat cushions and backs.
    if(boxHit(o,d,inv,vec3(-2.1,.10,-1.8),vec3(.35,.38,-.88),fabric,3,anyHit,h)&&anyHit)return h;
    if(boxHit(o,d,inv,vec3(-2.1,.38,-1.8),vec3(-1.88,.75,-.88),fabric,3,anyHit,h)&&anyHit)return h;
    if(boxHit(o,d,inv,vec3(.13,.38,-1.8),vec3(.35,.75,-.88),fabric,3,anyHit,h)&&anyHit)return h;
    for(int i=0;i<3;i++){
        float x=-1.87+float(i)*.67;
        if(boxHit(o,d,inv,vec3(x,.38,-1.56),vec3(x+.65,.52,-.9),fabric*1.14,3,anyHit,h)&&anyHit)return h;
        if(boxHit(o,d,inv,vec3(x,.52,-1.78),vec3(x+.65,.88,-1.56),fabric*1.08,3,anyHit,h)&&anyHit)return h;
    }
    // Coffee table, four legs.
    if(boxHit(o,d,inv,vec3(-1.55,.43,-.46),vec3(.05,.49,.40),oak,5,anyHit,h)&&anyHit)return h;
    for(int i=0;i<4;i++){
        float x=(i%2==0)?-1.48:-.10, z=(i<2)?-.39:.30;
        if(boxHit(o,d,inv,vec3(x,.015,z),vec3(x+.045,.43,z+.045),vec3(.035),5,anyHit,h)&&anyHit)return h;
    }
    // Sideboard and cabinet.
    if(boxHit(o,d,inv,vec3(1.45,.09,-1.90),vec3(2.37,1.06,-.95),vec3(.46,.29,.15),5,anyHit,h)&&anyHit)return h;
    if(boxHit(o,d,inv,vec3(1.42,1.06,-1.94),vec3(2.40,1.12,-.91),vec3(.14,.12,.10),5,anyHit,h)&&anyHit)return h;
    if(boxHit(o,d,inv,vec3(1.45,.25,-.95),vec3(2.37,.96,-.93),vec3(.56,.42,.26),5,anyHit,h)&&anyHit)return h;
    if(boxHit(o,d,inv,vec3(1.88,.65,-.93),vec3(1.94,.83,-.90),vec3(.06),5,anyHit,h)&&anyHit)return h;
    return h;
}
vec3 surface(Hit h, vec3 p) {
    if(h.id==1){
        float row=floor((p.z+2.0)/.19);
        vec2 uv=vec2((p.x+2.5+mod(row,2.0)*.6)/1.2,(p.z+2.0)/.19);
        float seam=min(min(fract(uv.x),1.-fract(uv.x)),min(fract(uv.y),1.-fract(uv.y)));
        float v=fract(sin(dot(floor(uv),vec2(12.9898,78.233)))*43758.5453);
        float grain=.95+.05*sin(p.z*210.+sin(p.x*7.)*3.);
        return h.albedo*(.8+.35*v)*grain*mix(.52,1.,smoothstep(.004,.016,seam));
    }
    return h.albedo;
}
vec3 cosineDir(vec3 n){
    float u=random(), a=6.2831853*random(), r=sqrt(u);
    vec3 t=normalize(cross(abs(n.y)<.99?vec3(0,1,0):vec3(1,0,0),n));
    return normalize(t*(r*cos(a))+cross(n,t)*(r*sin(a))+n*sqrt(1.-u));
}
// P55: single-scattering GGX + Fresnel-reduced Lambertian base.
const float PI=3.14159265359;
void properties(int m,out float rough,out float metal){
    rough=.78;metal=0.;
    if(m==1)rough=.46;
    else if(m==2)rough=.82;
    else if(m==3||m==4)rough=.88;
    else if(m==5)rough=.42;
    else if(m==8)rough=.55;
    else if(m==7){rough=.32;metal=.85;}
    else if(m==6)rough=.73;
}
// P57: same world-space material scale, packing and per-plank seed as
// the realtime renderer. Explicit LOD is necessary for non-camera rays.
// Cone footprint is a conservative approximation, not ray differentials.
float materialHash(vec2 p){return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453);}
float materialNoise(vec2 p){
    vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
    return mix(mix(materialHash(i),materialHash(i+vec2(1,0)),f.x),
               mix(materialHash(i+vec2(0,1)),materialHash(i+vec2(1,1)),f.x),f.y);
}
float materialLod(float footprint,float scale,float size){
    return clamp(log2(max(footprint*scale*size,1.)),0.,log2(size));
}
vec4 photoVeneer(vec2 uv,float lod){
    vec4 a=textureLod(photoWood,uv,lod);
    if(photoScanned==0)return a;
    float w=smoothstep(.18,.82,materialNoise(uv*.37+vec2(13.71,7.19)));
    if(w<.005)return a;
    vec4 b=textureLod(photoWood,uv*vec2(.79,.617)+vec2(.381,.723),max(0.,lod-.34));
    return mix(a,b,w);
}
vec3 safeDetailNormal(vec3 base,vec3 geometric,vec3 gradient,vec3 view){
    vec3 n=normalize(base+gradient);
    if(dot(n,geometric)<.25||dot(n,view)<=.01)return base;
    return n;
}
void photoMaterial(Hit h,vec3 p,vec3 view,float footprint,inout vec3 a,inout vec3 n,inout float rough,inout float metal){
    if(photoPbr<3)return;
    vec3 g=normalize(h.geometric);
    int m=h.material;
    bool floorSurface=h.id==1&&abs(g.y)>.8;
    bool plaster=h.id==2&&dot(h.albedo,vec3(.2126,.7152,.0722))>.25;
    bool rug=h.id==4&&abs(g.y)>.8;
    if(photoRoomReady==1&&(floorSurface||plaster||rug)){
        vec2 uv,signN=vec2(1.);
        vec3 t,b;
        float layer,scale;
        a=h.albedo;
        vec2 slope=vec2(0);
        if(floorSurface){
            float row=floor((p.z+2.)/.19);
            vec2 board=vec2((p.x+2.5+mod(row,2.)*.6)/1.2,(p.z+2.)/.19);
            vec2 id=floor(board),f=fract(board);
            float variation=materialHash(id);
            vec2 span=vec2(mix(.69,.94,materialHash(id+vec2(31.,11.))),mix(.68,.92,materialHash(id+vec2(9.,53.))));
            signN=mix(vec2(-1.),vec2(1.),greaterThan(vec2(materialHash(id+vec2(3.,41.)),materialHash(id+vec2(17.,29.))),vec2(.5)));
            uv=f*span*signN+vec2(variation,materialHash(id+vec2(19.,7.)));
            t=vec3(1,0,0);b=vec3(0,0,1);layer=0.;scale=max(span.x/1.2,span.y/.19);
            vec2 edge=min(f,1.-f)*vec2(1.2,.19);
            float width=clamp(footprint,.0018,.035);
            vec2 bevel=clamp(edge/width,0.,1.);
            vec2 smoothEdge=bevel*bevel*(3.-2.*bevel);
            a*=mix(.82,1.15,variation)*mix(.72,1.,smoothEdge.x*smoothEdge.y);
            float tint=materialHash(id+vec2(23.,71.))-.5;
            a*=vec3(1.+.075*tint,1.+.025*tint,1.-.065*tint);
            slope=-.00045*6.*bevel*(1.-bevel)/width*mix(vec2(1.),vec2(-1.),greaterThan(f,vec2(.5)))*smoothEdge.yx;
        }else if(plaster){
            if(abs(g.y)>.5){t=vec3(1,0,0);b=vec3(0,0,1);}
            else if(abs(g.x)>.5){t=vec3(0,0,1);b=vec3(0,1,0);}
            else{t=vec3(1,0,0);b=vec3(0,1,0);}
            scale=photoRoomScanned==1?.5:1./.45;
            uv=vec2(dot(p,t),dot(p,b))*scale;layer=1.;
        }else{
            uv=p.xz/.24;t=vec3(1,0,0);b=vec3(0,0,1);scale=1./.24;layer=2.;
            vec2 edge=min(p.xz-vec2(-1.95,-.82),vec2(.65,1.03)-p.xz);
            float aa=max(.001,footprint);
            a*=mix(1.,.79,1.-smoothstep(.018-aa,.018+aa,min(edge.x,edge.y)));
        }
        float lod=materialLod(footprint,scale,512.);
        vec4 finish=textureLod(photoRoom,vec3(uv,layer),lod);
        if(plaster){
            float w=smoothstep(.18,.82,materialNoise(uv*1.7*.37+vec2(13.71,7.19)));
            if(w>=.005){
                vec4 second=textureLod(photoRoom,vec3(vec2(-uv.y,uv.x)*.731+vec2(.293,.817),layer),max(0.,lod-.45));
                vec2 q=second.rg*2.-1.;second.rg=vec2(q.y,-q.x)*.5+.5;
                finish=mix(finish,second,w);
            }
            float broad=materialNoise(uv*.51+vec2(7.7,11.3));
            a*=mix(.965,1.035,broad);
            rough=clamp(finish.a+.025*(broad-.5),.28,.98);
        }else rough=clamp(finish.a,.28,.98);
        vec2 xy=(finish.rg*2.-1.)*signN;
        float nz=sqrt(max(1.-dot(xy,xy),.01));
        rough=clamp(rough+.10*(1.-nz),.28,.98);
        n=safeDetailNormal(n,g,t*(xy.x+slope.x)+b*(xy.y+slope.y),view);
        a*=photoRoomScanned==1&&!rug?.5+finish.b:mix(.65,1.35,finish.b);
        metal=0.;a=clamp(a,vec3(.001),vec3(.95));return;
    }
    bool cloth=m==3||m==4,wood=m==1||m==5||m==8;
    if(photoMapsReady==0||(!cloth&&!wood))return;
    vec3 scale=cloth?vec3(3.125):m==8?vec3(2.857,.833,2.857):vec3(.833,2.857,2.857);
    vec3 q=p*scale,w=pow(abs(g),vec3(6.));w/=max(dot(w,vec3(1.)),.0001);
    float lod=materialLod(footprint,max(scale.x,max(scale.y,scale.z)),1024.);
    vec4 materialSample=vec4(0);vec3 grad=vec3(0);
    // Negligible axes can be skipped, with normalized remaining weights.
    float total=0.;
    for(int i=0;i<3;i++){
        float weight=w[i];if(weight<.005)continue;
        bool scanWood=wood&&photoScanned==1;
        vec2 uv=i==0?q.zy:i==1?(scanWood?q.zx:q.xz):(scanWood&&m!=8?q.yx:q.xy);
        vec4 sampleMap=cloth?textureLod(photoFabric,uv,lod):photoVeneer(uv,lod);
        vec2 xy=sampleMap.rg*2.-1.;
        vec3 d=i==0?vec3(0,xy.y,xy.x):i==1?(scanWood?vec3(xy.y,0,xy.x):vec3(xy.x,0,xy.y)):(scanWood&&m!=8?vec3(xy.y,xy.x,0):vec3(xy.x,xy.y,0));
        materialSample+=weight*sampleMap;grad+=weight*d;total+=weight;
    }
    materialSample/=max(total,.001);grad/=max(total,.001);
    grad-=g*dot(grad,g);
    n=safeDetailNormal(n,g,grad*(photoScanned==1?(cloth?.75:.50):(cloth?.45:.30)),view);
    a*=photoScanned==1?.5+materialSample.b:mix(.72,1.28,materialSample.b);
    rough=photoScanned==1?clamp(materialSample.a,cloth?.65:.28,.98):clamp(materialSample.a,.45,.96);
    a=clamp(a,vec3(.001),vec3(.95));
}
vec3 fresnelPbr(vec3 f0,float vh){
    float x=1.-clamp(vh,0.,1.);float x2=x*x;
    return f0+(1.-f0)*x2*x2*x;
}
float ggxD(float nh,float a2){
    float k=nh*nh*(a2-1.)+1.;
    return a2/max(PI*k*k,1e-8);
}
float specProbability(vec3 a,float metal){
    vec3 f0=mix(vec3(.04),a,metal);
    return clamp(dot(f0,vec3(.2126,.7152,.0722))+.12,.15,.85);
}
vec3 evalPbr(vec3 n,vec3 v,vec3 l,vec3 a,float rough,float metal,out float pdf){
    float nv=max(dot(n,v),0.),nl=max(dot(n,l),0.);
    pdf=0.;
    if(nv<=0.||nl<=0.)return vec3(0);
    vec3 hv=v+l;
    if(dot(hv,hv)<1e-8)return vec3(0);
    vec3 h=normalize(hv);
    float nh=max(dot(n,h),0.),vh=max(dot(v,h),1e-6);
    float alpha=rough*rough,a2=alpha*alpha;
    float D=ggxD(nh,a2);
    // Correlated Smith visibility, already divided by 4*NoL*NoV.
    float vis=.5/max(nl*sqrt(nv*nv*(1.-a2)+a2)+nv*sqrt(nl*nl*(1.-a2)+a2),1e-6);
    vec3 F=fresnelPbr(mix(vec3(.04),a,metal),vh);
    float ps=specProbability(a,metal);
    // Visible-normal GGX sampling (P56) has a different directional PDF
    // than sampling the complete distribution (P55). Keep them matched.
    float g1=2.*nv/max(nv+sqrt(nv*nv*(1.-a2)+a2),1e-6);
    float specPdf=photoPbr>=2?D*g1/max(4.*nv,1e-6):D*nh/(4.*vh);
    pdf=mix(nl/PI,specPdf,ps);
    return (1.-F)*a*(1.-metal)/PI+D*vis*F;
}
// Sample the GGX distribution of microfacet normals visible from V.
// Stretch the view, sample the projected disk, unstretch the normal.
vec3 visibleGgx(vec3 n,vec3 v,float alpha,float u,float phi){
    vec3 t=normalize(cross(abs(n.y)<.99?vec3(0,1,0):vec3(1,0,0),n));
    vec3 b=cross(n,t);
    vec3 vh=normalize(vec3(alpha*dot(v,t),alpha*dot(v,b),max(dot(v,n),1e-6)));
    float lensq=dot(vh.xy,vh.xy);
    vec3 t1=lensq>1e-12?vec3(-vh.y,vh.x,0.)*inversesqrt(lensq):vec3(1,0,0);
    vec3 t2=cross(vh,t1);
    float radius=sqrt(u),x=radius*cos(phi),y=radius*sin(phi);
    float s=.5*(1.+vh.z);
    y=mix(sqrt(max(1.-x*x,0.)),y,s);
    vec3 h=x*t1+y*t2+sqrt(max(1.-x*x-y*y,0.))*vh;
    vec3 m=normalize(vec3(alpha*h.xy,max(h.z,1e-6)));
    return normalize(t*m.x+b*m.y+n*m.z);
}
vec3 samplePbr(vec3 n,vec3 v,vec3 a,float rough,float metal){
    if(random()>=specProbability(a,metal))return cosineDir(n);
    float u=random(),phi=2.*PI*random();
    float alpha=rough*rough,a2=alpha*alpha;
    if(photoPbr>=2){
        vec3 h=visibleGgx(n,v,alpha,u,phi);
        if(dot(v,h)<=0.)return vec3(0);
        return reflect(-v,h);
    }
    float ct=sqrt((1.-u)/max(1.+(a2-1.)*u,1e-8));
    float st=sqrt(max(1.-ct*ct,0.));
    vec3 t=normalize(cross(abs(n.y)<.99?vec3(0,1,0):vec3(1,0,0),n));
    vec3 h=normalize(t*(st*cos(phi))+cross(n,t)*(st*sin(phi))+n*ct);
    if(dot(v,h)<=0.)return vec3(0);
    return reflect(-v,h);
}
// Project windows are sampling portals to a single exterior environment.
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
vec3 projectSky(vec3 d){
    vec3 daylight=mix(vec3(4.0,4.6,5.2),vec3(6.,7.,8.5),smoothstep(-.2,.7,d.y));
    return mix(vec3(6.,3.7,2.4),daylight,smoothstep(.10,.96,dayScale))*dayScale;
}
float portalWeight(int i,vec3 p,vec3 n){
    vec4 c=projectWindowCenter[i],w=projectWindowAxis[i];
    vec3 delta=c.xyz-p;float d2=max(dot(delta,delta),.04);
    vec3 l=delta*inversesqrt(d2),wn=vec3(-w.y,0.,w.x);
    // Keep every aperture sampleable even when its center is behind N.
    return max(.0001,4.*w.z*w.w*max(abs(dot(wn,l)),.08)*max(dot(n,l),.05)/(d2+4.*w.z*w.w));
}
float portalTotal(vec3 p,vec3 n){
    float total=0.;
    for(int i=0;i<8;i++){if(i>=projectWindowCount)break;total+=portalWeight(i,p,n);}
    return total;
}
// Area to solid-angle conversion, summing overlapping portal directions.
float portalPdf(vec3 p,vec3 n,vec3 d,float total){
    if(total<=0.)return 0.;
    float pdf=0.;
    for(int i=0;i<8;i++){
        if(i>=projectWindowCount)break;
        vec4 c=projectWindowCenter[i],w=projectWindowAxis[i];
        vec3 axis=vec3(w.x,0.,w.y),wn=vec3(-w.y,0.,w.x);
        float cosine=dot(wn,d);
        if(abs(cosine)<1e-5)continue;
        float t=dot(c.xyz-p,wn)/cosine;
        if(t<=.001)continue;
        vec3 q=p+d*t-c.xyz;
        if(abs(dot(q,axis))>w.z||abs(q.y)>w.w)continue;
        pdf+=portalWeight(i,p,n)/total*t*t/(4.*w.z*w.w*abs(cosine));
    }
    return pdf;
}
float powerMis(float a,float b){
    float scale=max(max(a,b),1e-8);
    a/=scale;b/=scale;return a*a/max(a*a+b*b,1e-8);
}
// Mobile Charlie / Neubelt approximation for the catalogue's linen and wool.
vec3 clothBrdf(vec3 n,vec3 v,vec3 l,vec3 a){
    float nl=max(dot(n,l),0.),nv=max(dot(n,v),.001);
    float nh=clamp(dot(n,normalize(v+l)),0.,1.);
    float d=(2.+2.04)*pow(max(1.-nh*nh,0.),1.02)/(2.*PI);
    return mix(a,vec3(.8),.22)*(.165*d/max(4.*(nl+nv-nl*nv),.08));
}
vec3 directLight(vec3 p,vec3 n,vec3 g,vec3 albedo,vec3 v,float rough,float metal,bool cloth,int receiver){
    if(projectMode==1){
        vec3 origin=p+g*.0005;
        vec3 artificial=vec3(0);
        if(projectLampCount>0){
            // Mixture of uniform and distance-weighted fixture sampling.
            // Keep every emitter reachable and divide by its selection PDF.
            int lamp=0;
            float prob=1.;
            if(projectLampCount>1){
                float weights[16];float power=0.;
                for(int j=0;j<16;j++){
                    if(j>=projectLampCount)break;
                    vec3 toLamp=projectLampPosition[j].xyz-origin;
                    weights[j]=projectLampPosition[j].w/(dot(toLamp,toLamp)+.18);
                    power+=weights[j];
                }
                float pick=random();
                for(int j=0;j<16;j++){
                    if(j>=projectLampCount)break;
                    lamp=j;
                    prob=power>.0001?.83*weights[j]/power+.17/float(projectLampCount):1./float(projectLampCount);
                    pick-=prob;if(pick<=0.)break;
                }
            }
            vec4 source=projectLampPosition[lamp];
            vec2 disc=vec2(random(),random())*2.-1.;
            vec3 axis=normalize(projectLampDirection[lamp].xyz);
            vec3 u=normalize(cross(axis,abs(axis.y)<.95?vec3(0,1,0):vec3(1,0,0)));
            vec3 delta=source.xyz+(u*disc.x+cross(axis,u)*disc.y)*.034-origin;
            float distance=length(delta);vec3 dir=delta/max(distance,.0001);
            float nl=max(dot(n,dir),0.);
            if(receiver!=113+int(projectLampDirection[lamp].w+.5)&&distance>.003&&nl>0.&&dot(g,dir)>0.&&scene(origin,dir,distance-.002,true).id==0){
                float pdf;vec3 f=evalPbr(n,v,dir,albedo,rough,metal,pdf);
                if(cloth)f+=clothBrdf(n,v,dir,albedo);
                float beam=.085+.915*pow(max(dot(-dir,projectLampDirection[lamp].xyz),0.),1.85);
                artificial=shadowTransmission*f*nl*lampTint*(source.w*beam/prob/(distance*distance+.18));
            }
        }
        float total=portalTotal(origin,n);
        vec3 sun=normalize(vec3(-.44,dayScale>.8?.65:.28,-.85));
        if(dayScale>.3&&dot(n,sun)>0.&&projectWindowCount>0){
            vec3 sl=normalize(sun+.015*vec3(random()-.5,random()-.5,random()-.5));
            float allWindows=total;
            if(allWindows>0.&&portalPdf(origin,n,sl,allWindows)>0.&&scene(origin,sl,100.,true).id==0){
                float pdf;vec3 bs=evalPbr(n,v,sl,albedo,rough,metal,pdf);
                artificial+=bs*shadowTransmission*dayScale*max(dot(sl,n),0.)*mix(vec3(5.,2.2,1.),vec3(4.,3.55,2.77),smoothstep(.62,1.,dayScale));
            }
        }
        if(total<=0.)return artificial;
        float choice=random()*total;int i=projectWindowCount-1;
        for(int k=0;k<8;k++){if(k>=projectWindowCount)break;choice-=portalWeight(k,origin,n);if(choice<=0.){i=k;break;}}
        vec4 c=projectWindowCenter[i],w=projectWindowAxis[i];
        vec3 lp=c.xyz+vec3(w.x,0.,w.y)*((random()*2.-1.)*w.z)+vec3(0.,(random()*2.-1.)*w.w,0.);
        vec3 delta=lp-origin;float d2=dot(delta,delta);
        if(d2<1e-6)return artificial;
        vec3 l=delta*inversesqrt(d2);float nl=max(dot(n,l),0.);
        if(nl<=0.||dot(g,l)<=0.)return artificial;
        // Trace beyond the aperture: reveals, mullions and other rooms can
        // block daylight. Never illuminate through an opaque wall.
        if(scene(origin,l,100.,true).id!=0)return artificial;
        float lightPdf=portalPdf(origin,n,l,total);
        if(lightPdf<=1e-8)return artificial;
        float bsdfPdf;vec3 f=evalPbr(n,v,l,albedo,rough,metal,bsdfPdf);
        if(cloth)f+=clothBrdf(n,v,l,albedo);
        return artificial+shadowTransmission*f*projectSky(l)*nl*powerMis(lightPdf,bsdfPdf)/lightPdf;
    }
    // Next-event estimation: one uniformly sampled rectangular emitter.
    float lampProbability=lampOn==1?.5:0.;
    if(photoPbr>=2&&lampOn==1){
        // Estimate projected solid angle times source luminance. A nonzero
        // lower bound keeps both rectangular emitters sampleable.
        vec3 dl=vec3(0,2.60,0)-p,dw=vec3(0,1.55,-2.11)-p;
        float l2=max(dot(dl,dl),.05),w2=max(dot(dw,dw),.05);
        vec3 l=dl*inversesqrt(l2),w=dw*inversesqrt(w2);
        float el=10.774*.48*max(l.y,0.)*max(dot(n,l),.05)/l2;
        float ew=6.8596*dayScale*2.52*max(-w.z,0.)*max(dot(n,w),.05)/w2;
        lampProbability=clamp(el/max(el+ew,1e-6),.08,.92);
    }
    bool ceiling=lampOn==1&&random()<lampProbability;
    float invPdf=ceiling?1./lampProbability:1./max(1.-lampProbability,1e-6);
    vec3 lp,ln,le;float area;
    if(ceiling){
        lp=vec3((random()-.5)*.8,2.60,(random()-.5)*.6);
        ln=vec3(0,-1,0);le=vec3(15.,10.,6.);area=.48;
    }else{
        lp=vec3((random()-.5)*1.8,.85+random()*1.4,-2.11);
        ln=vec3(0,0,1);le=vec3(6.,7.,8.)*dayScale;area=2.52;
    }
    vec3 delta=lp-p;float dist2=dot(delta,delta);float dist=sqrt(dist2);vec3 l=delta/max(dist,.001);
    float cs=max(dot(n,l),0.),cl=max(dot(ln,-l),0.);
    if(cs*cl<=0.||dot(g,l)<=0.)return vec3(0);
    Hit shadow=scene(p+g*.002,l,dist-.004,true);
    if(shadow.id!=0)return vec3(0);
    if(photoPbr>=1){
        float pdf;
        vec3 f=evalPbr(n,v,l,albedo,rough,metal,pdf);
        return f*le*(area*invPdf*cs*cl/max(dist2,.001));
    }
    return albedo*le*(area*invPdf*cs*cl/(3.14159265*max(dist2,.001)));
}
vec3 path(vec3 o,vec3 d,Hit firstHit,bool cached){
    vec3 radiance=vec3(0), throughput=vec3(1);
    float coneWidth=0.,coneSpread=1.26/max(resolution.y,1.);
    float previousPdf=0.;vec3 previousNormal=vec3(0,1,0);
    for(int i=0;i<5;i++){
        if(i>=bounceLimit)break;
        // GLSL ES 3.00 forbids selecting a struct with the conditional operator.
        Hit h;
        if(i==0 && cached) h=firstHit;
        else h=scene(o,d,100.,false);
        // Treat architectural glass as thin sheets. Keep the primary
        // direction through parallel interfaces, with Fresnel reflections.
        // Leave the ray origin unchanged for portal PDF / MIS evaluation.
        if(projectMode==1){
            float covered=0.;
            for(int pane=0;pane<10;pane++){
                if(h.id!=12&&h.id!=13)break;
                float opacity=float(h.material)/255.;
                float edge=pow(1.-clamp(-dot(d,h.n),0.,1.),5.);
                float r=h.id==12?.042+.958*edge:0.;
                vec3 reflected=reflect(d,h.n);
                vec3 tint=h.id==13?h.albedo*.67:h.albedo*.24;
                radiance+=throughput*(opacity*tint*dayScale+(1.-opacity)*r*outsideView(reflected,dayScale));
                throughput*=mix(vec3(1.),h.albedo,opacity*.35)*(1.-opacity)*(1.-r);
                covered+=h.t+.00055;
                h=scene(o+d*covered,d,100.,false);
            }
            if(h.id==12||h.id==13)break;
            if(h.id!=0)h.t+=covered;
        }
        if(h.id==0){
            if(projectMode==1){
                // Measured windows are the defined exterior light openings.
                // Reject sky rays that escape through tiny wall/roof joins.
                vec3 portalNormal=i>0?previousNormal:d;
                float lp=portalPdf(o,portalNormal,d,portalTotal(o,portalNormal));
                if(projectWindowCount>0&&lp<=0.)break;
                float weight=i>0&&previousPdf>0.?powerMis(previousPdf,lp):1.;
                radiance+=throughput*(i==0||previousPdf==0.?outsideView(d,dayScale):projectSky(d))*weight;
            }else if(i==0)radiance+=throughput*vec3(.8,1.05,1.3)*dayScale;
            break;
        }
        if(projectMode==1&&h.id==9){
            o+=d*h.t+h.geometric*.00065;
            d=reflect(d,h.geometric);throughput*=vec3(.94,.955,.965);
            previousPdf=0.;previousNormal=h.geometric;
            continue;
        }
        if(projectMode==1&&h.id==79){
            radiance+=throughput*vec3(3.2,2.65,1.93);break;
        }
        if(projectMode==1&&h.id==78)radiance+=throughput*h.albedo*vec3(.32,.276,.218);
        if(projectMode==1&&h.id>=14&&h.id<78){
            bool lit=false;
            for(int j=0;j<16;j++){
                if(j>=projectLampCount)break;
                if(int(projectLampDirection[j].w+.5)==h.id-13)lit=true;
            }
            if(lit){
                if(i==0)radiance+=throughput*3.8*lampTint;
                break;
            }
        }
        vec3 p=o+d*h.t,n=h.n,a=surface(h,p);
        if(h.id==11&&lampOn==1&&n.y<-.3){if(i==0)radiance+=throughput*vec3(15.,10.,6.);break;}
        float rough,metal;properties(h.material,rough,metal);
        if(projectMode==1){rough=max(.045,float(h.material%32)/31.);metal=float((h.material/32)%32)/31.;}
        vec3 v=-d;
        if(photoPbr>=3&&projectMode==0){
            coneWidth+=h.t*coneSpread;
            float footprint=clamp(coneWidth/max(abs(dot(h.geometric,v)),.15),.0001,2.);
            photoMaterial(h,p,v,footprint,a,n,rough,metal);
        }
        bool cloth=projectMode==1&&h.material>=1024;
        radiance+=throughput*directLight(p,n,h.geometric,a,v,rough,metal,cloth,h.id);
        if(i+1>=bounceLimit)break;
        if(projectMode==1&&i>0){
            float survive=clamp(max(throughput.x,max(throughput.y,throughput.z))*1.65,.33,1.);
            if(random()>survive)break;
            throughput/=survive;
        }
        o=p+h.geometric*(projectMode==1?.0005:.002);
        if(photoPbr>=1){
            d=samplePbr(n,v,a,rough,metal);
            if(dot(d,h.geometric)<=0.||dot(n,d)<=0.)break;
            float pdf;
            vec3 f=evalPbr(n,v,d,a,rough,metal,pdf);
            if(cloth)f+=clothBrdf(n,v,d,a);
            if(pdf<=1e-8)break;
            throughput*=f*(max(dot(n,d),0.)/pdf);
            previousPdf=pdf;previousNormal=n;
            if(photoPbr>=3)coneSpread=min(1.,coneSpread+.16*rough*rough);
        }else{
            throughput*=a;d=cosineDir(n);
            previousPdf=max(dot(n,d),0.)/PI;previousNormal=n;
            if(dot(d,h.geometric)<=0.)break;
        }
    }
    return max(radiance,vec3(0));
}
vec3 cameraRay(vec2 pixel){
    vec2 uv=pixel/resolution;
    vec3 f=normalize(vec3(sin(yaw)*cos(pitch),sin(pitch),-cos(yaw)*cos(pitch)));
    vec3 r=normalize(cross(f,vec3(0,1,0))),up=cross(r,f);
    vec2 screen=(uv*2.-1.)*vec2(resolution.x/resolution.y,1.);
    return normalize(f+.63*(r*screen.x+up*screen.y));
}
uniform highp vec3 cameraEye;
void main(){
#ifdef PRIMARY_PASS
    vec3 d=cameraRay(gl_FragCoord.xy);
    Hit h=scene(cameraEye,d,100.,false);
    // Split depth into exactly representable coarse units and a small residual.
    float coarse=floor(h.t*128.)/128.;
    cachedDepth=vec4(coarse,h.t-coarse,float(h.id),0.);
    cachedNormal=vec4(h.n,0.);
    cachedGeometric=vec4(h.geometric,0.);
    cachedAlbedo=vec4(h.albedo,float(h.material));
#else
    ivec2 pixel=ivec2(gl_FragCoord.xy);
    uvec2 pix=uvec2(pixel);
    bool cached=usePrimaryCache==1;
    Hit firstHit=Hit(100.,vec3(0),vec3(0),0,vec3(0),0);
    vec4 previous=sampleIndex==0?vec4(0.):texelFetch(history,pixel,0);
    // Negative alpha is a persistent convergence flag, with the frozen sample count.
    if(adaptiveSampling==1&&sampleIndex>0&&previous.a<0.){
        color=previous;return;
    }
    vec3 centerDir=vec3(0.);
    if(cached)centerDir=cameraRay(gl_FragCoord.xy);
    if(cached){
        vec4 info=texelFetch(primaryDepth,pixel,0);
        // P77: only edge pixels need stochastic first intersections.
        // Interior pixels continue using the cached center ray.
        if(hybridEdgeAA==1&&hybridEdge(pixel,info))cached=false;
        firstHit.t=info.x+info.y;
        firstHit.id=int(info.z+.5);
        if(cached&&firstHit.id!=0){
            firstHit.n=normalize(texelFetch(primaryNormal,pixel,0).xyz);
            firstHit.geometric=normalize(texelFetch(primaryGeometric,pixel,0).xyz);
            vec4 mat=texelFetch(primaryAlbedo,pixel,0);
            firstHit.albedo=mat.xyz;firstHit.material=int(mat.w+.5);
        }
    }
    vec3 sum=vec3(0.);
    float sumMoment=0.;
    for(int j=0;j<4;j++){
        if(j>=batchCount)break;
        int s=sampleIndex+j;
        rng=(pix.x+1u)*1973u^(pix.y+1u)*9277u^uint(s+1)*26699u;
        rng|=1u;
        vec2 jitter=vec2(random(),random())-.5;
        vec3 d=cached?centerDir:cameraRay(gl_FragCoord.xy+jitter);
        vec3 v=min(path(cameraEye,d,firstHit,cached),vec3(32.));
        if(lowPrecision==1)v=v/(1.+v);
        sum+=v;
        if(adaptiveSampling==1){float l=dot(v,vec3(.2126,.7152,.0722));sumMoment+=l*l;}
    }
    float n=float(batchCount),total=float(sampleIndex+batchCount);
    vec3 mean=previous.rgb+(sum-previous.rgb*n)/total;
    float moment=1.;
    if(adaptiveSampling==1){
        moment=previous.a+(sumMoment-previous.a*n)/total;
        // Conservative floor accounts for FP16 moment rounding.
        float l=dot(mean,vec3(.2126,.7152,.0722));
        float variance=max(moment-l*l,.002*max(moment,l*l)+.00002);
        float error=1.96*sqrt(variance/max(total-1.,1.));
        float minimum=projectMode==1?(l<.025?20.:l>.16?8.:12.):(l<.025?128.:64.);
        // The stopping rule is heuristic; dark pixels keep a higher minimum.
        // Check every 32 samples, and keep the original mean when frozen.
        if(total>=minimum && (int(total)&(projectMode==1?3:31))==0 && error<(projectMode==1?max(.0045,.082*l):max(.0025,.045*l)))
            moment=-total;
    }
    color=vec4(mean,moment);
#endif
}
