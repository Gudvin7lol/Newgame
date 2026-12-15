"""P41 compact guide, segment visibility and static history reference."""
import numpy as np
rng=np.random.default_rng(41)
for q in range(256):
    v=np.uint8(q)
    assert (int(v)//32,(int(v)%32)//4,int(v)%4)==(q//32,(q%32)//4,q%4)
baked=np.linspace(0,4,10001)
encoded=np.rint(np.sqrt(baked/4)*255)/255
assert np.max(np.abs(encoded**2*4-baked))<.016
values=rng.uniform(0,4,(8,3))
confidence=rng.uniform(0,.35,8)
weighted=np.zeros(4)
for i in range(8):
    current=np.r_[values[i]*confidence[i],confidence[i]]
    weighted=(weighted*i+current)/(i+1)
assert np.allclose(weighted[:3]/weighted[3],np.average(values,axis=0,weights=confidence))
assert abs(weighted[3]-np.mean(confidence))<1e-12
def visible(depths,zs):
    return all(d>=z-max(.045,.025*z) for d,z in zip(depths,zs))
assert visible([2,2,2],[2,2,2])
assert not visible([1,2,2],[2,2,2])
assert not visible([2,2,1],[2,2,2])
print('SCREEN_GI_HISTORY_REFERENCE_OK')
