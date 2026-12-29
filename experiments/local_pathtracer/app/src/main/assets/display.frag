#version 300 es
precision highp float;
precision highp int;
uniform sampler2D image;
uniform vec2 size;
uniform int lowPrecision;
uniform int denoise;
uniform int samples;
uniform int guided;
uniform int projectPhotoTone,photoAutoExposure;
uniform highp sampler2D photoExposureMap;
uniform highp sampler2D guideDepth;
uniform sampler2D guideNormal;
uniform highp sampler2D guideAlbedo;
float geometryWeight(vec2 a,vec2 b){
 if(guided==0)return 1.;
 vec4 d=texture(guideDepth,a),e=texture(guideDepth,b);
 if(abs(d.z-e.z)>.25)return 0.;
 float z=d.x+d.y,zz=e.x+e.y;
 if(z<=0.||zz<=0.)return z<=0.&&zz<=0.?1.:0.;
 vec3 n=texture(guideNormal,a).xyz,m=texture(guideNormal,b).xyz;
 vec4 ca=texture(guideAlbedo,a),cb=texture(guideAlbedo,b);
 if(projectPhotoTone==1&&abs(ca.a-cb.a)>1.5)return 0.;
 vec3 delta=ca.rgb-cb.rgb;
 return exp(-abs(z-zz)/max(.02,z*.04)-8.*dot(delta,delta))*pow(max(dot(n,m),0.),12.);
}
out vec4 color;

