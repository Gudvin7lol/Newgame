"""CPU reference of the P25 angular integral; not a GPU or image test."""
import numpy as np
from math import sin,cos,pi
def primitive(t,g):
    return .5*cos(g)*sin(t)**2+sin(g)*(.5*t-.25*sin(2*t))
def arc(h,g):
    lo=max(0,g-pi*.5);hi=min(h,pi,g+pi*.5)
    return max(primitive(hi,g)-primitive(lo,g),0) if hi>lo else 0
for g in np.linspace(-pi/2,pi/2,41):
    for h in np.linspace(0,pi,21):
        lo=max(0,g-pi*.5);hi=min(h,pi,g+pi*.5)
        if hi<=lo:expected=0
        else:
            t=np.linspace(lo,hi,2001)
            expected=np.trapezoid(np.cos(t-g)*np.sin(t),t)
        assert abs(arc(h,g)-expected)<1e-6
    full=arc(pi,-g)+arc(pi,g)
    assert full>0
    values=[(arc(h,-g)+arc(h,g))/full for h in np.linspace(0,pi,101)]
    assert abs(values[0])<1e-9 and abs(values[-1]-1)<1e-9
    assert min(np.diff(values))>-1e-10
assert abs(arc(pi/4,0)/arc(pi,0)-.5)<1e-9
print("HORIZON_AO_REFERENCE_OK")
