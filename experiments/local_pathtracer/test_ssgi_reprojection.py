"""P42 camera rotation reprojection, rejection and bounded temporal blend."""
import numpy as np
rng=np.random.default_rng(42)
def camera(a):
    y,p=a
    f=np.array([np.sin(y)*np.cos(p),np.sin(p),-np.cos(y)*np.cos(p)])
    r=np.cross(f,[0,1,0]);r/=np.linalg.norm(r)
    return np.column_stack((r,np.cross(r,f),f))
scale=np.array([.63*2345/774,.63])
for _ in range(1000):
    a=rng.uniform(-.6,.6,2);b=a+rng.uniform(-.15,.15,2)
    uv=rng.uniform(.1,.9,2);z=rng.uniform(.2,4.0)
    p=z*np.r_[(uv*2-1)*scale,1.]
    old=camera(b).T@camera(a)@p
    assert np.allclose(camera(b)@old,camera(a)@p)
    assert np.allclose(camera(a).T@camera(a)@p,p)
    if old[2]>.04:
        uv0=old[:2]/(old[2]*scale)*.5+.5
        assert np.allclose(old,old[2]*np.r_[(uv0*2-1)*scale,1.])
def accept(z,old_z,nd):
    return old_z>.04 and abs(old_z-z)<=max(.04,.025*z) and nd>=.9
assert accept(2,2.01,.99)
assert not accept(2,1.8,1)
assert not accept(2,2,.8)
assert not accept(2,0,1)
for _ in range(500):
    c=rng.uniform(.005,.35);old_c=min(rng.uniform(0,.35),c*1.5)
    e=rng.uniform(0,4,3);span=np.maximum(.12,e*.6)
    old=np.clip(rng.uniform(0,4,3),np.maximum(e-span,0),e+span)
    w=rng.uniform(0,.65)
    a=(1-w)*c+w*old_c
    mixed=((1-w)*e*c+w*old*old_c)/a
    assert np.all(mixed>=np.maximum(0,e-span)-1e-12)
    assert np.all(mixed<=e+span+1e-12)
print('SCREEN_GI_REPROJECTION_OK')
