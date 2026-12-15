"""Original mobile furniture meshes. Builds GLBs and matching realtime geometry.
Units metres, Y up. Legacy ZPT3/BVH assets are deliberately untouched.
"""
from pathlib import Path
import struct,json
import numpy as np
import trimesh

OUT=Path(__file__).resolve().parent/'app/src/main/assets'
OUT.mkdir(parents=True,exist_ok=True)
MAT={
 'linen':(3,(.48,.36,.25),.91,0.),
 'cushion':(3,(.59,.48,.36),.91,0.),
 'piping':(3,(.43,.34,.25),.94,0.),
 'accent_olive':(3,(.23,.27,.15),.88,0.),
 'accent_sand':(3,(.66,.56,.43),.91,0.),
 'oak':(5,(.43,.25,.115),.76,0.),
 'darkoak':(5,(.22,.11,.047),.80,0.),
 'cabinet':(8,(.52,.35,.20),.77,0.),
 'cabinetedge':(8,(.34,.21,.115),.82,0.),
 'metal':(7,(.24,.22,.19),.38,.85),
}
packed=[]
qa=[]
def rounded_box(center,size,r,dense=False,compact=False):
    """Project a gridded box onto its rounded Minkowski boundary.
    Analytic normals keep the flat faces planar, the corners smooth."""
    h=np.array(size,dtype=float)*.5
    assert np.all(h>0)
    r=min(r,float(h.min())*.88)
    assert r>0
    core=h-r
    grid=[np.array([-k,-k+.293*r,-k+r,*np.linspace(-k+r,k-r,7)[1:-1],k-r,k-.293*r,k]) if dense else np.array([-k,-k+.293*r,-k+r,0,k-r,k-.293*r,k]) for k in h]
    if compact:grid=[np.array([-k,-k+r,0,k-r,k]) for k in h]
    steps=len(grid[0])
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
            for i in range(steps-1):
                for k in range(steps-1):
                    a=start+i*steps+k;b=a+steps;c=b+1;d=a+1
                    for tri in [(a,b,c),(a,c,d)]:
                        p=np.asarray([vs[t] for t in tri])
                        normal=np.cross(p[1]-p[0],p[2]-p[0])
                        if np.dot(normal,ns[tri[0]])<0:tri=tri[::-1]
                        fs.append(tri)
    return np.asarray(vs),np.asarray(ns),np.asarray(fs)

def cushion_shape(local,size,seat,index):
    """Continuous small deformation in metres; same mapping for seams.
    Seat compression, asymmetric loft and edge wrinkles; no random vertices."""
    q=np.asarray(local,dtype=float)
    x,y,z=(q/(np.asarray(size)*.5)).T
    out=q.copy()
    phase=index*1.83
    edge=np.clip(np.abs(x),0,1)**4
    if seat:
        top=np.clip(y,0,1)**2
        sag=np.exp(-2.8*((x-.12*np.sin(phase))**2+(z-.12)**2))
        wrinkle=np.sin(17*z+phase+4*x)*edge*(1-np.clip(z*z,0,1))
        out[:,1]+=top*(-.014*sag+.003*wrinkle+.003*x*np.sin(phase))
        front=np.clip(z,0,1)**3
        out[:,2]+=front*(.004*np.cos(5*x+phase)*np.clip(1-y*y,0,1))
    else:
        front=np.clip(z,0,1)**2
        loft=np.exp(-2.3*(x*x+(y+.2)**2))
        wrinkle=np.sin(15*y+phase+3*x)*edge
        out[:,2]+=front*(.012*loft+.003*wrinkle+.003*x*np.sin(phase))
        out[:,1]+=.004*np.sin(phase)*x*np.clip(y,0,1)**2
    return out

