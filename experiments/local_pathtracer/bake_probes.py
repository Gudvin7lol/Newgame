"""P16: offline diffuse GI, two reflected bounces, directional probe volumes.
The static HD and REF scenes use the same positions and triangles as PreviewMesh.
No direct sky in the probes: direct lighting remains a separate raster pass.
RGBA16F: 4 first-order SH-like RGB coefficients per light group and scene;
alpha stores a validity mask for interpolating around embedded probes.
"""
from pathlib import Path
import json,struct,sys
import numpy as np
import trimesh
from trimesh.ray.ray_pyembree import RayMeshIntersector

ROOT=Path(__file__).resolve().parent/'app/src/main/assets'
PHOTO='--environment' in sys.argv
PREFIX='photo_' if PHOTO else ''
DAY=np.frombuffer((ROOT/'environment_day.bin').read_bytes(),dtype='<f4').astype(float) if PHOTO else np.array([6.,7.,8.])
ENV=np.frombuffer((ROOT/'environment.rgba16f').read_bytes(),dtype='<f2').reshape(512,1024,4)[:,:,:3].astype(float) if PHOTO else None
assert DAY.shape==(3,) and np.isfinite(DAY).all()
NX,NY,NZ=9,5,7
LO=np.array([-2.30,.18,-1.78])
HI=np.array([2.30,2.52,1.78])
SAMPLES=256
rng=np.random.default_rng(16)
WALL=[.75,.68,.58]; OAK=[.40,.23,.11]
# Mirrors the analytic room shell in PreviewMesh.java.
ROOM=[
 ([-2.6,-.12,-2.1],[2.6,0,2.1],OAK),
 ([-2.6,2.7,-2.1],[2.6,2.82,2.1],[.82]*3),
 ([-2.6,0,-2.1],[-2.5,2.7,2.1],WALL),
 ([2.5,0,-2.1],[2.6,2.7,2.1],WALL),
 ([-2.5,0,2],[2.5,2.7,2.1],WALL),
 ([-2.5,0,-2.1],[-.9,2.7,-2],WALL),
 ([.9,0,-2.1],[2.5,2.7,-2],WALL),
 ([-.9,0,-2.1],[.9,.85,-2],WALL),
 ([-.9,2.25,-2.1],[.9,2.7,-2],WALL),
 ([-.025,.85,-2.07],[.025,2.25,-1.98],[.12]*3),
 ([-.9,1.52,-2.07],[.9,1.57,-1.98],[.12]*3),
 ([-1.95,.002,-.82],[.65,.015,1.03],[.53,.49,.42]),
]
# Shared with PreviewMesh.loadRoomDetails: metres, linear RGB, surface ID.
DETAILS=[]
names=set()
for line in (ROOT/'room_details.csv').read_text().splitlines():
    line=line.strip()
    if not line or line.startswith('#'):continue
    values=line.split(',')
    assert len(values)==11 and values[0] not in names
    names.add(values[0])
    v=np.array([float(x) for x in values[1:]],dtype=float)
    assert np.isfinite(v).all() and (v[:3]<v[3:6]).all()
    assert (v[6:9]>=0).all() and (v[6:9]<=1).all()
    assert v[9] in (0,2)
    DETAILS.append((v[:3],v[3:6],v[6:9]))
assert len(DETAILS)==25
ROOM+=DETAILS
print('ROOM_DETAILS_OK',len(DETAILS),'boxes',len(DETAILS)*12,'triangles',flush=True)
TABLE=[([-1.35,.445,-.15],[.05,.51,.65],OAK)]
for x in (-1.27,-.06):
    for z in (-.08,.53):
        TABLE.append(([x,.015,z],[x+.055,.445,z+.055],[.045]*3))
def boxes(items):
    tris=[];colors=[]
    for lo,hi,c in items:
        lo=np.array(lo);hi=np.array(hi)
        m=trimesh.creation.box(extents=hi-lo)
        m.apply_translation((lo+hi)*.5)
        tris.append(m.triangles);colors.append(np.broadcast_to(c,(12,3)))
    return np.concatenate(tris),np.concatenate(colors)
