"""Import pinned CC0 reference assets with original UVs, normals and PBR.
This is a realtime reference scene, not a new sofa design or a photo-mode BVH.
Coordinates are glTF Y-up; texture row 0 is glTF v=0 (no independent flip).
"""
from pathlib import Path
import hashlib,io,json,struct,sys
import numpy as np
from PIL import Image

SRC=Path(sys.argv[1])
OUT=Path(__file__).resolve().parent/'app/src/main/assets'
OUT.mkdir(parents=True,exist_ok=True)
N=1024
ASSETS=[
 ('sofa_01_mobile_1k.glb','f84c6bc9a5864d20b00a33a0d043e3987bbb30dfc8bf7a3cea99b6697c0a304a',(-.88,0,-1.34),(2.2,1.3,1.05)),
 ('drawer_cabinet_mobile_1k.glb','c29b24ee9eb77d9c898ce882d22f695b2b92128d76880124d2abb8d43c23cfb1',(1.83,0,-1.49),(1.20,2.4,.85)),
]
maps={'base':[],'normal':[],'orm':[]}
packed=[]
report=[]
def srgb_to_linear(v):
    return np.where(v<=.04045,v/12.92,((v+.055)/1.055)**2.4)
def linear_to_srgb(v):
    return np.where(v<=.0031308,12.92*v,1.055*np.maximum(v,0)**(1/2.4)-.055)
def rgba(rgb):
    return np.rint(np.clip(rgb,0,1)*255).astype(np.uint8)
def texture(doc,blob,info,default):
    if info is None:
        return np.broadcast_to(np.array(default,dtype=np.float32),(N,N,4)).copy()
    assert info.get('texCoord',0)==0 and not info.get('extensions'), 'Unsupported texture transform/UV set'
    tex=doc['textures'][info['index']]
    sampler=doc.get('samplers',[])[tex['sampler']] if 'sampler' in tex else {}
    assert sampler.get('wrapS',10497)==10497 and sampler.get('wrapT',10497)==10497, 'Unsupported sampler wrap'
    img=doc['images'][tex['source']]
    v=doc['bufferViews'][img['bufferView']]
    off=v.get('byteOffset',0)
    with Image.open(io.BytesIO(blob[off:off+v['byteLength']])) as im:
        return np.asarray(im.convert('RGBA').resize((N,N),Image.Resampling.LANCZOS),dtype=np.float32)/255
def add_material(doc,blob,m):
    p=m.get('pbrMetallicRoughness',{})
    assert m.get('alphaMode','OPAQUE')=='OPAQUE', 'Reference must be opaque'
    assert all(k in p for k in ('baseColorTexture','metallicRoughnessTexture')) and 'normalTexture' in m
    base=texture(doc,blob,p['baseColorTexture'],[1,1,1,1])
    factor=np.array(p.get('baseColorFactor',[1,1,1,1]),dtype=np.float32)
    base[:,:,:3]=linear_to_srgb(srgb_to_linear(base[:,:,:3])*factor[:3])
    base[:,:,3]=1
    norm=texture(doc,blob,m['normalTexture'],[.5,.5,1,1])
    xyz=norm[:,:,:3]*2-1
    xyz[:,:,:2]*=float(m['normalTexture'].get('scale',1))
    xyz/=np.maximum(np.linalg.norm(xyz,axis=2,keepdims=True),1e-8)
    norm[:,:,:3]=xyz*.5+.5;norm[:,:,3]=1
    mr=texture(doc,blob,p['metallicRoughnessTexture'],[1,1,1,1])
    occ=texture(doc,blob,m.get('occlusionTexture'),[1,1,1,1])
    strength=float(m.get('occlusionTexture',{}).get('strength',1))
    orm=np.ones_like(mr)
    orm[:,:,0]=1-strength*(1-occ[:,:,0])
    orm[:,:,1]=mr[:,:,1]*float(p.get('roughnessFactor',1))
    orm[:,:,2]=mr[:,:,2]*float(p.get('metallicFactor',1))
    for k,data in [('base',base),('normal',norm),('orm',orm)]:
        assert np.isfinite(data).all()
        maps[k].append(rgba(data))
    return len(maps['base'])-1
def accessor(doc,blob,index):
    a=doc['accessors'][index]
    assert 'sparse' not in a
    v=doc['bufferViews'][a['bufferView']]
    assert v.get('buffer',0)==0
    types={5120:'i1',5121:'u1',5122:'<i2',5123:'<u2',5125:'<u4',5126:'<f4'}
    dt=np.dtype(types[a['componentType']])
    k={'SCALAR':1,'VEC2':2,'VEC3':3,'VEC4':4}[a['type']]
    start=v.get('byteOffset',0)+a.get('byteOffset',0)
    stride=v.get('byteStride',k*dt.itemsize)
    assert stride>=k*dt.itemsize
    assert start+(a['count']-1)*stride+k*dt.itemsize<=v.get('byteOffset',0)+v['byteLength']
    data=np.ndarray((a['count'],k),dtype=dt,buffer=blob,offset=start,strides=(stride,dt.itemsize)).copy()
    if a.get('normalized',False):
        info=np.iinfo(dt)
        data=np.maximum(data.astype(np.float32)/info.max,-1.)
    return data