def deform(verts,normals,center,size,seat,index):
    q=verts-center
    # Inverse-transpose Jacobian transports authored normals through the
    # deformation. This keeps lighting continuous across duplicate face vertices.
    eps=1e-5
    basis=np.eye(3)*eps
    J=np.stack([(cushion_shape(q+e,size,seat,index)-cushion_shape(q-e,size,seat,index))/(2*eps) for e in basis],axis=-1)
    assert (np.linalg.det(J)>.35).all()
    n=np.linalg.solve(J.transpose(0,2,1),normals[:,:,None])[:,:,0]
    n/=np.linalg.norm(n,axis=1,keepdims=True)
    return cushion_shape(q,size,seat,index)+center,n

def piping(center,size,r,seat,index):
    """Closed round cord on the actual cushion section; smooth swept normals."""
    h=np.array(size)*.5;r=min(r,float(h.min())*.88)
    core=h-r
    axis=1 if seat else 2
    u,v=[k for k in range(3) if k!=axis]
    height=core[axis]+r*.58
    rad=r*np.sqrt(1-.58**2)
    path=[]
    # Ordered four rounded corners, including endpoints along straight edges.
    for su,sv,start in [(1,1,0),(-1,1,np.pi/2),(-1,-1,np.pi),(1,-1,3*np.pi/2)]:
        for angle in np.linspace(start,start+np.pi/2,9):
            pt=np.zeros(3);pt[axis]=height
            pt[u]=su*core[u]+rad*np.cos(angle)
            pt[v]=sv*core[v]+rad*np.sin(angle)
            path.append(pt)
    # Subdivide long straight sections so the welt follows the same loft
    # and wrinkles as the cushion instead of bridging across the deformation.
    points=[]
    for i,pt in enumerate(path):
        nxt=path[(i+1)%len(path)]
        segments=max(1,int(np.ceil(np.linalg.norm(nxt-pt)/.09)))
        points.extend(pt+(nxt-pt)*(j/segments) for j in range(segments))
    path=cushion_shape(np.array(points),size,seat,index)+center
    verts=[];normals=[];faces=[]
    axial=np.eye(3)[axis]
    sides=6
    for i,pt in enumerate(path):
        tangent=path[(i+1)%len(path)]-path[i-1]
        tangent/=np.linalg.norm(tangent)
        radial=np.cross(tangent,axial);radial/=np.linalg.norm(radial)
        up=np.cross(radial,tangent)
        for k in range(sides):
            angle=2*np.pi*k/sides
            n=radial*np.cos(angle)+up*np.sin(angle)
            verts.append(pt+.0018*n);normals.append(n)
    verts=np.array(verts);normals=np.array(normals)
    for i in range(len(path)):
        for k in range(sides):
            a=i*sides+k;b=((i+1)%len(path))*sides+k
            c=((i+1)%len(path))*sides+(k+1)%sides;d=i*sides+(k+1)%sides
            for tri in [(a,b,c),(a,c,d)]:
                t=verts[list(tri)]
                if np.dot(np.cross(t[1]-t[0],t[2]-t[0]),normals[list(tri)].mean(axis=0))<0:tri=tri[::-1]
                faces.append(tri)
    return verts,normals,np.array(faces)

