"""Pack the actual Zamer catalog GLBs into a GPU-friendly threaded BVH.
All coordinates are metres, Y up. RGBA32F texels, little-endian file.
No geometry is generated in place of a missing model.
"""
from pathlib import Path
import struct
import sys
import numpy as np
import trimesh

HERE = Path(__file__).resolve().parent
CAT = HERE.parents[1] / "zamer-app/assets/models/zamer_catalog"
OUT = HERE / "app/src/main/assets/scene.mesh"
WIDTH = 1024
triangles = []
normals = []
colors = []
preview_materials = []
objects = [
    ("sofa-3", (2.2, .85, .9), (-.88, 0., -1.34), (.55,.43,.32)),
    ("table-rect", (1.4, .75, .8), (-.65, .015, .27), (.40,.23,.11)),
    ("wardrobe-2", (1., 2.2, .6), (1.86, 0., -1.64), (.55,.42,.29)),
]

if '--hd' in sys.argv:
    OUT=OUT.with_name("scene_hd.mesh")
    raw=OUT.with_name("furniture_hd.mesh").read_bytes()
    magic,count=struct.unpack_from("<4sI",raw)
    assert magic==b"ZHD1" and 0<count<=34000 and len(raw)==8+count*112
    source=np.frombuffer(raw,offset=8,dtype="<f4").reshape(count,7,4)
    a=source[:,0,:3]
    triangles=np.stack([a,a+source[:,1,:3],a+source[:,2,:3]],axis=1)
    normals=source[:,3:6,:3]
    colors=source[:,6,:3]
    preview_materials=source[:,6,3]
    print("HD scene:",count,"triangles")
else:
    for name, size, pos, fallback in objects:
        scene = trimesh.load(CAT / (name + ".glb"), force="scene", process=False)
        lo, hi = scene.bounds
        extent = hi-lo
        assert np.all(extent > 1e-6), name
        center = (lo+hi)*.5
        center[1] = lo[1]
        scale = np.asarray(size)/extent
        before = len(triangles)
        for node in sorted(scene.graph.nodes_geometry):
            matrix, geom = scene.graph[node]
            mesh = scene.geometry[geom]
            vertices = (trimesh.transform_points(mesh.vertices, matrix)-center)*scale+pos
            faces = np.asarray(mesh.faces)
            if not len(faces): continue
            t = vertices[faces]
            linear = np.diag(scale) @ matrix[:3,:3]
            if np.linalg.det(linear) < 0:
                faces = faces[:, [0,2,1]]
                t = vertices[faces]
            n = np.asarray(mesh.vertex_normals) @ np.linalg.inv(linear)
            n /= np.maximum(np.linalg.norm(n,axis=1,keepdims=True),1e-12)
            cross = np.cross(t[:,1]-t[:,0],t[:,2]-t[:,0])
            valid = np.linalg.norm(cross,axis=1)>1e-9
            if not np.any(valid): continue
            t = t[valid]; faces=faces[valid]
            col = np.array(fallback, dtype=float)
            mat = getattr(mesh.visual, "material", None)
            factor = getattr(mat, "baseColorFactor", None)
            if factor is not None:
                v = np.asarray(factor,dtype=float)[:3]
                col = v/255 if np.max(v)>1 else v
            elif getattr(mesh.visual,"kind",None) in ("face","vertex"):
                v=np.asarray(mesh.visual.face_colors,dtype=float)[valid,:3]/255
                col=v
            col=np.clip(col,.015,.95)
            # Preview-only material class in unused color alpha; RT RGB unchanged.
            dielectric_id = {'sofa-3': 3, 'table-rect': 5, 'wardrobe-2': 8}[name]
            legacy_id = dielectric_id
            metallic = getattr(mat, 'metallicFactor', None)
            if metallic is not None and float(metallic) >= .65:
                legacy_id = 7
            # Catalog assets often have glTF's default metallic=1, not intentional metal.
            # Only honor explicitly identified metallic parts in the corrected preview.
            label = str(getattr(mat, 'name', '') or '').lower()
            corrected_id = 7 if legacy_id == 7 and any(x in label for x in ('metal', 'steel', 'chrome', 'aluminium', 'aluminum', 'brass')) else dielectric_id
            # P9: use actual catalog material labels, not the parent furniture type.
            material_id = corrected_id
            if 'fabric' in label: material_id = 3
            elif 'wood' in label: material_id = 5 if name != 'wardrobe-2' else 8
            elif corrected_id == 7: material_id = 7
            preview_materials.extend([legacy_id*100+corrected_id*10+material_id]*len(t))
            triangles.extend(t);normals.extend(n[faces])
            colors.extend(np.broadcast_to(col,(len(t),3)))
        count=len(triangles)-before
        assert count>0, name
        print(name, count, "triangles")

T=np.asarray(triangles,dtype=np.float32)
N=np.asarray(normals,dtype=np.float32)
C=np.asarray(colors,dtype=np.float32)
assert 0<len(T)<=100000, f"triangle budget exceeded: {len(T)}"
assert np.isfinite(T).all() and np.isfinite(N).all() and np.isfinite(C).all()
mins=T.min(axis=1); maxs=T.max(axis=1); cent=(mins+maxs)*.5
nodes=[]; order=[]
def area(lo,hi):
    d=np.maximum(hi-lo,0)
    return 2*(d[0]*d[1]+d[1]*d[2]+d[2]*d[0])
