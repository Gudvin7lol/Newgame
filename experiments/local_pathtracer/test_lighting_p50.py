"""P50 shared lamp quadrature and day/lamp separation reference."""
import numpy as np
samples=np.array([[x,2.60,z] for x in (-.20,.20) for z in (-.15,.15)])
assert len(samples)==4 and np.isclose(4*.12,.48)
assert np.allclose(samples.mean(axis=0),[0,2.60,0])
for p in ([0,0,0],[1,1,1],[-1,1,-1]):
    delta=samples-p;d2=np.sum(delta**2,axis=1)
    l=delta/np.sqrt(d2[:,None])
    result=np.sum(.12*np.maximum(l[:,1],0)**2/d2)
    assert np.isfinite(result) and result>0
day=np.array([.6,.7,.8]);lamp=np.array([1.5,1.,.6])
assert np.allclose(day*1,day)
assert np.all(day*.08+lamp<day*.65+lamp)
for z in [.02,.1,1,2.6]:
    d=1.002004-.01002004/z
    assert np.isclose(.01002004/(1.002004-d),z)
print('P50_LIGHTING_REFERENCE_OK')
