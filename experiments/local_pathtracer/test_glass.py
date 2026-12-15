"""P33 dielectric Fresnel and energy conservation reference."""
import math
def fresnel(c,n=1.52):
    ct=math.sqrt(max(1-(1-c*c)/(n*n),0))
    rs=(c-n*ct)/(c+n*ct)
    rp=(n*c-ct)/(n*c+ct)
    return (rs*rs+rp*rp)/2
def pane(c,count):
    f=fresnel(c)
    r=2*f/(1+f)
    if count==2:r=2*r/(1+r)
    return r
assert abs(fresnel(1)-((1-1.52)/(1+1.52))**2)<1e-12
assert .07<pane(1,1)<.09 and .14<pane(1,2)<.16
assert pane(0,1)==1 and pane(0,2)==1
for i in range(101):
    c=i/100
    for count in (1,2):
        r=pane(c,count)
        ct=math.sqrt(1-(1-c*c)/1.52**2)
        t=(1-r)*math.exp(-3*.004*count/ct)
        assert 0<=t<=1 and 0<=r<=1 and t+r<=1+1e-12
print('GLASS_REFERENCE_OK')
