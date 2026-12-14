"""P16: offline diffuse GI, two reflected bounces, directional probe volumes.
The static HD and REF scenes use the same positions and triangles as PreviewMesh.
No direct sky in the probes: direct lighting remains a separate raster pass.
RGBA16F: 4 first-order SH-like RGB coefficients per light group and scene;
alpha stores a validity mask for interpolating around embedded probes.
"""
from pathlib import Path
import json,struct
import numpy as np
import trimesh
from trimesh.ray.ray_pyembree import RayMeshIntersector

ROOT=Path(__file__).resolve().parent/'app/src/main/assets'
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
    lights=[([x,y,-2.11],[6.,7.,8.],.63,[0,0,1],0) for y in (1.2,1.9) for x in (-.45,.45)]
    lights.append(([0,2.68,0],[15.,10.,6.],.48,[0,-1,0],1))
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
for scene_id,name in enumerate(('HD','REF')):
    ray,normals,albedo,triangles=read_scene(name)
    p,ids,face=hit(ray,o,d)
    assert len(ids)>len(o)*.70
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
assert np.isfinite(vol).all()
(ROOT/'gi_probes.rgba16f').write_bytes(vol.tobytes())
(ROOT/'gi_probes_qa.json').write_text(json.dumps({'grid':[NX,NY,NZ],'bounds':[LO.tolist(),HI.tolist()],'reflected_bounces':2,'scenes':report,'gpu_tested':False},indent=2))
assert (ROOT/'gi_probes.rgba16f').stat().st_size==NX*16*NY*NZ*8
