"""Original mobile furniture meshes. Builds GLBs and matching realtime geometry.
Units metres, Y up. Legacy ZPT3/BVH assets are deliberately untouched.
"""
from pathlib import Path
import struct
import numpy as np
import trimesh

OUT=Path(__file__).resolve().parent/'app/src/main/assets'
OUT.mkdir(parents=True,exist_ok=True)
MAT={
 'linen':(3,(.48,.36,.25),.91,0.),
 'cushion':(3,(.59,.48,.36),.91,0.),
 'piping':(3,(.32,.24,.17),.94,0.),
 'oak':(5,(.43,.25,.115),.76,0.),
 'darkoak':(5,(.22,.11,.047),.80,0.),
 'cabinet':(8,(.52,.35,.20),.77,0.),
 'cabinetedge':(8,(.34,.21,.115),.82,0.),
 'metal':(7,(.24,.22,.19),.38,.85),
}
packed=[]
def rounded_box(center,size,r):
    """Project a gridded box onto its rounded Minkowski boundary.
    Analytic normals keep the flat faces planar, the corners smooth."""
    h=np.array(size,dtype=float)*.5
    assert np.all(h>0)
    r=min(r,float(h.min())*.88)
    assert r>0
    core=h-r
    grid=[np.array([-k,-k+.293*r,-k+r,0,k-r,k-.293*r,k]) for k in h]
    vs=[]; ns=[]; fs=[]
    for axis in range(3):
        u,v=[i for i in range(3) if i!=axis]
        for sign in (-1,1):
            start=len(vs)
            for x in grid[u]:
                for y in grid[v]:
                    q=np.zeros(3); q[axis]=sign*h[axis];q[u]=x;q[v]=y
                    c=np.clip(q,-core,core)
                    normal=q-c;normal/=np.linalg.norm(normal)
                    vs.append(c+r*normal+center);ns.append(normal)
            for i in range(6):
                for k in range(6):
                    a=start+i*7+k;b=a+7;c=b+1;d=a+1
                    for tri in [(a,b,c),(a,c,d)]:
                        p=np.asarray([vs[t] for t in tri])
                        normal=np.cross(p[1]-p[0],p[2]-p[0])
                        if np.dot(normal,ns[tri[0]])<0:tri=tri[::-1]
                        fs.append(tri)
    return np.asarray(vs),np.asarray(ns),np.asarray(fs)

def build_model(name,origin,parts):
    scene=trimesh.Scene()
    count=0
    for part,center,size,r,key in parts:
        code,rgb,rough,metal=MAT[key]
        verts,normals,faces=rounded_box(np.array(center)+origin,size,r)
        t=verts[faces];n=normals[faces]
        cross=np.cross(t[:,1]-t[:,0],t[:,2]-t[:,0])
        assert (np.linalg.norm(cross,axis=1)>1e-10).all(),part
        assert (np.einsum('ij,ij->i',cross,n.mean(axis=1))>0).all(),part
        assert np.allclose(np.linalg.norm(n,axis=2),1,atol=1e-6)
        p=np.zeros((len(t),7,4),dtype='<f4')
        p[:,0,:3]=t[:,0];p[:,1,:3]=t[:,1]-t[:,0];p[:,2,:3]=t[:,2]-t[:,0]
        p[:,3:6,:3]=n;p[:,6,:3]=rgb;p[:,6,3]=code*111
        packed.append(p)
        material=trimesh.visual.material.PBRMaterial(name=key,baseColorFactor=[*rgb,1.],roughnessFactor=rough,metallicFactor=metal)
        mesh=trimesh.Trimesh(vertices=verts-origin,faces=faces,vertex_normals=normals,process=False)
        mesh.visual=trimesh.visual.TextureVisuals(material=material)
        scene.add_geometry(mesh,node_name=part,geom_name=part)
        count+=len(faces)
    glb=trimesh.exchange.gltf.export_glb(scene,include_normals=True)
    file=OUT/(name+'.glb')
    file.write_bytes(glb)
    loaded=trimesh.load(file,force='scene',process=False)
    assert sum(len(m.faces) for m in loaded.geometry.values())==count
    print(name, count, 'triangles',len(glb),'GLB bytes')
    return count

sofa=[
 ('plinth',(0,.17,0),(2.14,.24,.80),.055,'linen'),
 ('back',(0,.58,-.32),(2.16,.52,.24),.075,'linen'),
 ('left_arm',(-.99,.48,0),(.23,.46,.88),.075,'linen'),
 ('right_arm',(.99,.48,0),(.23,.46,.88),.075,'linen'),
]
for i,x in enumerate((-.57,0,.57)):
    sofa += [(f'seat_{i}',(x,.375,.095),(.55,.20,.63),.075,'cushion'),
             (f'back_cushion_{i}',(x,.635,-.155),(.55,.40,.22),.085,'cushion'),
             (f'seat_seam_{i}',(x,.342,.409),(.49,.009,.012),.004,'piping')]
for i,x in enumerate((-.88,.88)):
    for k,z in enumerate((-.29,.29)):
        sofa.append((f'leg_{i}_{k}',(x,.055,z),(.075,.11,.075),.009,'darkoak'))

table=[
 ('oak_top',(0,.465,0),(1.4,.065,.80),.022,'oak'),
 ('underframe',(0,.408,0),(1.25,.085,.65),.012,'darkoak'),
]
for i,x in enumerate((-.57,.57)):
    for k,z in enumerate((-.28,.28)):
        table.append((f'leg_{i}_{k}',(x,.205,z),(.065,.41,.065),.012,'metal'))

cabinet=[
 ('body',(0,1.12,-.025),(.99,2.13,.53),.012,'cabinetedge'),
 ('plinth',(0,.07,0),(.90,.14,.51),.008,'cabinetedge'),
 ('top',(0,2.185,0),(1.0,.030,.60),.008,'cabinet'),
]
for i,x in enumerate((-.247,.247)):
    cabinet += [(f'door_{i}',(x,1.15,.269),(.48,2.06,.052),.009,'cabinet'),
                (f'handle_{i}',(-.045 if i==0 else .045,1.14,.314),(.018,.28,.036),.008,'metal')]

total=build_model('hd_sofa',np.array([-.88,0,-1.34]),sofa)
total+=build_model('hd_table',np.array([-.65,.015,.27]),table)
total+=build_model('hd_wardrobe',np.array([1.86,0,-1.64]),cabinet)
data=np.concatenate(packed)
assert len(data)==total and 5000<total<25000
assert np.isfinite(data).all()
assert set(data[:,6,3].astype(int))=={333,555,777,888}
(OUT/'furniture_hd.mesh').write_bytes(struct.pack('<4sI',b'ZHD1',total)+data.tobytes())
print('HD furniture:',total,'triangles,',len(data.tobytes()),'packed bytes')
