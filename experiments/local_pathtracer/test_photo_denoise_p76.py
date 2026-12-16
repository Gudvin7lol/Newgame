"""P76 CPU reference for progressive spatial filter weights."""
import math
def smooth(a,b,x):
    t=max(0.,min(1.,(x-a)/(b-a)))
    return t*t*(3-2*t)
def weights(spp):
    return [1.,1.-smooth(128,768,spp),1.-smooth(32,256,spp)]
def blend(spp):
    return .85-.60*smooth(128,1024,spp)
assert weights(16)==[1,1,1]
assert weights(256)[2]==0
assert weights(768)==[1,0,0]
assert abs(blend(1024)-.25)<1e-8
for i in range(1,4097):
    assert all(0<=a<=b<=1 for a,b in zip(weights(i),weights(i-1)))
    assert .24999<=blend(i)<=blend(i-1)<=.85001
    # A normalized weighted filter preserves a constant surface.
    for c in [0.,.1,.5,1.]:
        w=weights(i)
        assert abs((4*c+8*sum(w)*c)/(4+8*sum(w))-c)<1e-12
print('P76_PHOTO_DENOISE_OK')