def matrix(node):
    if 'matrix' in node:return np.array(node['matrix'],dtype=float).reshape(4,4).T
    x,y,z,w=node.get('rotation',[0,0,0,1])
    q=np.array([x,y,z,w],dtype=float);q/=np.linalg.norm(q);x,y,z,w=q
    r=np.array([[1-2*(y*y+z*z),2*(x*y-z*w),2*(x*z+y*w)],
        [2*(x*y+z*w),1-2*(x*x+z*z),2*(y*z-x*w)],
        [2*(x*z-y*w),2*(y*z+x*w),1-2*(x*x+y*y)]])
    m=np.eye(4);m[:3,:3]=r@np.diag(node.get('scale',[1,1,1]));m[:3,3]=node.get('translation',[0,0,0]);return m
for name,sha,pos,limit in ASSETS:
    raw=(SRC/name).read_bytes()
    assert hashlib.sha256(raw).hexdigest()==sha,(name,'unexpected release bytes')
    assert raw[:4]==b'glTF' and struct.unpack_from('<I',raw,8)[0]==len(raw)
    n,typ=struct.unpack_from('<II',raw,12);assert typ==0x4e4f534a
    doc=json.loads(raw[20:20+n])
    start=20+n
    bn,typ=struct.unpack_from('<II',raw,start);assert typ==0x004e4942
    blob=raw[start+8:start+8+bn]
    assert not doc.get('extensionsRequired'), 'Unsupported required extension'
    layers={}
    chunks=[]
    def visit(i,parent):
        node=doc['nodes'][i];world=parent@matrix(node)
        if 'mesh' in node:
            assert 'skin' not in node
            for p in doc['meshes'][node['mesh']]['primitives']:
                assert p.get('mode',4)==4 and 'targets' not in p
                at=p['attributes']
                assert all(k in at for k in ('POSITION','NORMAL','TEXCOORD_0'))
                xyz=accessor(doc,blob,at['POSITION']).astype(float)
                normal=accessor(doc,blob,at['NORMAL']).astype(float)
                uv=accessor(doc,blob,at['TEXCOORD_0']).astype(float)
                ids=accessor(doc,blob,p['indices']).reshape(-1).astype(int) if 'indices' in p else np.arange(len(xyz))
                assert len(ids)%3==0 and ids.min()>=0 and ids.max()<len(xyz)
                assert len(xyz)==len(normal)==len(uv)
                linear=world[:3,:3]
                xyz=xyz@linear.T+world[:3,3]
                normal=normal@np.linalg.inv(linear)
                normal/=np.maximum(np.linalg.norm(normal,axis=1,keepdims=True),1e-8)
                if np.linalg.det(linear)<0:ids=ids.reshape(-1,3)[:,[0,2,1]].reshape(-1)
                mat=p['material']
                if mat not in layers:layers[mat]=add_material(doc,blob,doc['materials'][mat])
                data=np.zeros((len(ids),13),dtype='<f4')
                data[:,:3]=xyz[ids];data[:,3:6]=normal[ids];data[:,6:9]=1
                data[:,9]=10+layers[mat];data[:,11:13]=uv[ids]
                chunks.append(data)
        for child in node.get('children',[]):visit(child,world)
    for i in doc['scenes'][doc.get('scene',0)]['nodes']:visit(i,np.eye(4))
    data=np.concatenate(chunks)
    assert len(data)%3==0 and np.isfinite(data).all()
    lo=data[:,:3].min(axis=0);hi=data[:,:3].max(axis=0)
    extent=hi-lo
    assert (extent>0).all() and .1<extent.max()<10
    scale=min(1.,float(np.min(np.array(limit)/extent)))
    pivot=(lo+hi)*.5;pivot[1]=lo[1]
    data[:,:3]=(data[:,:3]-pivot)*scale+np.array(pos)
    packed.append(data)
    report.append({'file':name,'sha256':sha,'triangles':len(data)//3,'source_bounds_m':extent.tolist(),'uniform_scale':scale,'material_layers':len(layers)})
    print('REFERENCE_IMPORT_OK',report[-1],flush=True)
data=np.concatenate(packed)
layers=len(maps['base'])
assert 1<=layers<=8 and len(data)%3==0 and 0<len(data)//3<=100000
assert np.isfinite(data).all() and np.allclose(np.linalg.norm(data[:,3:6],axis=1),1,atol=.002)
(OUT/'reference.mesh').write_bytes(struct.pack('<4sII',b'ZRF1',len(data)//3,layers)+data.tobytes())
for key,items in maps.items():
    assert len(items)==layers
    blob=np.stack(items).tobytes()
    assert len(blob)==layers*N*N*4
    (OUT/('reference_'+key+'.rgba')).write_bytes(blob)
(OUT/'reference_qa.json').write_text(json.dumps({'source':'Poly Haven CC0, pinned Furniture Lab 2.1 release','models':report,'layers':layers,'texture_size':N,'gpu_tested':False},indent=2))
print('REFERENCE_SCENE_OK',len(data)//3,'triangles',layers,'PBR layers',flush=True)
