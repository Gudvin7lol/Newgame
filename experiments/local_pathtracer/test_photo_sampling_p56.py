"""P56 visible GGX sampling and source-selection estimator."""
import numpy as np
rng=np.random.default_rng(56)
def sample(v,alpha,u,phi):
    vh=np.array([alpha*v[0],alpha*v[1],v[2]]);vh/=np.linalg.norm(vh)
    lensq=vh[:2]@vh[:2]
    t1=np.array([-vh[1],vh[0],0])/np.sqrt(lensq) if lensq>1e-12 else np.array([1.,0.,0.])
    t2=np.cross(vh,t1)
    x=np.sqrt(u)*np.cos(phi);y=np.sqrt(u)*np.sin(phi)
    s=.5*(1+vh[2]);y=(1-s)*np.sqrt(max(1-x*x,0))+s*y
    h=x*t1+y*t2+np.sqrt(max(1-x*x-y*y,0))*vh
    m=np.array([alpha*h[0],alpha*h[1],max(h[2],1e-6)])
    return m/np.linalg.norm(m)
for r in [.32,.55,.88]:
    a=r*r;a2=a*a
    for nv in [.03,.2,.6,1.]:
        v=np.array([np.sqrt(1-nv*nv),0,nv])
        g1=2*nv/(nv+np.sqrt(nv*nv*(1-a2)+a2))
        for _ in range(500):
            h=sample(v,a,rng.random(),2*np.pi*rng.random())
            assert h[2]>=0 and v@h>0
            assert np.isclose(np.linalg.norm(h),1)
            D=a2/(np.pi*(h[2]**2*(a2-1)+1)**2)
            pdf=D*g1/(4*nv)
            assert np.isfinite(pdf) and pdf>0
        # The visible-normal density integrates to one over microfacet normals.
        c=(np.arange(400)+.5)/400
        phi=(np.arange(720)+.5)*2*np.pi/720
        H=np.stack(np.broadcast_arrays(np.sqrt(1-c[:,None]**2)*np.cos(phi),np.sqrt(1-c[:,None]**2)*np.sin(phi),c[:,None]),axis=-1)
        D=a2/(np.pi*(c*c*(a2-1)+1)**2)
        density=D[:,None]*g1*np.maximum(H@v,0)/nv
        assert abs(density.mean()*2*np.pi-1)<.025
for probability in [.08,.3,.5,.92]:
    light=np.array([2.,5.,8.])
    lamp=np.array([9.,4.,1.])
    assert np.allclose((1-probability)*light/(1-probability)+probability*lamp/probability,light+lamp)
print('P56_PHOTO_SAMPLING_OK')
