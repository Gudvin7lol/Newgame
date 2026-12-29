"""Rebuild walk-mode rigid tracks after updating zamer157. Run from repository root with numpy and scipy."""
import numpy as np,struct,json
from pathlib import Path
from scipy.spatial.transform import Rotation
root=Path('zamer-app/assets/models/zamer_catalog')
def load(f):
 global b,g,n
 b=f.read_bytes();n=struct.unpack_from('<I',b,12)[0];g=json.loads(b[20:20+n])
def acc(i):
 a=g['accessors'][i];v=g['bufferViews'][a['bufferView']];dt=np.dtype({5121:'u1',5123:'<u2',5125:'<u4',5126:'<f4'}[a['componentType']])
 w={'SCALAR':1,'VEC3':3,'VEC4':4}[a['type']]
 return np.ndarray((a['count'],w),dt,b,offset=28+n+v.get('byteOffset',0)+a.get('byteOffset',0),strides=(v.get('byteStride',dt.itemsize*w),dt.itemsize))
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
# R3.1 merged meshes. Identify complete connected components in model space
# (millimetres), including caps and handles. No per-triangle shape cut.
def classify(k,m,lo,hi):
 x,y,z=(lo+hi)/2
 w,h,d=hi-lo
 if k=='k01':
  if (m in ('Walnut','End') and lo[2]>261) or m in ('Champagne','Maple','Machined','Mortar'):
   if m=='Maple' and h>500:return 0
   return 1 if y<402 else 2 if y<700 else 3
 if k=='k22':
  if y<120 or y>747:return 0
  if lo[2]>559 or ('melamine' in m and max(abs(lo[0]),abs(hi[0]))<263 and h<240 and w<540) or ('stainless' in m and abs(x)<270):
   return 1 if y<365 else 2 if y<608 else 3
 if k in ('k02','k04'):
  if (m=='Champagne' and lo[2]>(255 if k=='k02' else 150)) or m=='Clay lacquer' or (m=='Walnut' and lo[2]>261):
   return 1 if x<0 else 2
  if k=='k04' and m=='Graphite':return -1
 if k=='k05':
  if (m=='Satin metal' and h>1800) or (m=='Seals' and h>1800):return -1
  if lo[2]>271 and not (712<y<756):return 1 if y>756 else 2
 if k=='k03':
  if m=='Graphite' and h>550:return -1
  if lo[2]>275 and lo[1]>=269 and hi[1]<740:return 1
 if k in ('k07','k07s') and lo[2]>=250 and y>105 and hi[1]<865 and m!='Seals':return 1
 if k in ('b04','b07') and lo[2]>276 and hi[1]<650 and y>185:return 1
 if k=='b25' and lo[2]>164 and 220<y<660:return 1
 if k=='k26' and lo[2]>270 and y>42 and not m.startswith('Rubber'):return 1 if x<0 else 2
 if k in ('k27','k28') and lo[2]>(200 if k=='k27' else 245) and not m.startswith('Rubber'):return 1
 if k in ('k19','k19-400') and y>101 and (lo[2]>251 or ('Walnut' in m and 665<y<765)):
  return 1 if y<651 else 2
 return 0
def hinge(x,z,angle):return [x,0,z,0,1,0,angle]
def out(z):return [0,0,0,0,0,z,0]
def drop(y,z):return [0,y,z,1,0,0,1.48]
def doors(x,z):return [hinge(-x,z,-1.55),hinge(x,z,1.55)]
recipes={
 'k01':[out(.416)]*3,'k22':[out(.38)]*3,'k02':doors(.378,.28),'k04':doors(.378,.17),
 'k03':[drop(.275,.296)],'k05':[hinge(.296,.31,1.62)]*2,
 'b04':[hinge(-.212,.302,-1.78)],'b07':[hinge(-.212,.302,-1.78)],'b25':[hinge(-.208,.19,-1.78)],
 'k07':[drop(.11,.285)],'k07s':[drop(.11,.285)],'k26':doors(.439,.306),
 'k27':[hinge(.288,.24,1.64)],'k28':[hinge(.288,.29,1.64)],
 'k19':[hinge(-.147,.27,-1.58),out(.4)],'k19-400':[hinge(-.197,.27,-1.58),out(.4)]}