def turned_leg(center,size,splay):
    """Tapered round furniture leg, with bevelled ends and separate cap normals.
    Elliptical sections allow slightly flattened turned timber or steel."""
    h=np.asarray(size,dtype=float)*.5
    levels=np.array([-.5,-.46,-.30,.30,.46,.5])
    radii=np.array([.64,.80,.83,1.,1.,.84])
    sides=12
    theta=np.arange(sides)*2*np.pi/sides
    slope=np.gradient(radii,levels*size[1])
    shift=np.asarray(splay,dtype=float)
    verts=[];normals=[];faces=[]
    for i,(y,radius) in enumerate(zip(levels,radii)):
        for t in theta:
            radial=np.array([np.cos(t),0,np.sin(t)])
            pt=np.array([h[0]*radius*radial[0],y*size[1],h[2]*radius*radial[2]])+shift*(.5-y)
            around=np.array([-h[0]*radius*np.sin(t),0,h[2]*radius*np.cos(t)])
            along=np.array([h[0]*slope[i]*np.cos(t),1,h[2]*slope[i]*np.sin(t)])-shift/size[1]
            n=np.cross(along,around);n/=np.linalg.norm(n)
            verts.append(pt+center);normals.append(n)
    for i in range(len(levels)-1):
        for k in range(sides):
            a=i*sides+k;b=a+sides;c=(i+1)*sides+(k+1)%sides;d=i*sides+(k+1)%sides
            faces.extend([(a,b,c),(a,c,d)])
    for i,sign in ((0,-1),(len(levels)-1,1)):
        start=len(verts)
        for k in range(sides):
            verts.append(np.array(verts[i*sides+k]));normals.append(np.array([0.,sign,0.]))
        middle=len(verts);verts.append(center+np.array([0.,levels[i]*size[1],0.])+shift*(.5-levels[i]))
        normals.append(np.array([0.,sign,0.]))
        faces.extend((middle,start+k,start+(k+1)%sides) for k in range(sides))
    verts=np.asarray(verts);normals=np.asarray(normals)
    for i,tri in enumerate(faces):
        p=verts[list(tri)]
        if np.dot(np.cross(p[1]-p[0],p[2]-p[0]),normals[list(tri)].mean(axis=0))<0:faces[i]=tri[::-1]
    return verts,normals,np.asarray(faces)

def throw_pillow(center,size,r,index):
    """Soft asymmetric cushion with rounded corners, rotated as a whole."""
    verts,normals,faces=rounded_box(center,size,r,dense=False)
    verts,normals=deform(verts,normals,center,size,False,index+4)
    angle=(-1 if index==0 else 1)*.19
    c,s=np.cos(angle),np.sin(angle)
    rot=np.array([[c,-s,0],[s,c,0],[0,0,1]])
    return (verts-center)@rot.T+center,normals@rot.T,faces

def build_model(name,origin,parts):
    scene=trimesh.Scene()
    count=0
    for part,center,size,r,key in parts:
        code,rgb,rough,metal=MAT[key]
        center=np.array(center)+origin
        soft=part.startswith(('seat_','back_cushion_'))
        cord=part.startswith(('cord_seat_','cord_back_'))
        if cord:
            verts,normals,faces=piping(center,size,r,part.startswith('cord_seat_'),int(part.rsplit('_',1)[1]))
        elif part.startswith('leg_'):
            local=center-origin
            spread=.032 if name=='hd_table' else .012
            verts,normals,faces=turned_leg(center,size,[spread*np.sign(local[0]),0,spread*np.sign(local[2])])
        elif part.startswith('throw_'):
            verts,normals,faces=throw_pillow(center,size,r,int(part.rsplit('_',1)[1]))
        else:
            verts,normals,faces=rounded_box(center,size,r,dense=soft,compact=part.startswith('apron_'))
            if soft:
                verts,normals=deform(verts,normals,center,size,part.startswith('seat_'),int(part.rsplit('_',1)[1]))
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
    qa.append({'model':name,'parts':len(parts),'triangles':count,'glb_bytes':len(glb)})
    print(name, count, 'triangles',len(glb),'GLB bytes')
    return count

sofa=[
 ('plinth',(0,.17,0),(2.14,.24,.80),.055,'linen'),
 ('back',(0,.58,-.32),(2.16,.52,.24),.075,'linen'),
 ('left_arm',(-.99,.48,0),(.23,.46,.88),.075,'linen'),
 ('right_arm',(.99,.48,0),(.23,.46,.88),.075,'linen'),
]
for i,x in enumerate((-.57,0,.57)):
    seat=(x,.375,.095);back=(x,.635,-.155)
    sofa += [(f'seat_{i}',seat,(.55,.20,.63),.075,'cushion'),
             (f'back_cushion_{i}',back,(.55,.40,.22),.085,'cushion'),
             (f'cord_seat_{i}',seat,(.55,.20,.63),.075,'piping'),
             (f'cord_back_{i}',back,(.55,.40,.22),.085,'piping')]
