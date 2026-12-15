"""P31 rotation reprojection and depth rejection CPU reference."""
import numpy as np
rng=np.random.default_rng(31)
def camera(yaw,pitch):
    f=np.array([np.sin(yaw)*np.cos(pitch),np.sin(pitch),-np.cos(yaw)*np.cos(pitch)])
    r=np.cross(f,[0,1,0]);r/=np.linalg.norm(r)
    return np.column_stack((r,np.cross(r,f),f))
scale=np.array([.63*2345/774,.63])
for _ in range(500):
    now=rng.uniform(-.6,.6,2);prev=now+rng.uniform(-.2,.2,2)
    ndc=rng.uniform(-.7,.7,2);jitter=rng.uniform(-.001,.001,2)
    ray=np.r_[ndc*scale,1.]
    old=camera(*prev).T@camera(*now)@ray
    z=rng.uniform(.2,4)
    point=camera(*now)@(ray*z)
    assert np.allclose(old*z,camera(*prev).T@point)
    assert np.allclose(camera(*now).T@camera(*now)@ray,ray)
    uv=(ndc+jitter)*.5+.5
    assert np.allclose((ray[:2]/scale+jitter)*.5+.5,uv)
    depth=(1.002002-.02002002/z)*.5+.5
    assert abs(.02002002/(1.002002-(2*depth-1))-z)<1e-9
def valid(old,expected):return abs(old-expected)<=max(.025,.018*expected)
assert valid(2.01,2) and not valid(1,2) and not valid(2,1)
print('TAA_REPROJECTION_REFERENCE_OK')
