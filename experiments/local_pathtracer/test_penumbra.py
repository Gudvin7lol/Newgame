"""CPU reference for P26 finite window patch penumbra projection."""
import numpy as np
for z in np.geomspace(.04,4.,100):
    d=1.002004-.01002004/z
    assert abs(.01002004/(1.002004-d)-z)<1e-9
def radius(receiver,blocker):
    return np.clip(np.array([.45/6,.35/4])*max(receiver-blocker,0)/max(receiver*blocker,.025),1.5/1024,42/1024)
assert np.allclose(radius(1,1),1.5/1024)
assert np.all(radius(2,1)>radius(1.01,1))
assert np.all(radius(3,.3)<=42/1024)
for b in (.1,.5,1.):
    v=np.array([radius(z,b) for z in np.linspace(b,4,100)])
    assert np.min(np.diff(v,axis=0))>=-1e-10
print('PENUMBRA_REFERENCE_OK')
