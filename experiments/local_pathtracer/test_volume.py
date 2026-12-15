"""P32 reference checks for single scattering and Beer-Lambert extinction."""
import math
def integrate(length,sigma,steps,incident):
    dt=length/steps
    step=math.exp(-sigma*dt)
    T=1.;L=0.
    for _ in range(steps):
        L+=T*.9*sigma*incident*(1-step)/sigma
        T*=step
    return L,T
for length in (0,.1,1,5):
    for sigma in (.013,.035):
        for steps in (8,16):
            l,t=integrate(length,sigma,steps,2.)
            assert abs(t-math.exp(-sigma*length))<1e-12
            assert abs(l-1.8*(1-t))<1e-12
assert integrate(4,.035,16,2)[0]>integrate(4,.013,8,2)[0]
assert integrate(4,.035,16,0)[0]==0
def phase(mu):
    g=.42
    return (1-g*g)/(4*math.pi*(1+g*g-2*g*mu)**1.5)
assert phase(1)>phase(0)>phase(-1)>0
assert abs(sum(phase(-1+(i+.5)*2/10000) for i in range(10000))*4*math.pi/10000-1)<1e-6
print('VOLUME_REFERENCE_OK')
