"""P54 depth-aware reconstruction, clipping and reactive history checks."""
import numpy as np
rng=np.random.default_rng(54)
for _ in range(1000):
    f=rng.random(2)
    w=np.array([(1-f[0])*(1-f[1]),f[0]*(1-f[1]),(1-f[0])*f[1],f[0]*f[1]])
    assert np.isclose(w.sum(),1)
    depths=np.array([2.,2.01,4.,4.])
    valid=abs(depths-2)<.036
    cov=w[valid].sum()
    if cov>=.2:
        colors=np.array([[.2,.3,.4],[.2,.3,.4],[6.,6.,6.],[6.,6.,6.]])
        assert np.allclose((colors[valid]*w[valid,None]).sum(axis=0)/cov,[.2,.3,.4])
    lo=rng.uniform(-1,0,3);hi=rng.uniform(0,1,3)
    anchor=rng.uniform(lo,hi);h=rng.uniform(-4,4,3)
    d=h-anchor;lim=np.where(d>=0,hi-anchor,anchor-lo)
    t=np.where(abs(d)<1e-6,1,lim/np.maximum(abs(d),1e-6))
    result=anchor+np.clip(t.min(),0,1)*d
    assert np.all(result>=lo-1e-9) and np.all(result<=hi+1e-9)
def smooth(a,b,x):
    t=np.clip((x-a)/(b-a),0,1);return t*t*(3-2*t)
def weight(m,c,r):return (.92-.47*smooth(.35,10,m))*smooth(.2,.95,c)*(1-.75*smooth(.10,.65,r))
assert weight(0,1,0)>.9
assert weight(12,1,0)<.5
assert weight(0,.3,0)<.1
assert weight(0,1,.8)<.25
print('P54_TAA_REFERENCE_OK')