def read_scene(name):
    if name=='HD':
        raw=(ROOT/'scene_hd.mesh').read_bytes()
        magic,w,n,t=struct.unpack_from('<4sIII',raw)
        assert magic==b'ZPT3' and w==1024
        offset=16+((n*2+w-1)//w)*w*16
        p=np.frombuffer(raw,offset=offset,count=t*28,dtype='<f4').reshape(t,7,4)
        v=p[:,0,:3]
        tris=np.stack([v,v+p[:,1,:3],v+p[:,2,:3]],axis=1)
        colors=p[:,6,:3].copy()
        # Metals contribute less diffuse energy.
        colors[p[:,6,3].astype(int)%10==7]*=.15
        rt,rc=boxes(ROOM)
    else:
        raw=(ROOT/'reference.mesh').read_bytes()
        magic,t,layers=struct.unpack_from('<4sII',raw)
        assert magic==b'ZRF1'
        p=np.frombuffer(raw,offset=12,dtype='<f4').reshape(t,3,13)
        tris=p[:,:,:3]
        layer=p[:,0,9].astype(int)-10
        assert (layer>=0).all() and (layer<layers).all()
        # Centroid texel approximates each triangle's diffuse reflectance.
        uv=p[:,:,11:13].mean(axis=1)%1.
        xy=np.minimum((uv*1024).astype(int),1023)
        base=np.frombuffer((ROOT/'reference_base.rgba').read_bytes(),dtype=np.uint8).reshape(layers,1024,1024,4)
        orm=np.frombuffer((ROOT/'reference_orm.rgba').read_bytes(),dtype=np.uint8).reshape(layers,1024,1024,4)
        srgb=base[layer,xy[:,1],xy[:,0],:3]/255.
        colors=np.where(srgb<=.04045,srgb/12.92,((srgb+.055)/1.055)**2.4)
        colors*=1-orm[layer,xy[:,1],xy[:,0],2:3]/255.
        rt,rc=boxes(ROOM+TABLE)
    tris=np.concatenate([rt,tris]);colors=np.concatenate([rc,colors])
    valid=np.linalg.norm(np.cross(tris[:,1]-tris[:,0],tris[:,2]-tris[:,0]),axis=1)>1e-10
    tris=tris[valid];colors=colors[valid]
    mesh=trimesh.Trimesh(vertices=tris.reshape(-1,3),faces=np.arange(len(tris)*3).reshape(-1,3),process=False)
    return RayMeshIntersector(mesh),mesh.face_normals,np.clip(colors,0,.95),len(tris)

def hit(ray,o,d):
    p,ids,face=ray.intersects_location(o,d,multiple_hits=False)
    return p,np.asarray(ids,dtype=int),np.asarray(face,dtype=int)
def direct(ray,p,n):
    # Same four window quadrature samples as the realtime shader.
    result=np.zeros((len(p),2,3))
    o=p+n*.003
    lights=[([x,y,-2.11],DAY,.63,[0,0,1],0) for y in (1.2,1.9) for x in (-.45,.45)]
    lights.extend(([x,2.60,z],[15.,10.,6.],.12,[0,-1,0],1) for x in (-.20,.20) for z in (-.15,.15))
    for pos,radiance,area,ln,group in lights:
        delta=np.array(pos)-p;dist=np.linalg.norm(delta,axis=1)
        d=delta/np.maximum(dist[:,None],.001)
        w=np.maximum(np.einsum('ij,ij->i',n,d),0)*np.maximum(-d@np.array(ln),0)
        ids=np.flatnonzero(w>0)
        if not len(ids):continue
        sd=np.array(pos)-o[ids];length=np.linalg.norm(sd,axis=1)
        sd/=np.maximum(length[:,None],.001)
        q,k,_=hit(ray,o[ids],sd)
        visible=np.ones(len(ids),dtype=bool)
        visible[k]=np.linalg.norm(q-o[ids[k]],axis=1)>=length[k]-.005
        k=ids[visible]
        result[k,group]+=np.array(radiance)*((area/np.pi)*w[k]/np.maximum(dist[k]**2,.01))[:,None]
    return result
def cosine(n):
    u=rng.random(len(n));phi=rng.random(len(n))*2*np.pi
    axis=np.zeros_like(n);axis[:,1]=1;axis[np.abs(n[:,1])>.99]=[1,0,0]
    t=np.cross(axis,n);t/=np.maximum(np.linalg.norm(t,axis=1,keepdims=True),1e-12)
    return t*(np.sqrt(u)*np.cos(phi))[:,None]+np.cross(n,t)*(np.sqrt(u)*np.sin(phi))[:,None]+n*np.sqrt(1-u)[:,None]

# Deterministic near-uniform sphere; independent random rotation per bake is unnecessary.
i=np.arange(SAMPLES)
y=1-2*(i+.5)/SAMPLES;phi=i*np.pi*(3-np.sqrt(5))
dirs=np.stack([np.sqrt(1-y*y)*np.cos(phi),y,np.sqrt(1-y*y)*np.sin(phi)],axis=1)
assert np.allclose(np.linalg.norm(dirs,axis=1),1)
# Verify coefficient normalization for a constant radiance field.
assert np.max(np.abs(dirs.mean(axis=0)))<.002
grid=np.array([[x,y,z] for z in np.linspace(LO[2],HI[2],NZ) for y in np.linspace(LO[1],HI[1],NY) for x in np.linspace(LO[0],HI[0],NX)])
o=np.repeat(grid,SAMPLES,axis=0);d=np.tile(dirs,(len(grid),1))
vol=np.zeros((NZ,NY,NX*16,4),dtype='<f2')
report=[]
# P44: directional visibility moments, shared by both light environments.
# Each 8x8 octahedral tile describes the distance field around one probe.
# Layout x = probe.x*8+u; y = (scene*35+z*5+y)*8+v.
VIS_SIZE=8
uv=(np.arange(VIS_SIZE)+.5)/VIS_SIZE*2-1
ox,oy=np.meshgrid(uv,uv)
oz=1-np.abs(ox)-np.abs(oy)
fold=oz<0
vx=np.where(fold,(1-np.abs(oy))*np.where(ox>=0,1,-1),ox)
vy=np.where(fold,(1-np.abs(ox))*np.where(oy>=0,1,-1),oy)
oct_dirs=np.stack([vx,vy,oz],axis=-1).reshape(-1,3)
oct_dirs/=np.linalg.norm(oct_dirs,axis=1,keepdims=True)
kernel=np.maximum(dirs@oct_dirs.T,0)**24
kernel/=np.maximum(kernel.sum(axis=0,keepdims=True),1e-12)
visibility_atlas=np.zeros((2*NZ*NY*VIS_SIZE,NX*VIS_SIZE,2),dtype='<f2')
for scene_id,name in enumerate(('HD','REF')):
    ray,normals,albedo,triangles=read_scene(name)
    p,ids,face=hit(ray,o,d)
    assert len(ids)>len(o)*.70
    if not PHOTO:
        distances=np.full(len(o),6.,dtype=float)
        distances[ids]=np.clip(np.linalg.norm(p-o[ids],axis=1),0,6)
        distances=distances.reshape(len(grid),SAMPLES)
        mean=distances@kernel
        second=(distances**2)@kernel
        assert np.isfinite(mean).all() and np.isfinite(second).all()
        assert np.min(second-mean**2)>-1e-9
        moments=np.stack([mean,second],axis=-1).reshape(NZ,NY,NX,VIS_SIZE,VIS_SIZE,2)
        atlas=moments.transpose(0,1,3,2,4,5).reshape(NZ*NY*VIS_SIZE,NX*VIS_SIZE,2)
        visibility_atlas[scene_id*NZ*NY*VIS_SIZE:(scene_id+1)*NZ*NY*VIS_SIZE]=atlas
    n=normals[face].copy()
    exiting=np.einsum('ij,ij->i',n,d[ids])>0
    exit_counts=np.bincount(ids[exiting]//SAMPLES,minlength=len(grid))
    close_counts=np.bincount(ids[np.linalg.norm(p-o[ids],axis=1)<.06]//SAMPLES,minlength=len(grid))
    valid=(exit_counts<SAMPLES*.60)&(close_counts<SAMPLES*.45)
    n[exiting]*=-1
    radiance=np.zeros((len(o),2,3))
    first=direct(ray,p,n)*albedo[face,None,:]
    # One cosine-weighted secondary bounce at the first reflecting surface.
    second_dir=cosine(n)
    q,j,face2=hit(ray,p+n*.003,second_dir)
    n2=normals[face2].copy()
    n2[np.einsum('ij,ij->i',n2,second_dir[j])>0]*=-1
    first[j]+=albedo[face[j],None,:]*direct(ray,q,n2)*albedo[face2,None,:]
    radiance[ids]=np.clip(first,0,8)
    values=radiance.reshape(len(grid),SAMPLES,2,3)
    coeff=np.concatenate([values.mean(axis=1)[:,:,None,:],2*np.einsum('psgc,sk->pgkc',values,dirs)/SAMPLES],axis=2)
    assert np.isfinite(coeff).all() and valid.mean()>.65
    assert coeff[valid,0,0].mean()>.001 and coeff[valid,1,0].mean()>.0001
    for g in range(2):
        for k in range(4):
            start=(scene_id*8+g*4+k)*NX
            dst=vol[:,: ,start:start+NX,:]
            dst[:,:,:,:3]=(coeff[:,g,k]*valid[:,None]).reshape(NZ,NY,NX,3)
            dst[:,:,:,3]=valid.reshape(NZ,NY,NX)
    report.append({'scene':name,'triangles':triangles,'valid_probes':int(valid.sum()),'probes':len(grid),'rays_per_probe':SAMPLES,'mean_day':float(coeff[valid,0,0].mean()),'mean_lamp':float(coeff[valid,1,0].mean())})
    print('GI_PROBES_OK',report[-1],flush=True)
if not PHOTO:
    assert np.isfinite(visibility_atlas).all()
    assert visibility_atlas[...,0].max()>1.
    assert visibility_atlas[...,0].min()<.5
    (ROOT/'gi_visibility.rg16f').write_bytes(visibility_atlas.tobytes())
    assert (ROOT/'gi_visibility.rg16f').stat().st_size==72*560*4
    (ROOT/'gi_visibility_qa.json').write_text(json.dumps({'grid':[NX,NY,NZ],'tile':[8,8],'atlas':[72,560],'scenes':['HD','REF'],'rays_per_probe':SAMPLES,'distance_cap_m':6,'angular_kernel_exponent':24,'gpu_tested':False},indent=2))
    print('GI_VISIBILITY_OK',visibility_atlas.shape,flush=True)
assert np.isfinite(vol).all()
(ROOT/(PREFIX+'gi_probes.rgba16f')).write_bytes(vol.tobytes())
from combine_gi import combine_gi
merged=combine_gi(vol)
(ROOT/(PREFIX+'combined_gi_probes.rgba16f')).write_bytes(merged.tobytes())
assert (ROOT/(PREFIX+'combined_gi_probes.rgba16f')).stat().st_size==NX*16*NY*NZ*8
print('P63_COMBINED_GI_OK',PREFIX,merged.shape,flush=True)
(ROOT/(PREFIX+'gi_probes_qa.json')).write_text(json.dumps({'grid':[NX,NY,NZ],'bounds':[LO.tolist(),HI.tolist()],'reflected_bounces':2,'scenes':report,'gpu_tested':False},indent=2))
assert (ROOT/(PREFIX+'gi_probes.rgba16f')).stat().st_size==NX*16*NY*NZ*8


# P17: three spatial reflection probes per scene. Keep daylight and lamp
# separate; sample only reflected light from surfaces for the lamp group.
# HDR equirectangular images are prefiltered offline with GGX importance
# samples. Mip 0 is sharp; levels 1..4 represent roughness .25..1.
RW,RH,LEVELS=128,64,5
CENTERS=np.array([[-1.5,1.3,.4],[0.,1.3,.4],[1.5,1.3,.4]])
def latlong_dirs(w,h):
    u,v=np.meshgrid((np.arange(w)+.5)/w,(np.arange(h)+.5)/h)
    phi=(u-.5)*2*np.pi;theta=v*np.pi
    return np.stack([np.sin(phi)*np.sin(theta),np.cos(theta),np.cos(phi)*np.sin(theta)],axis=-1).reshape(-1,3)
def lookup(img,d):
    h,w=img.shape[:2]
    u=(np.arctan2(d[:,0],d[:,2])/(2*np.pi)+.5)*w-.5
    v=np.arccos(np.clip(d[:,1],-1,1))/np.pi*h-.5
    v=np.clip(v,0,h-1)
    x0=np.floor(u).astype(int);y0=np.floor(v).astype(int)
    fx=(u-x0)[:,None];fy=(v-y0)[:,None]
    return (img[y0,x0%w]*(1-fx)+img[y0,(x0+1)%w]*fx)*(1-fy)+(img[np.minimum(y0+1,h-1),x0%w]*(1-fx)+img[np.minimum(y0+1,h-1),(x0+1)%w]*fx)*fy
def prefilter(img,level):
    if level==0:return img
    w,h=RW>>level,RH>>level
    n=latlong_dirs(w,h);rough=level/(LEVELS-1)
    alpha=rough*rough
    axis=np.zeros_like(n);axis[:,1]=1;axis[np.abs(n[:,1])>.99]=[1,0,0]
    t=np.cross(axis,n);t/=np.linalg.norm(t,axis=1,keepdims=True)
    b=np.cross(n,t)
    accum=np.zeros((len(n),3));weight=np.zeros(len(n))
    count=64
    for i in range(count):
        u=(i+.5)/count;phi=2*np.pi*((i*.618033988749895)%1)
        ct=np.sqrt((1-u)/(1+(alpha*alpha-1)*u))
        st=np.sqrt(max(0,1-ct*ct))
        half=t*(st*np.cos(phi))+b*(st*np.sin(phi))+n*ct
        l=2*ct*half-n
        nl=np.maximum(np.einsum('ij,ij->i',n,l),0)
        accum+=lookup(img,l)*nl[:,None];weight+=nl
    return (accum/np.maximum(weight[:,None],1e-8)).reshape(h,w,3)
constant=np.full((RH,RW,3),.4)
for level in range(LEVELS):
    assert np.allclose(prefilter(constant,level),.4,atol=1e-6)
capture_dirs=latlong_dirs(RW,RH)
assert np.allclose(np.linalg.norm(capture_dirs,axis=1),1)
reflection_layers=[]
for name in ('HD','REF'):
    ray,normals,albedo,triangles=read_scene(name)
    group_layers=[[],[]]
    for center in CENTERS:
        origins=np.broadcast_to(center,capture_dirs.shape).copy()
        p,ids,face=hit(ray,origins,capture_dirs)
        assert len(ids)>len(origins)*.7
        assert np.mean(np.linalg.norm(p-origins[ids],axis=1)<.05)<.05
        n=normals[face].copy()
        n[np.einsum('ij,ij->i',n,capture_dirs[ids])>0]*=-1
        L=direct(ray,p,n)*albedo[face,None,:]
        sd=cosine(n)
        q,k,f2=hit(ray,p+n*.003,sd)
        n2=normals[f2].copy()
        n2[np.einsum('ij,ij->i',n2,sd[k])>0]*=-1
        L[k]+=albedo[face[k],None,:]*direct(ray,q,n2)*albedo[f2,None,:]
        full=np.zeros((RW*RH,2,3))
        # Unoccluded rays leave through the window. Exterior radiance is a
        # constant matching the existing direct daylight, not a photo HDRI.
        full[:,0]=lookup(ENV,capture_dirs) if PHOTO else DAY
        full[ids]=np.clip(L,0,16)
        for group in range(2):
            group_layers[group].append(full[:,group].reshape(RH,RW,3))
    reflection_layers.extend(group_layers[0]+group_layers[1])
assert len(reflection_layers)==12
for level in range(LEVELS):
    w,h=RW>>level,RH>>level
    pixels=np.ones((12,h,w,4),dtype='<f2')
    for layer,img in enumerate(reflection_layers):
        pixels[layer,:,:,:3]=prefilter(img,level)
    assert np.isfinite(pixels).all() and (pixels>=0).all()
    assert pixels[:3,:,:,:3].max()>.1
    (ROOT/(PREFIX+f'reflections_{level}.rgba16f')).write_bytes(pixels.tobytes())
    from combine_reflections import combine_reflections
    merged=combine_reflections(pixels)
    (ROOT/(PREFIX+f'combined_reflections_{level}.rgba16f')).write_bytes(merged.tobytes())
    assert (ROOT/(PREFIX+f'combined_reflections_{level}.rgba16f')).stat().st_size==12*w*h*8
    assert (ROOT/(PREFIX+f'reflections_{level}.rgba16f')).stat().st_size==12*w*h*8
(ROOT/(PREFIX+'reflection_qa.json')).write_text(json.dumps({'centers':CENTERS.tolist(),'size':[RW,RH],'layers':12,'mips':LEVELS,'ggx_samples':64,'static_scenes':['HD','REF'],'gpu_tested':False},indent=2))
print('REFLECTION_PROBES_OK',len(reflection_layers),LEVELS,flush=True)
