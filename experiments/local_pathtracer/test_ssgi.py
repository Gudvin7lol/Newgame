"""P40 bounded local GI replacement and guide packing reference."""
import numpy as np
for r in range(8):
    for g in range(16):
        for b in range(8):
            v=1+r*128+g*8+b
            assert float(np.float16(v))==v
            q=int(v)-1
            assert (q//128,(q%128)//8,q%8)==(r,g,b)
rng=np.random.default_rng(40)
for _ in range(1000):
    baked=rng.uniform(0,2,3)
    direct=rng.uniform(0,3,3)
    local=np.minimum(rng.uniform(0,4,3),baked*2+.12)
    c=rng.uniform(0,.35)
    result=direct+baked+c*(local-baked)
    assert np.all(result>=direct+.65*baked-1e-12)
    assert np.all(result<=direct+1.35*baked+.042+1e-12)
    assert np.allclose(direct+baked+0*(local-baked),direct+baked)
print('SCREEN_GI_REFERENCE_OK')
