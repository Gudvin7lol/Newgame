"""P39 projection and bilateral acceptance reference."""
import numpy as np
rng=np.random.default_rng(39)
for _ in range(500):
    yaw,pitch=rng.uniform(-1,1,2)
    f=np.array([np.sin(yaw)*np.cos(pitch),np.sin(pitch),-np.cos(yaw)*np.cos(pitch)])
    r=np.cross(f,[0,1,0]);r/=np.linalg.norm(r)
    u=np.cross(r,f)
    ndc=rng.uniform(-1,1,2);z=rng.uniform(.1,5)
    delta=z*(f+.63*(r*ndc[0]*3+u*ndc[1]))
    assert np.allclose([delta@r/(z*.63*3),delta@u/(z*.63)],ndc)
    d=(1.002002-.02002002/z)*.5+.5
    assert abs(.02002002/(1.002002-(2*d-1))-z)<1e-8
def weight(z,qz,nd,spatial):
    dz=abs(qz-z)
    if dz>max(.04,.04*z) or nd<.8:return 0
    return spatial*np.exp(-dz/max(.025,.025*z))*nd**12
assert weight(2,2,1,.25)==.25
assert weight(2,1,1,.25)==0
assert weight(2,2,.5,.25)==0
assert 0<weight(2,2.01,.99,.25)<.25
print('CACHED_AO_REFERENCE_OK')
