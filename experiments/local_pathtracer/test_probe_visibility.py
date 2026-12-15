"""P44 visibility moments, atlas layout and confidence reference."""
import numpy as np
rng=np.random.default_rng(44)
atlas=np.zeros((560,72),dtype=int)
for scene in range(2):
    for z in range(7):
        for y in range(5):
            for x in range(9):
                a=(scene*35+z*5+y)*8;b=x*8
                atlas[a:a+8,b:b+8]+=1
assert np.all(atlas==1)
def visibility(distance,mean,second):
    var=max(second-mean*mean,.0025)
    excess=max(distance-mean-.08,0.)
    return (var/(var+excess**2))**3
assert visibility(.2,.3,.09)==1
assert visibility(.6,.15,.025)<.001
assert visibility(.6,.8,.65)==1
for _ in range(1000):
    d=np.sort(rng.uniform(0,6,2))
    mean=rng.uniform(0,6)
    second=mean**2+rng.uniform(0,2)
    assert 0<=visibility(d[1],mean,second)<=visibility(d[0],mean,second)<=1
# Trilinear interpolation reproduces a constant field when all probes see it.
for _ in range(100):
    f=rng.random(3)
    weights=np.array([np.prod(np.where([x,y,z],f,1-f)) for z in range(2) for y in range(2) for x in range(2)])
    assert abs(weights.sum()-1)<1e-12
    assert np.allclose((weights[:,None]*[.2,.3,.4]).sum(axis=0),[.2,.3,.4])
print('GI_VISIBILITY_REFERENCE_OK')
