"""CPU reference checks for P20's display transform; shader compilation is separate."""
import numpy as np
W=np.array([.2126,.7152,.0722])
def camera(rgb,exposure=1):
    x=np.maximum(np.asarray(rgb)*exposure,0)
    l=x@W
    m=np.clip(l*(2.51*l+.03)/(l*(2.43*l+.59)+.14),0,1)
    h=x*m[...,None]/np.maximum(l[...,None],1e-6)
    hi=h.max(axis=-1)
    s=np.where(hi>1,np.clip((1-m)/np.maximum(hi-m,1e-6),0,1),1)
    v=np.clip(m[...,None]+(h-m[...,None])*s[...,None],0,1)
    return np.where(v>.0031308,1.055*v**(1/2.4)-.055,12.92*v)
gray=np.geomspace(.0001,1000,1000)[:,None]*np.ones((1,3))
out=camera(gray)
assert np.isfinite(out).all() and (out>=0).all() and (out<=1.00001).all()
assert np.diff(out[:,0]).min()>-1e-10
assert np.max(np.ptp(out,axis=-1))<1e-7
rng=np.random.default_rng(20)
colors=rng.uniform(0,100,(10000,3))
for e in (.5,1,2):
    out=camera(colors,e)
    assert np.isfinite(out).all() and (out>=0).all() and (out<=1.00001).all()
assert np.all(camera([.18]*3,.5)<camera([.18]*3,1))
assert np.all(camera([.18]*3,1)<camera([.18]*3,2))
# Bright subpixel highlights must retain energy before tone mapping.
assert camera([2.05]*3)[0]>(camera([.1]*3)[0]+camera([4.]*3)[0])/2
print("HDR_DISPLAY_REFERENCE_OK")
