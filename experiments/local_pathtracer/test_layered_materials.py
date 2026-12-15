"""P45 finite layered material response and directional GGX reference."""
import math
import numpy as np
rng=np.random.default_rng(45)
def fresnel(c):return .04+.96*(1-np.clip(c,0,1))**5
assert abs(fresnel(1)-.04)<1e-12
assert fresnel(0)==1
for coat in (0,.28,.35,.48,1):
    for nv in np.linspace(0,1,21):
        for nl in np.linspace(0,1,21):
            t=(1-coat*fresnel(nv))*(1-coat*fresnel(nl))
            assert 0<=t<=1
            if coat==0:assert t==1
def distribution(h,rough,aniso):
    alpha=rough*rough;aspect=math.sqrt(1-.9*aniso)
    ax=max(.025,alpha/aspect);ay=max(.025,alpha*aspect)
    return 1/(math.pi*ax*ay*((h[0]/ax)**2+(h[1]/ay)**2+h[2]**2)**2)
for _ in range(500):
    h=rng.normal(size=3);h/=np.linalg.norm(h)
    h[2]=abs(h[2]);rough=rng.uniform(.28,.95);alpha=rough**2
    assert np.isclose(distribution(h,rough,0),alpha**2/(math.pi*(h[2]**2*(alpha**2-1)+1)**2))
    assert np.isfinite(distribution(h,rough,.35))
    assert distribution(h,rough,.35)>0
h=np.array([.3,0,math.sqrt(1-.3**2)])
assert not np.isclose(distribution(h,.45,.35),distribution(h[[1,0,2]],.45,.35))
for rough in np.linspace(.65,.98,8):
    for nh in np.linspace(0,1,32):
        inv=1/max(rough**2,.12)
        d=(2+inv)*max(1-nh**2,0)**(.5*inv)/(2*math.pi)
        assert np.isfinite(d) and d>=0
print('LAYERED_MATERIAL_REFERENCE_OK')
