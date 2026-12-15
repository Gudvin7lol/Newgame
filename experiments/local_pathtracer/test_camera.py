"""CPU reference checks for P24 exposure and soft-knee bloom."""
import math
def adapt(old,target,dt):
    tau=.35 if target<old else 1.1
    a=1-math.exp(-dt/tau)
    return 2**((1-a)*math.log2(old)+a*math.log2(target))
for old,target in [(4,.25),(.25,4),(1,1)]:
    v=old
    for _ in range(120):
        n=adapt(v,target,1/60)
        assert min(v,target)-1e-10<=n<=max(v,target)+1e-10
        v=n
    assert abs(math.log2(v/target))<abs(math.log2(old/target)) or old==target
assert adapt(1,.25,1/30)<1<adapt(1,4,1/30)
assert abs(.227027+2*.316216+2*.070270-1)<1e-5
def bright(l):
    s=max(0,min(1,l-.5))
    return max(l-1,s*s/2)/max(l,.0001)
assert bright(.1)==0
assert 0<bright(1)<bright(2)<bright(10)<1
assert all(0<=bright(i/100)<=1 for i in range(10000))
print('CAMERA_REFERENCE_OK')
