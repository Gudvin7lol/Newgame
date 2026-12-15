"""CPU reference checks for the adaptive accumulator used by trace.frag.
These do not replace mobile GPU testing.
"""
import numpy as np

def render(samples, adaptive, batch):
    mean=np.zeros(3,np.float16)
    moment=np.float16(0)
    used=0
    for start in range(0,len(samples),batch):
        if adaptive and moment<0: break
        v=samples[start:start+batch]
        n=len(v); total=start+n
        mean=(mean.astype(np.float32)+(v.sum(axis=0)-mean.astype(np.float32)*n)/total).astype(np.float16)
        l=v @ np.array([.2126,.7152,.0722])
        moment=np.float16(float(moment)+(np.sum(l*l)-float(moment)*n)/total) if adaptive else np.float16(1)
        used=total
        if adaptive:
            lum=float(mean.astype(np.float32) @ np.array([.2126,.7152,.0722]))
            variance=max(float(moment)-lum*lum,.002*max(float(moment),lum*lum)+.00002)
            error=1.96*np.sqrt(variance/max(total-1,1))
            minimum=128 if lum<.025 else 64
            if total>=minimum and total%32==0 and error<max(.0025,.045*lum):
                moment=np.float16(-total)
    return mean.astype(np.float32),used

rng=np.random.default_rng(42)
for batch in (2,4):
    for level in (.01,.4):
        flat=np.full((512,3),level,np.float32)
        a,n=render(flat,True,batch)
        assert n==(128 if level<.025 else 64),(level,n)
        assert np.max(abs(a-level))<.001
    noisy=np.tile(np.array([[0.,0.,0.],[1.,1.,1.]],np.float32),(256,1))
    a,n=render(noisy,True,batch)
    assert n==512,(batch,n)
    assert np.max(abs(a-.5))<.003
    random=rng.uniform(0,1,(512,3)).astype(np.float32)
    a,n=render(random,False,batch)
    assert n==512
    assert np.max(abs(a-random.mean(axis=0)))<.005
print("Adaptive reference checks passed: minimum spp, dark guard, noisy retention, weighted batches.")
