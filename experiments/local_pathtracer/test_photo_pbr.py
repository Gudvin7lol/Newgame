"""P55 mixture PDF, GGX and cache material class reference."""
import numpy as np
rng=np.random.default_rng(55)
def eval_pbr(v,l,a,r,m):
    nv,nl=v[2],l[2]
    h=v+l;h/=np.linalg.norm(h)
    nh=max(h[2],0);vh=max(v@h,1e-6)
    a2=r**4;D=a2/(np.pi*(nh*nh*(a2-1)+1)**2)
    vis=.5/(nl*np.sqrt(nv*nv*(1-a2)+a2)+nv*np.sqrt(nl*nl*(1-a2)+a2))
    f0=.04*(1-m)+a*m
    F=f0+(1-f0)*(1-vh)**5
    ps=np.clip(f0@np.array([.2126,.7152,.0722])+.12,.15,.85)
    pdf=(1-ps)*nl/np.pi+ps*D*nh/(4*vh)
    return (1-F)*a*(1-m)/np.pi+D*vis*F,pdf
for _ in range(2000):
    v,l=rng.normal(size=(2,3))
    v[2]=abs(v[2])+.01;l[2]=abs(l[2])+.01
    v/=np.linalg.norm(v);l/=np.linalg.norm(l)
    a=rng.uniform(.02,.85,3);r=rng.uniform(.32,.88);m=rng.choice([0,.85])
    f,p=eval_pbr(v,l,a,r,m)
    other,_=eval_pbr(l,v,a,r,m)
    assert np.allclose(f,other,rtol=1e-6)
    assert np.all(f>=0) and p>0
    assert np.isfinite(f*l[2]/p).all()
# Integrate the NDF over the hemisphere: D(h)*NoH has unit integral.
for r in [.32,.42,.55,.88]:
    c=(np.arange(200000)+.5)/200000
    a2=r**4;D=a2/(np.pi*(c*c*(a2-1)+1)**2)
    assert abs(np.mean(D*c)*2*np.pi-1)<1e-4
for code in [222,333,555,666,777,888]:
    assert int(np.float16(code%10))==code%10
print('PHOTO_PBR_REFERENCE_OK')
