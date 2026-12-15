"""Check P22's camera projection/inversion and octahedral normal encoding."""
import numpy as np
rng=np.random.default_rng(22)
p=rng.uniform([-1,-1,.1],[1,1,5],(1000,3))
aspect=2345/774
j=np.array([.0003,-.0005])
uv=(p[:,:2]/(p[:,2,None]*np.array([.63*aspect,.63]))+j)*.5+.5
depth=(1.002002-.02002002/p[:,2])*.5+.5
z=.02002002/(1.002002-(depth*2-1))
recovered=np.column_stack(((uv*2-1-j)*np.array([.63*aspect,.63])*z[:,None],z))
assert np.allclose(p,recovered,atol=1e-9)
n=rng.normal(size=(10000,3));n/=np.linalg.norm(n,axis=1,keepdims=True)
q=n/np.abs(n).sum(axis=1,keepdims=True)
v=q[:,:2].copy()
m=q[:,2]<0
v[m]=(1-np.abs(v[m,::-1]))*np.where(v[m]>=0,1,-1)
f=np.round((v*.5+.5)*255)/255*2-1
nn=np.column_stack((f,1-np.abs(f).sum(axis=1)))
m=nn[:,2]<0
nn[m,:2]=(1-np.abs(f[m,::-1]))*np.where(f[m]>=0,1,-1)
nn/=np.linalg.norm(nn,axis=1,keepdims=True)
assert np.min(np.sum(n*nn,axis=1))>.999
print('SSR_PROJECTION_OK')
