"""P46 analytic slope and footprint fade reference."""
import math
import numpy as np
def smooth(a,b,x):
    t=np.clip((x-a)/(b-a),0,1);return t*t*(3-2*t)
def gradient(uv,dx,dy,freq,h,phase):
    k=np.array(freq)*2*math.pi
    w=max(abs(np.dot(dx,k)),abs(np.dot(dy,k)))
    return h*k*np.cos(np.dot(uv,k)+phase)*(1-smooth(.7,math.pi,w))
f=[3.1,310.]
g=gradient([0,0],[0,0],[0,0],f,.000022,0)
assert np.allclose(g,np.array(f)*2*math.pi*.000022)
assert np.allclose(gradient([0,0],[.01,0],[0,.01],f,.000022,0),0)
for rough in [.08,.3,.8,1.]:
    for variance in np.linspace(0,.015,8):
        out=np.clip(np.sqrt(rough**2+variance),.08,1)
        assert rough<=out<=1
print('MICRO_RELIEF_OK')

# P68: medium-scale structure survives a larger footprint than fine fibres.
for fine,medium in [([920.,0.],[360.,0.]),([3.1,310.],[1.7,105.]),([137.,93.],[43.,29.])]:
    def fade(freq,footprint):
        k=2*math.pi*np.array(freq)
        return 1-smooth(.7,math.pi,max(abs(k))*footprint)
    footprint=0.5/max(abs(np.array(fine)))
    assert fade(fine,footprint)<1e-10
    assert fade(medium,footprint)>0
    assert fade(medium,.05)==0
rng=np.random.default_rng(68)
for _ in range(500):
    slope=rng.uniform(-1,1,2)
    s2=slope@slope
    if s2>.16:slope*=.4/math.sqrt(s2)
    assert slope@slope<=.16+1e-12
    rough=rng.uniform(.08,1)
    variance=smooth(.0012,.012,rng.uniform(0,.02))*.004
    assert rough<=np.clip(math.sqrt(rough**2+variance),.08,1)<=1
print('P68_MEDIUM_RELIEF_REFERENCE_OK')

# P82: dropping the phase noise is exact when both waves are fully faded.
pairs=[([920.,0.],[0.,780.]),([3.1,310.],[8.7,580.]),([137.,93.],[-261.,177.]),
       ([360.,0.],[0.,300.]),([1.7,105.],[3.4,167.]),([43.,29.],[-73.,51.])]
skipped=0
for f1,f2 in pairs:
    for _ in range(500):
        uv=rng.uniform(-2,2,2)
        dx,dy=rng.uniform(-.03,.03,(2,2))
        phase=rng.uniform(-5,5)
        def resolved(freq):
            k=np.array(freq)*2*math.pi
            return max(abs(dx@k),abs(dy@k))<math.pi
        use=resolved(f1) or resolved(f2)
        newphase=phase if use else 0.
        skipped+=not use
        old=gradient(uv,dx,dy,f1,.00004,phase)+gradient(uv,dx,dy,f2,.00002,phase*.63)
        new=gradient(uv,dx,dy,f1,.00004,newphase)+gradient(uv,dx,dy,f2,.00002,newphase*.63)
        assert np.allclose(old,new,atol=1e-12)
assert skipped>0
print('P82_PHASE_SKIP_REFERENCE_OK')
