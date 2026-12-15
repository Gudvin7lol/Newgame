"""P37 encoded depth comparisons and adaptive PCF CPU reference."""
import math
import numpy as np
rng=np.random.default_rng(37)
for _ in range(10000):
    receiver=rng.uniform(.025,4.0)
    bias=rng.uniform(.008,.020)
    raw=rng.uniform(0.,1.)
    z=.01002004/max(1.002004-raw,1e-6)
    threshold=1.002004-.01002004/max(receiver-bias,1e-6)
    assert (z<receiver-bias)==(raw<threshold)
    assert (z>=receiver-bias)==(raw>=threshold)
order=[0,3,6,9,1,2,4,5,7,8,10,11]
assert sorted(order)==list(range(12))
def resolve(samples,radius):
    first=sum(samples[i] for i in order[:4])
    if radius<=3 and first in (0,4):return first/4,4
    return sum(samples)/12,12
assert resolve([1]*12,2)==(1,4)
assert resolve([0]*12,2)==(0,4)
assert resolve([1]*12,4)==(1,12)
assert resolve([1,0,0,0,1,0,1,0,1,0,1,0],2)==(5/12,12)
print('SHADOW_FAST_REFERENCE_OK')