def split_sah(ids):
    best=None
    for axis in range(3):
        ordered=ids[np.argsort(cent[ids,axis],kind="stable")]
        lmin=np.minimum.accumulate(mins[ordered],axis=0)
        lmax=np.maximum.accumulate(maxs[ordered],axis=0)
        rmin=np.minimum.accumulate(mins[ordered][::-1],axis=0)[::-1]
        rmax=np.maximum.accumulate(maxs[ordered][::-1],axis=0)[::-1]
        for k in sorted(set(max(1,min(len(ids)-1,len(ids)*j//12)) for j in range(1,12))):
            cost=k*area(lmin[k-1],lmax[k-1])+(len(ids)-k)*area(rmin[k],rmax[k])
            if best is None or cost<best[0]: best=(cost,ordered,k)
    return best[1][:best[2]],best[1][best[2]:]
def build(ids,depth=0):
    idx=len(nodes);nodes.append(None)
    low=mins[ids].min(axis=0)-1e-5;high=maxs[ids].max(axis=0)+1e-5
    if len(ids)<=4:
        start=len(order);order.extend(ids.tolist()); count=len(ids)
    else:
        if depth>=24:
            axis=int(np.argmax(np.ptp(cent[ids],axis=0)))
            ids=ids[np.argsort(cent[ids,axis],kind="stable")]
            middle=len(ids)//2
            left,right=ids[:middle],ids[middle:]
        else:
            left,right=split_sah(ids)
        build(left,depth+1);build(right,depth+1)
        start=-1;count=0
    nodes[idx]=(low,high,len(nodes),start,count)
    return idx
build(np.arange(len(T)))
assert sorted(order)==list(range(len(T)))
for idx,(_,_,escape,first,count) in enumerate(nodes):
    assert idx<escape<=len(nodes)
    assert (0<count<=4 and 0<=first<=len(T)-count) or (count==0 and first==-1 and escape>idx+1)

# Cross-check threaded traversal against brute force with deterministic rays.
def intersect(ids,o,d):
    t=T[ids];a=t[:,0];e1=t[:,1]-a;e2=t[:,2]-a
    p=np.cross(d,e2);det=np.sum(e1*p,axis=1)
    ok=np.abs(det)>1e-8; inv=np.divide(1.,det,out=np.zeros_like(det),where=ok)
    s=o-a;u=np.sum(s*p,axis=1)*inv;q=np.cross(s,e1)
    v=np.sum(q*d,axis=1)*inv;dist=np.sum(e2*q,axis=1)*inv
    valid=ok&(u>=0)&(v>=0)&(u+v<=1)&(dist>.001)
    return float(np.min(dist[valid])) if np.any(valid) else 100.
rng=np.random.default_rng(42)
for _ in range(256):
    o=rng.uniform([-2.4,.15,-1.9],[2.4,2.5,1.9])
    target=T[rng.integers(len(T))].mean(axis=0)
    d=target-o;d/=np.linalg.norm(d)
    d=np.where(abs(d)<1e-8,1e-8,d)
    best=100.;i=0
    while i<len(nodes):
        lo,hi,escape,first,count=nodes[i]
        a=(lo-o)/d;b=(hi-o)/d
        if min(np.maximum(a,b).min(),best)<max(np.minimum(a,b).max(),.001):
            i=escape;continue
        if count:
            best=min(best,intersect(np.asarray(order[first:first+count]),o,d));i=escape
        else:i+=1
    brute=intersect(np.arange(len(T)),o,d)
    assert abs(best-brute)<2e-4,(best,brute)

# Two texels per node; leaf metadata packs first*8+count, internal=-1.
B=np.zeros((len(nodes),2,4),dtype="<f4")
for i,(lo,hi,escape,first,count) in enumerate(nodes):
    meta=first*8+count if count else -1
    B[i,0]=[*lo,escape];B[i,1]=[*hi,meta]
    assert int(B[i,1,3])==meta
P=np.zeros((len(T),7,4),dtype="<f4")
t=T[order];P[:,0,:3]=t[:,0];P[:,1,:3]=t[:,1]-t[:,0];P[:,2,:3]=t[:,2]-t[:,0]
P[:,3:6,:3]=N[order];P[:,6,:3]=C[order]
assert len(preview_materials)==len(T)
P[:,6,3]=np.asarray(preview_materials,dtype=np.float32)[order]
material_codes=P[:,6,3].astype(np.int32)
assert np.isin(material_codes//100,[2,3,5,6,7,8]).all()
assert np.isin((material_codes//10)%10,[2,3,5,6,7,8]).all()
assert np.isin(material_codes%10,[2,3,5,6,7,8]).all()
print("Preview material codes:", dict(zip(*np.unique(material_codes,return_counts=True))))
def padded(a):
    rows=a.reshape(-1,4)
    return np.pad(rows,((0,(-len(rows))%WIDTH),(0,0))).astype("<f4").tobytes()
OUT.write_bytes(struct.pack("<4sIII",b"ZPT3",WIDTH,len(nodes),len(T))+padded(B)+padded(P))
print(f"BVH validated: {len(nodes)} nodes, {len(T)} triangles, {OUT.stat().st_size} bytes")
