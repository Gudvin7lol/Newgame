"""P77 reference: conservative local hybrid edge classification."""
import numpy as np
def edge(center,neighbors):
    z=sum(center[:2])
    return any(abs(q[2]-center[2])>.25 or abs(q[3]-center[3])>.25 or
               (center[2]>.5 and abs(sum(q[:2])-z)>max(.025,.02*z))
               for q in neighbors)
c=(2.,.001,9,3)
assert not edge(c,[c]*4)
assert not edge(c,[(2.,.002,9,3)]*4)
assert edge(c,[c,c,(2.,.001,9,4),c])
assert edge(c,[c,c,(3.,0,9,3),c])
assert edge(c,[c,c,(0,0,0,0),c])
assert edge((0,0,0,0),[c]*4)
assert not edge((0,0,0,0),[(0,0,0,0)]*4)
# FP16 split depth and integer material labels survive packing.
rng=np.random.default_rng(77)
for z in rng.uniform(.03,9.9,5000):
    coarse=np.floor(z*128)/128
    p=np.array([coarse,z-coarse,9,3],dtype=np.float16).astype(float)
    assert abs(p[0]+p[1]-z)<.004
    assert p[2]==9 and p[3]==3
    assert not edge(p,[p]*4)
print('P77_HYBRID_EDGE_REFERENCE_OK')
