"""P61: bounded sparse triplanar weight error, continuity and tap budgets."""
import numpy as np
rng=np.random.default_rng(61)
def dense(n):
    w=np.abs(n)**6
    return w/w.sum(axis=-1,keepdims=True)
def sparse(w):
    t=np.clip((w-.002)/.006,0,1)
    q=w*t*t*(3-2*t)
    return q/q.sum(axis=-1,keepdims=True)
n=rng.normal(size=(100000,3))
n/=np.linalg.norm(n,axis=1,keepdims=True)
w=dense(n);q=sparse(w)
assert np.allclose(q.sum(axis=1),1)
# Total variation bounds the error of blending any packed [0,1] channel.
tv=.5*np.abs(w-q).sum(axis=1)
assert tv.max()<=.016+1e-8
assert np.max(np.sum(w*(q==0),axis=1))<=.004+1e-8
assert np.allclose(sparse(dense(np.eye(3))),np.eye(3))
assert np.allclose(sparse(dense(np.ones((1,3)))),np.full((1,3),1/3))
for edge in (.002,.008):
    a=np.array([edge-1e-8,.4,.6-edge+1e-8])
    b=np.array([edge+1e-8,.4,.6-edge-1e-8])
    assert np.max(np.abs(sparse(a)-sparse(b)))<1e-6
print('P61_SPARSE_MATERIAL_OK', 'max_packed_channel_error',float(tv.max()),'synthetic_mean_axes',float((q>0).sum(axis=1).mean()))
