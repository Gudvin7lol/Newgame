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

# P69: equal-luminance but different-colour history is reactive in motion.
def ycocg(c):
    r,g,b=c
    return np.array([.25*r+.5*g+.25*b,.5*(r-b),.25*(-r+2*g-b)])
def reactive(current,history,motion):
    c,h=ycocg(current),ycocg(history)
    luma=abs(h[0]-c[0])/max(.04,h[0],c[0])
    chroma=np.linalg.norm(h[1:]-c[1:])/max(.08,h[0],c[0])
    return max(luma,chroma*smooth(.35,4.,motion))
red=[1.,0.,0.];blue=[0.,0.,1.]
assert reactive(red,blue,0)==0
assert reactive(red,blue,4)>.65
assert weight(4,1,reactive(red,blue,4))<weight(4,1,0)*.3
assert reactive(red,red,12)==0
# Center reuse preserves the old moment calculation.
for _ in range(500):
    values=rng.random((9,3))
    mask=rng.random(9)>.5
    mask[4]=True
    rest=values[mask & (np.arange(9)!=4)]
    assert np.allclose((values[4]+rest.sum(axis=0))/mask.sum(),values[mask].mean(axis=0))
    assert np.allclose((values[4]**2+(rest**2).sum(axis=0))/mask.sum(),(values[mask]**2).mean(axis=0))
print('P69_TAA_CHROMA_REFERENCE_OK')
