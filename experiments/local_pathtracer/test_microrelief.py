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
