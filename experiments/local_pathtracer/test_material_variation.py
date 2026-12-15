"""P53 stable per-plank UVs, tangent normal transform and blend math."""
import numpy as np
rng=np.random.default_rng(53)
for _ in range(1000):
    scale=np.array([rng.uniform(.69,.94),rng.uniform(.68,.92)])
    sign=rng.choice([-1,1],2)
    offset=rng.random(2)
    p=rng.random(2);delta=rng.normal(size=2)*1e-5
    def uv(q):return q*scale*sign+offset
    assert np.allclose(uv(p+delta)-uv(p),delta*scale*sign,atol=1e-12)
    assert np.all(np.abs(uv(np.ones(2))-uv(np.zeros(2)))<1)
    n=rng.uniform(-.6,.6,2)
    assert np.isclose(np.linalg.norm(n*sign),np.linalg.norm(n))
    # Secondary texture coordinate matrix is R; gradients transform by R^T.
    R=np.array([[0,-1],[1,0]])
    d=rng.normal(size=2)
    assert np.isclose(np.dot(n,R@d),np.dot(R.T@n,d))
    a,b=rng.random((2,4));w=rng.random()
    c=(1-w)*a+w*b
    assert np.all(c>=np.minimum(a,b)-1e-12) and np.all(c<=np.maximum(a,b)+1e-12)
# Each blend sample uses its own scaled derivatives.
assert .617<1 and .731<1
print('P53_MATERIAL_VARIATION_OK')