vec3 mapped(vec3 c){
    if(lowPrecision!=0)return c;
    if(projectPhotoTone==1){
        float exposure=photoAutoExposure==1?clamp(texelFetch(photoExposureMap,ivec2(0),0).r,.34,2.1):1.;
        vec3 balance=photoAutoExposure==1?clamp(texelFetch(photoExposureMap,ivec2(0),0).gba,.88,1.14):vec3(1.);
        vec3 x=max(c*exposure*balance,vec3(0));
        float peak=max(x.r,max(x.g,x.b));
        x=mix(x,vec3(dot(x,vec3(.2126,.7152,.0722))),.17*smoothstep(.9,4.,peak));
        x/=1.+.095*max(peak-1.,0.);
        // Filmic shoulder retains window detail while lifting interior mids.
        return clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.);
    }
    return c/(1.+c);
}
void main(){
    vec2 uv=gl_FragCoord.xy/size;
    vec3 center=mapped(texture(image,uv).rgb);
    vec3 c=center;
    // Reject isolated bright outliers only on matching surfaces.
    if(denoise>=2 && guided==1 && samples>=4){
        vec2 s=1./vec2(textureSize(image,0));
        vec3 mean=vec3(0.);float wsum=0.,m2=0.;
        const vec3 lum=vec3(.2126,.7152,.0722);
        for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){
            if(x==0&&y==0)continue;
            vec2 p=clamp(uv+vec2(float(x),float(y))*s,s*.5,1.-s*.5);
            float w=geometryWeight(uv,p);
            vec3 v=mapped(texture(image,p).rgb);float l=dot(v,lum);
            mean+=w*v;m2+=w*l*l;wsum+=w;
        }
        if(wsum>3.){
            mean/=wsum;float l=dot(mean,lum);
            float sigma=sqrt(max(0.,m2/wsum-l*l));
            float excess=dot(center,lum)-l;
            float threshold=max(.035,3.*sigma);
            center=mix(center,mean,smoothstep(threshold,threshold*2.,excess));
            c=center;
        }
    }
    if(denoise>0 && samples>=4){
        vec2 stepUV=1./vec2(textureSize(image,0));
        float strength=clamp(sqrt(128./float(samples)),.35,1.5);
        float sigma=.035+.09*strength;
        vec3 sum=center;
        float weight=1.;
        for(int y=-1;y<=1;y++){
            for(int x=-1;x<=1;x++){
                if(x==0&&y==0)continue;
                vec3 v=mapped(texture(image,uv+vec2(float(x),float(y))*stepUV).rgb);
                vec3 delta=v-center;
                float w=exp(-dot(delta,delta)/(2.*sigma*sigma)-.55*float(x*x+y*y));
                w*=geometryWeight(uv,uv+vec2(float(x),float(y))*stepUV);
                sum+=v*w;
                weight+=w;
            }
        }
        // A converged image needs less bilateral averaging.
        float blend=mix(.85,.25,smoothstep(128.,1024.,float(samples)));
        c=mix(center,sum/weight,blend);
        // Wider geometry-guided spatial filter for low sample counts.
        // Preserve the original bilateral path when no geometry guide exists.
        if(guided==1 && denoise>=2){
            // P76: progressively reduce the broad filter as Monte Carlo
            // noise falls. Preserve the original footprint below 32 spp.
            float broad=1.-smoothstep(24.,projectPhotoTone==1?96.:256.,float(samples));
            float medium=1.-smoothstep(128.,768.,float(samples));
            vec3 accum=c*4.;float total=4.;
            for(int ring=1;ring<=3;ring++){
                float ringWeight=ring==3?broad:ring==2?medium:1.;
                if(ringWeight<=0.)continue;
                float stride=float(1<<(ring-1));
                for(int k=0;k<8;k++){
                    vec2 offset=vec2(float(k%3-1),float(k/3-1));
                    if(k>=4)offset=vec2(float((k+1)%3-1),float((k+1)/3-1));
                    vec2 p=clamp(uv+offset*stepUV*stride,stepUV*.5,1.-stepUV*.5);
                    float geom=geometryWeight(uv,p);
                    if(geom<=0.)continue;
                    vec3 v=mapped(texture(image,p).rgb);
                    vec3 delta=v-c;
                    float w=ringWeight*geom*exp(-dot(delta,delta)/max(.012,4.*sigma*sigma));
                    accum+=v*w;total+=w;
                }
            }
            // Do not repeatedly blur the converged one-pixel detail.
            float detailRetention=smoothstep(128.,1024.,float(samples));
            c=mix(accum/total,c,.8*detailRetention);
        }
    }
    // Project-specific finish filter: use the geometry-guided local estimate
    // rather than a noisy center sample to weight a wider neighborhood.
    // This is a conservative spatial filter, not an AI denoiser.
    if(projectPhotoTone==1&&guided==1&&denoise>=2&&samples>=4){
        vec2 s=1./vec2(textureSize(image,0));
        vec3 accum=c*3.;float total=3.;
        // Albedo is a noise-free primary-hit guide. Re-inject only local
        // material detail from matching surfaces, never raw path-tracing noise.
        vec3 pigment=texture(guideAlbedo,uv).rgb;
        vec3 localPigment=pigment*3.;
        float strength=clamp(sqrt(64./float(samples)),.28,1.5);
        float sigma=.085+.12*strength;
        for(int y=-2;y<=2;y++)for(int x=-2;x<=2;x++){
            if(x==0&&y==0)continue;
            vec2 q=clamp(uv+vec2(float(x),float(y))*s*1.5,s*.5,1.-s*.5);
            float g=geometryWeight(uv,q);
            if(g<.005)continue;
            vec3 sampleColor=mapped(texture(image,q).rgb);
            vec3 delta=sampleColor-c;
            vec3 err=texture(guideAlbedo,q).rgb-pigment;
            float textile=step(1023.,texture(guideAlbedo,uv).a);
            float w=g*exp(-dot(delta,delta)/(2.*sigma*sigma)-.18*float(x*x+y*y)-(18.+42.*textile)*dot(err,err));
            accum+=sampleColor*w;total+=w;
            localPigment+=texture(guideAlbedo,q).rgb*w;
        }
        c=mix(c,accum/total,clamp(.65*strength,.22,.85));
        vec3 meanColor=localPigment/total;
        vec3 contrast=(pigment-meanColor)/(.09+meanColor);
        if(texture(guideDepth,uv).z<11.5)c*=1.+clamp(contrast,vec3(-.12),vec3(.12))*.72*(1.-c);
    }
    // Conservative contrast-adaptive sharpening for converged upscaled images.
    // Experimental baseline, not AMD FSR.
    if(denoise>0 && guided==0 && samples>=32 && size.x>float(textureSize(image,0).x)*1.2){
        vec2 s=1./vec2(textureSize(image,0));
        vec3 a=mapped(texture(image,uv+vec2(s.x,0.)).rgb);
        vec3 b=mapped(texture(image,uv-vec2(s.x,0.)).rgb);
        vec3 d=mapped(texture(image,uv+vec2(0.,s.y)).rgb);
        vec3 e=mapped(texture(image,uv-vec2(0.,s.y)).rgb);
        vec3 lo=min(center,min(min(a,b),min(d,e)));
        vec3 hi=max(center,max(max(a,b),max(d,e)));
        vec3 detail=center-(a+b+d+e)*.25;
        c=clamp(c+detail*.18,lo,hi);
    }
    color=vec4(pow(clamp(c,0.,1.),vec3(1./2.2)),1.);
}
