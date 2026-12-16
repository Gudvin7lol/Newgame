"""P64 layer order, linear blending and quantization reference."""
import numpy as np
from combine_reflections import combine_reflections
rng=np.random.default_rng(64)
for level in range(5):
    h,w=64>>level,128>>level
    pixels=rng.uniform(0,16,(12,h,w,4)).astype('<f2')
    pixels[...,3]=1
    merged=combine_reflections(pixels).astype(np.float32)
    for mode,scale in enumerate((.65,.08)):
        for scene in range(2):
            for probe in range(3):
                base=scene*6+probe
                expect=scale*pixels[base,...,:3].astype(np.float32)+pixels[base+3,...,:3].astype(np.float32)
                actual=merged[mode*6+scene*3+probe,...,:3]
                assert np.max(abs(expect-actual))<=.016
                assert np.all(merged[mode*6+scene*3+probe,...,3]==1)
    # Spatial/bilinear filtering of the combined source is linear,
    # within the quantization error of each stored FP16 texel.
    flat=pixels.reshape(12,-1,4).astype(np.float32)
    out=merged.reshape(12,-1,4)
    for _ in range(100):
        mode,scene,probe=(rng.integers(k) for k in (2,2,2))
        s=(.65,.08)[mode];u=rng.random();idx=rng.integers(h*w,size=4)
        weight=rng.random(4);weight/=weight.sum()
        old=[];new=[]
        for i in (probe,probe+1):
            b=scene*6+i
            old.append(weight@(s*flat[b,idx,:3]+flat[b+3,idx,:3]))
            new.append(weight@out[mode*6+scene*3+i,idx,:3])
        assert np.max(abs((1-u)*(old[0]-new[0])+u*(old[1]-new[1])))<=.016
print('P64_COMBINED_REFLECTION_OK')
