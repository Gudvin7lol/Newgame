"""P57 packed-map and ray-footprint reference checks."""
import math
import numpy as np
def lod(footprint,scale,size):
    return min(math.log2(size),max(0,math.log2(max(footprint*scale*size,1))))
for size in (512,1024):
    assert lod(0,3,size)==0
    assert lod(10,3,size)==math.log2(size)
    assert lod(.01,3,size)>=lod(.001,3,size)
    assert abs(lod(.004,3,size)-lod(.002,3,size)-1)<1e-8
rng=np.random.default_rng(57)
for _ in range(500):
    n=rng.normal(size=3);n/=np.linalg.norm(n)
    w=abs(n)**6;w/=w.sum()
    keep=w>=.005
    assert keep.any()
    w=w[keep]/w[keep].sum()
    assert np.isclose(w.sum(),1)
    p=rng.random((len(w),4))
    m=w@p
    assert np.all((m>=0)&(m<=1))
    assert .5<=.5+m[2]<=1.5
    xy=rng.uniform(-.6,.6,2);sign=rng.choice([-1,1],2)
    assert np.isclose(np.linalg.norm(xy*sign),np.linalg.norm(xy))
    assert np.isclose(np.linalg.norm([xy[1],-xy[0]]),np.linalg.norm(xy))
cone=1.26/634
width=2*cone
spread=cone+.16*.6**2
assert width+spread>width
print('P57_PHOTO_MATERIALS_OK')
