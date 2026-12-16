"""P51 shared reflection projection, lossy glazing and shadow radius."""
import numpy as np
rng=np.random.default_rng(51)
lo=np.array([-2.5,0.,-2.]);hi=np.array([2.5,2.7,2.])
def project(p,r):
    o=np.clip(p,lo+.001,hi-.001)
    safe=np.where(r>=0,1.,-1.)*np.maximum(abs(r),.00001)
    wall=np.where(r>=0,hi,lo)
    t=np.min((wall-o)/safe)
    return np.clip(o+r*max(t,.001),lo,hi)
for _ in range(1000):
    p=rng.uniform(lo-.06,hi+.06)
    r=rng.normal(size=3);r/=np.linalg.norm(r)
    q=project(p,r)
    assert np.all(q>=lo) and np.all(q<=hi)
    assert np.min(np.minimum(q-lo,hi-q))<.0011
    d=rng.random((2,3));lamp=rng.random((2,3));w=rng.random();s=rng.random()
    assert np.allclose((1-w)*(s*d[0]+lamp[0])+w*(s*d[1]+lamp[1]),s*((1-w)*d[0]+w*d[1])+(1-w)*lamp[0]+w*lamp[1])
for c in np.linspace(.001,1,1000):
    eta=1.52;ct=np.sqrt(1-(1-c*c)/eta**2)
    F=.5*(((c-eta*ct)/(c+eta*ct))**2+((eta*c-ct)/(eta*c+ct))**2)
    A=np.exp(-np.array([3.,.8,1.5])*.004/ct)
    T=(1-F)**2*A/(1-F*F*A*A)
    R=F+(1-F)**2*F*A*A/(1-F*F*A*A)
    for i in range(2):
        assert np.all(R>=0) and np.all(T>=0) and np.all(R+T<=1+1e-10)
        gap=1-R*R
        R,T=R+T*T*R/gap,T*T/gap
def radius(z,blocker):
    return np.clip(np.array([.4,.3])*max(z-blocker,0)/max(blocker,.08)/(6*z)*1024,1.5,32)
assert np.all(radius(2,1)>=radius(2,1.8))
assert np.all(radius(2,2)==1.5)
print('P51_REFLECTION_REFERENCE_OK')

# P86: sparse probe blending remains continuous and energy-normalized.
def p86smooth(a,b,x):
    t=np.clip((x-a)/(b-a),0.,1.)
    return t*t*(3.-2.*t)
def p86blend(x,rough):
    broad=p86smooth(.55,.80,rough)
    return (1-broad)*x+broad*p86smooth(.30,.70,x)
x=np.linspace(0,1,10001)
for rough in np.linspace(0,1,21):
    w=p86blend(x,rough)
    assert np.all((w>=0)&(w<=1))
    assert np.all(np.diff(w)>=-1e-12)
    assert np.max(np.diff(w))<.0004
    assert w[0]==0 and w[-1]==1
    assert np.allclose(p86blend(1-x,rough),1-w)
    assert np.allclose((1-w)*3+w*3,3)
assert np.allclose(p86blend(x,.55),x)
assert p86blend(.25,.8)==0 and p86blend(.75,.8)==1
print('P86_REFLECTION_BLEND_REFERENCE_OK')