table={}
for f in sorted(root.glob('*.glb')):
 load(f);key=f.stem
 k=key[3:]
 if not g.get('animations') and key!='zm_l03' and k not in recipes:continue
 nodes=g['nodes'];links={};elements=[];markers=[]
 def collect(idx,P):
  node=nodes[idx]
  L=np.eye(4);L[:3,:3]=Rotation.from_quat(node.get('rotation',[0,0,0,1])).as_matrix()@np.diag(node.get('scale',[1]*3))
  L[:3,3]=node.get('translation',[0]*3)
  if 'matrix' in node:L=np.array(node['matrix']).reshape(4,4).T
  W=P@L;start=len(elements)
  if 'mesh'in node:
   for p in g['meshes'][node['mesh']]['primitives']:
    q=acc(p['attributes']['POSITION']);i=acc(p['indices']).ravel() if 'indices'in p else np.arange(len(q))
    elements.extend([idx]*len(i))
    if k in recipes:
     pos=(q@W[:3,:3].T+W[:3,3])*1000
     a,ix=np.unique(pos.round(2),axis=0,return_inverse=True)
     j=ix.ravel()[i].reshape(-1,3)
     mat=coo_matrix((np.ones(j.size),(j.ravel(),np.roll(j,1,1).ravel())),shape=(len(a),len(a)))
     c,l=connected_components(mat,directed=False)
     tags=[]
     for cc in range(c):
      part=a[l==cc]
      tags.append(classify(k,g['materials'][p['material']]['name'],part.min(0),part.max(0)))
     markers.extend(np.array(tags)[l[j[:,0]]].repeat(3))
    if key=='zm_l03':
     m=g['materials'][p['material']]['name']
     for x,y,z in q[i].reshape(-1,3,3).mean(1):
      tag=0
      if m=='Graphite' and z>.2:tag=3
      if m=='Clay lacquer' or (m=='Champagne' and y>-.45):tag=1 if x<0 else 2
      markers.extend([tag]*3)
  for ch in node.get('children',[]):collect(ch,W)
  links[idx]=(start,len(elements),P,W)
 for idx in g['scenes'][g.get('scene',0)]['nodes']:collect(idx,np.eye(4))
 groups=[];insets=[]
 def ranges(tag):
  return np.flatnonzero(np.diff(np.r_[False,np.array(markers)==tag,False])).reshape(-1,2).tolist()
 if k in recipes:
  for tag,move in enumerate(recipes[k],1):
   paths=[[lo,hi,*move] for lo,hi in ranges(tag)]
   assert paths,(k,tag)
   groups.append(paths)
  insets=ranges(-1)
 if key=='zm_l03':
  # Both leaves share one action. Retract the flat shadow insert behind
  # the real shelves when opening, preserving the original closed front.
  paths=[]
  insets=ranges(3)
  for tag in [1,2]:
   ids=np.flatnonzero(np.diff(np.r_[False,np.array(markers)==tag,False])).reshape(-1,2)
   for lo,hi in ids:
    sign=1 if tag==1 else -1
    paths.append([int(lo),int(hi),*([0,0,0,0,0,-.565,0] if tag==3 else [-sign*.577,1.2,.290,0,1,0,-sign*1.52])])
  groups.append(paths)
 for a in g.get('animations',[]):
  if 'turntable' in a.get('name','').lower():continue
  paths=[]
  for chan in a['channels']:
   t=chan['target'];idx=t['node'];s=a['samplers'][chan['sampler']]
   lo,hi,P,W=links[idx];q=acc(s['output']).astype(float)
   if t['path']=='translation':
    vec=(q-q[0])@P[:3,:3].T;axis=vec[np.argmax(np.linalg.norm(vec,axis=1))];angle=0
   else:
    rr=Rotation.from_quat(q)
    vec=(rr*rr[0].inv()).as_rotvec();v=vec[np.argmax(np.linalg.norm(vec,axis=1))]
    angle=np.linalg.norm(v);axis=P[:3,:3]@v;axis=axis/np.linalg.norm(axis)
   paths.append([lo,hi,*np.round([*W[:3,3],*axis,angle],6).tolist()])
  if paths:groups.append(paths)
 print(key,len(elements)//3,[(p[0],p[1],p[5:]) for group in groups for p in group][:5])
 if groups:table[key+'.glb']=[len(elements),groups,insets]
raw=json.dumps(table,separators=(',',':'),allow_nan=False)
Path('experiments/local_pathtracer/app/src/main/java/ru/zamer/pathtracer/WalkCatalog.java').write_text(
   'package ru.zamer.pathtracer;\n// Generated by zamer-app/tool/walk_motion.py from the R3.1 assets.\nfinal class WalkCatalog { static final String DATA='+json.dumps(raw)+'; }\n')
