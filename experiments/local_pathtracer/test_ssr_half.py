"""P35 half resolution mapping and conservative bilateral reconstruction."""
import math
for full in (1,2,3,7,774,2345):
    half=(full+1)//2
    reps=[min(full-1,int((i+.5)*full/half)) for i in range(half)]
    assert all(0<=i<full for i in reps)
    assert len(set(reps))==half
def weight(spatial,z,qz,nd,dr):
    dz=abs(qz-z)
    if dz>max(.04,.035*z) or nd<.8 or dr>.15:return 0.
    return spatial*math.exp(-dz/max(.015,.012*z))*nd**16*math.exp(-dr*12)
assert weight(.25,2,2,1,0)==.25
assert weight(.25,2,1,1,0)==0
assert weight(.25,2,2,.4,0)==0
assert weight(.25,2,2,1,.3)==0
assert weight(.25,2,2.01,.99,.01)<.25
w,h=2345,774
assert ((w+1)//2)*((h+1)//2)<w*h*.251
print('SSR_HALF_REFERENCE_OK')
