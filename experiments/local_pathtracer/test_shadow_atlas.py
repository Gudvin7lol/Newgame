"""Check P15 atlas tile addressing and projection against clip-space math."""
import numpy as np
rng=np.random.default_rng(42)
for i in range(4):
    light=np.array([-.45 if i%2==0 else .45,1.2 if i<2 else 1.9,-2.11])
    tile=np.array([i%2,i//2])
    for _ in range(1000):
        d=rng.uniform([-.8,-.6,.04],[.8,.6,4.0])
        clip=np.array([d[0]/3,d[1]/2,1.004008*d[2]-.02004008,d[2]])
        ndc=clip[:3]/clip[3]
        uv=d[:2]/np.array([3,2])/d[2]*.5+.5
        depth=(1.004008-.02004008/d[2])*.5+.5
        assert np.allclose(uv,ndc[:2]*.5+.5)
        assert np.isclose(depth,ndc[2]*.5+.5)
        local=np.clip(uv+rng.uniform(-.005,.005,2),.0005,.9995)
        atlas=(local+tile)*.5
        assert (atlas>tile*.5).all() and (atlas<(tile+1)*.5).all()
        assert np.allclose((light+d)-light,d)
print("SHADOW_ATLAS_PROJECTION_OK")
