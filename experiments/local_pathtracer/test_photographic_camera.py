"""P48 neutral display transform and robust weighted log metering."""
import numpy as np
W=np.array([.2126,.7152,.0722])
def curve(l):
    l=np.maximum(l,0)
    t=np.clip(l/.08,0,1)
    d=np.maximum(l-.5,0)
    return np.where(l<.08,l*(.65+.35*t*t*(3-2*t)),np.where(l<=.5,l,.5+.5*d/(d+.5)))
def display(x):
    l=x@W;m=curve(l)
    hue=x*m[...,None]/np.maximum(l[...,None],1e-7)
    hi=hue.max(axis=-1)
    sat=np.where(hi>1,np.clip((1-m)/np.maximum(hi-m,1e-6),0,1),1)
    return np.clip(m[...,None]+(hue-m[...,None])*sat[...,None],0,1)
l=np.r_[0,np.geomspace(.00001,1000,10000)]
m=curve(l)
assert np.all(np.diff(m)>=0) and m.min()==0 and m.max()<1
assert abs(curve(.18)-.18)<1e-12
assert abs(curve(.5)-.5)<1e-12
for k in (.08,.5):
    eps=1e-6
    assert abs((curve(k+eps)-curve(k-eps))/(2*eps)-1)<1e-4
gray=np.tile(l[:,None],(1,3))
assert np.allclose(display(gray),np.tile(m[:,None],(1,3)))
rng=np.random.default_rng(48)
rgb=rng.uniform(0,100,(10000,3))
d=display(rgb)
assert np.isfinite(d).all() and (d>=0).all() and (d<=1).all()
assert np.allclose(d@W,curve(rgb@W),atol=1e-6)
def meter(l,w,trim):
    v=np.log2(np.clip(l,.003,32))
    if not trim:return np.clip(.24/2**np.average(v,weights=w),.25,4)
    bins=np.clip(np.floor((v+9)*24/14).astype(int),0,23)
    weights=np.bincount(bins,weights=w,minlength=24)
    logs=np.bincount(bins,weights=w*v,minlength=24)
    end=np.cumsum(weights);start=end-weights
    keep=np.maximum(0,np.minimum(end,.85*sum(w))-np.maximum(start,.10*sum(w)))
    mean=np.sum(keep*logs/np.maximum(weights,1e-6))/sum(keep)
    return np.clip(.25/2**mean,.25,4)
room=np.full(100,.20);with_window=room.copy();with_window[:10]=20
assert abs(meter(room,np.ones(100),True)-meter(with_window,np.ones(100),True))<1e-9
assert meter(with_window,np.ones(100),False)<meter(room,np.ones(100),False)
assert np.isclose(meter(np.full(96,.25),np.ones(96),True),1)
print('PHOTOGRAPHIC_CAMERA_OK')

# P71: soft gamut compression preserves luminance and chromatic direction.
def soft_display(x):
    l=x@W;m=curve(l)
    hue=x*m[...,None]/np.maximum(l[...,None],1e-7)
    excursion=np.maximum(hue.max(axis=-1)-m,0)
    headroom=np.maximum(1-m,0);knee=.8*headroom;tail=headroom-knee
    excess=np.maximum(excursion-knee,0)
    compressed=knee+tail*excess/np.maximum(tail+excess,1e-7)
    sat=np.where(excursion>knee,np.clip(compressed/np.maximum(excursion,1e-7),0,1),1)
    return np.clip(m[...,None]+(hue-m[...,None])*sat[...,None],0,1)
d=soft_display(rgb)
assert np.all(np.isfinite(d)) and np.all((d>=0)&(d<=1))
assert np.allclose(d@W,curve(rgb@W),atol=1e-6)
assert np.allclose(soft_display(gray),np.tile(m[:,None],(1,3)))
assert np.allclose(soft_display(np.array([[.2,.15,.1]])),[[.2,.15,.1]])
def adapt_p71(old,target,dt):
    change=np.log2(target/old)
    t=np.clip((abs(change)-.025)/.095,0,1)
    a=(1-np.exp(-dt/(.35 if target<old else 1.1)))*t*t*(3-2*t)
    return old*2**(a*change)
assert adapt_p71(1,2**.02,1/60)==1
assert 1<adapt_p71(1,2**.08,1/60)<2**.08
assert .25<adapt_p71(1,.25,1/60)<1
assert 1<adapt_p71(1,4,1/60)<4
print('P71_GAMUT_EXPOSURE_REFERENCE_OK')
