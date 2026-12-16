"""Combine prefiltered linear HDR reflection groups for fixed lighting presets."""
import numpy as np
def combine_reflections(pixels):
    if pixels.ndim!=4 or pixels.shape[0]!=12 or pixels.shape[-1]!=4:
        raise ValueError("unexpected reflection layers")
    src=pixels.reshape(2,2,3,*pixels.shape[1:]).astype(np.float32)
    day=src[:,0]
    lamp=src[:,1]
    result=np.ones_like(src,dtype='<f2')
    for mode,scale in enumerate((.65,.08)):
        result[mode,...,:3]=day[...,:3]*np.float32(scale)+lamp[...,:3]
    assert np.isfinite(result).all() and (result>=0).all()
    return result.reshape(pixels.shape)
