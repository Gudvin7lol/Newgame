"""P44 visibility moments, atlas layout and confidence reference."""
import numpy as np
rng=np.random.default_rng(44)
atlas=np.zeros((560,72),dtype=int)
for scene in range(2):
    for z in range(7):
        for y in range(5):
            for x in range(9):
                a=(scene*35+z*5+y)*8;b=x*8
                atlas[a:a+8,b:b+8]+=1
assert np.all(atlas==1)
def visibility(distance,mean,second):
    var=max(second-mean*mean,.0025)
    excess=max(distance-mean-.08,0.)
    return (var/(var+excess**2))**3
assert visibility(.2,.3,.09)==1
assert visibility(.6,.15,.025)<.001
assert visibility(.6,.8,.65)==1
for _ in range(1000):
    d=np.sort(rng.uniform(0,6,2))
    mean=rng.uniform(0,6)
    second=mean**2+rng.uniform(0,2)
    assert 0<=visibility(d[1],mean,second)<=visibility(d[0],mean,second)<=1
# Trilinear interpolation reproduces a constant field when all probes see it.
for _ in range(100):
    f=rng.random(3)
    weights=np.array([np.prod(np.where([x,y,z],f,1-f)) for z in range(2) for y in range(2) for x in range(2)])
    assert abs(weights.sum()-1)<1e-12
    assert np.allclose((weights[:,None]*[.2,.3,.4]).sum(axis=0),[.2,.3,.4])
# P81: tetrahedral weights retain constant and linear fields.
for _ in range(5000):
    f=rng.random(3)
    corners=np.array([[x,y,z] for z in range(2) for y in range(2) for x in range(2)])
    weights=np.array([max(0.,min([1.]+list(f[c==1]))-max([0.]+list(f[c==0]))) for c in corners])
    assert np.count_nonzero(weights)<=4
    assert np.isclose(weights.sum(),1.)
    assert np.allclose(weights@corners,f)
print('GI_VISIBILITY_REFERENCE_OK')

# P75: bounded shading normal preserves the geometric hemisphere.
def diffuse_normal(g,n):
    tangent=n-g*np.dot(n,g)
    slope=np.linalg.norm(tangent)
    if slope<=1e-5:return g
    v=g+tangent*min(slope*.65,.35)/slope
    return v/np.linalg.norm(v)
for _ in range(5000):
    g,n=rng.normal(size=(2,3))
    g/=np.linalg.norm(g);n/=np.linalg.norm(n)
    v=diffuse_normal(g,n)
    assert np.isclose(np.linalg.norm(v),1)
    assert v@g>=1/np.sqrt(1+.35**2)-1e-12
    assert np.allclose(diffuse_normal(g,g),g)
    assert np.allclose(diffuse_normal(g,-g),g)
    # A constant irradiance field cannot change with the normal.
    coeff=np.array([[.2,.3,.4],[0,0,0],[0,0,0],[0,0,0]])
    assert np.allclose(np.r_[1,v]@coeff,np.r_[1,g]@coeff)
print('P75_DIRECTIONAL_MATERIAL_GI_OK')
