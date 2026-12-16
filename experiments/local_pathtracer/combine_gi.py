"""Precombine the existing FP16 GI coefficient groups for fixed lamp presets."""
import numpy as np

def combine_gi(volume):
    # Source: scene, light group, coefficient, X. Destination:
    # lighting preset, scene, coefficient, X. Preserve validity alpha.
    if volume.shape!=(7,5,144,4):
        raise ValueError("unexpected GI volume shape")
    src=volume.reshape(7,5,2,2,4,9,4).astype(np.float32)
    day=src[:,:,:,0]
    lamp=src[:,:,:,1]
    if not np.array_equal(day[...,3],lamp[...,3]):
        raise ValueError("day/lamp validity mismatch")
    out=np.empty((7,5,2,2,4,9,4),dtype='<f2')
    for preset,scale in enumerate((.65,.08)):
        out[:,:,preset,...,:3]=day[...,:3]*np.float32(scale)+lamp[...,:3]
        out[:,:,preset,...,3]=day[...,3]
    assert np.isfinite(out).all()
    return out.reshape(7,5,144,4)
