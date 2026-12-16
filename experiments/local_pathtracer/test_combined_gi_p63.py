"""P63 packed index mapping, validity and FP16 quantization checks."""
import numpy as np
from combine_gi import combine_gi
rng=np.random.default_rng(63)
src=rng.uniform(-2,2,(7,5,2,2,4,9,4)).astype('<f2')
mask=rng.integers(0,2,(7,5,2,1,1,9))
src[...,3]=mask
src[...,:3]*=src[...,3,None]
dst=combine_gi(src.reshape(7,5,144,4)).reshape(7,5,2,2,4,9,4)
assert np.array_equal(dst[:,:,0,...,3],src[:,:,:,0,...,3])
assert np.array_equal(dst[:,:,1,...,3],src[:,:,:,0,...,3])
normals=rng.normal(size=(1000,3))
normals/=np.linalg.norm(normals,axis=1,keepdims=True)
for mode,scale in enumerate((.65,.08)):
    expect=src[:,:,:,0,...,:3].astype(np.float32)*scale+src[:,:,:,1,...,:3].astype(np.float32)
    actual=dst[:,:,mode,...,:3].astype(np.float32)
    assert np.max(abs(expect-actual))<.002
    for _ in range(1000):
        z,y,scene,x=(rng.integers(k) for k in (7,5,2,9))
        n=normals[_]
        weights=np.r_[1,n]
        old=weights@expect[z,y,scene,:,x]
        new=weights@actual[z,y,scene,:,x]
        assert np.max(abs(np.maximum(old,0)-np.maximum(new,0)))<.006
        for k in range(4):
            group=mode*8+scene*4+k
            assert np.array_equal(dst.reshape(7,5,144,4)[z,y,x+group*9],dst[z,y,mode,scene,k,x])
print('P63_COMBINED_GI_REFERENCE_OK')