sofa += [('throw_0',(-.69,.625,.055),(.35,.34,.17),.075,'accent_olive'),
         ('throw_1',(.68,.615,.085),(.34,.32,.16),.070,'accent_sand')]
for i,x in enumerate((-.88,.88)):
    for k,z in enumerate((-.29,.29)):
        sofa.append((f'leg_{i}_{k}',(x,.055,z),(.075,.11,.075),.009,'darkoak'))

table=[
 ('oak_top',(0,.465,0),(1.4,.065,.80),.022,'oak'),
 # Separate apron rails, not a solid underslung block.
 ('apron_front',(0,.404,.292),(1.22,.057,.032),.006,'darkoak'),
 ('apron_back',(0,.404,-.292),(1.22,.057,.032),.006,'darkoak'),
 ('apron_left',(-.59,.404,0),(.032,.057,.55),.006,'darkoak'),
 ('apron_right',(.59,.404,0),(.032,.057,.55),.006,'darkoak'),
]
for i,x in enumerate((-.57,.57)):
    for k,z in enumerate((-.28,.28)):
        table.append((f'leg_{i}_{k}',(x,.205,z),(.067,.41,.067),.012,'metal'))

cabinet=[
 ('body',(0,1.12,-.025),(.99,2.13,.53),.012,'cabinetedge'),
 ('plinth',(0,.07,0),(.90,.14,.51),.008,'cabinetedge'),
 ('top',(0,2.185,0),(1.0,.030,.60),.008,'cabinet'),
]
for i,x in enumerate((-.247,.247)):
    # Recessed veneer center and four separate rails. Handle stands off
    # the door on two mounts instead of being a solid bar glued to the face.
    hx=-.045 if i==0 else .045
    cabinet += [(f'door_panel_{i}',(x,1.15,.262),(.47,2.05,.038),.004,'cabinet'),
                (f'door_stile_l_{i}',(x-.211,1.15,.280),(.058,2.06,.038),.004,'cabinet'),
                (f'door_stile_r_{i}',(x+.211,1.15,.280),(.058,2.06,.038),.004,'cabinet'),
                (f'door_rail_top_{i}',(x,2.148,.280),(.364,.064,.038),.004,'cabinet'),
                (f'door_rail_bottom_{i}',(x,.152,.280),(.364,.064,.038),.004,'cabinet'),
                (f'handle_{i}',(hx,1.14,.334),(.018,.28,.022),.008,'metal'),
                (f'handle_mount_a_{i}',(hx,1.025,.310),(.022,.022,.035),.004,'metal'),
                (f'handle_mount_b_{i}',(hx,1.255,.310),(.022,.022,.035),.004,'metal')]

total=build_model('hd_sofa',np.array([-.88,0,-1.34]),sofa)
total+=build_model('hd_table',np.array([-.65,.015,.27]),table)
total+=build_model('hd_wardrobe',np.array([1.86,0,-1.64]),cabinet)
data=np.concatenate(packed)
assert len(data)==total and 18000<total<25000
assert np.isfinite(data).all()
assert set(data[:,6,3].astype(int))=={333,555,777,888}
(OUT/'furniture_hd.mesh').write_bytes(struct.pack('<4sI',b'ZHD1',total)+data.tobytes())
(OUT/'furniture_p47_qa.json').write_text(json.dumps({'models':qa,'triangles':total,'budget':25000,'geometry':['tapered legs','separate aprons','two throw pillows','subdivided welts'],'gpu_tested':False},indent=2))
print('HD furniture:',total,'triangles,',len(data.tobytes()),'packed bytes')
