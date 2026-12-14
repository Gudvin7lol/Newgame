"""Seamless, original procedural material maps for mobile realtime PBR.
RGBA8: tangent-space normal X/Y, linear albedo variation, roughness.
No third-party assets. The texture covers a repeating world-space patch.
"""
from pathlib import Path
import numpy as np

N=1024
OUT=Path(__file__).resolve().parent/'app/src/main/assets'
OUT.mkdir(parents=True,exist_ok=True)
rng=np.random.default_rng(42)
y,x=np.mgrid[0:N,0:N].astype(np.float32)/N
tau=2*np.pi

def periodic_noise(kx,ky):
    # Fourier filtering creates a continuous periodic field without edge seams.
    f=np.fft.fft2(rng.standard_normal((N,N)))
    fx=np.fft.fftfreq(N)*N
    fy=fx[:,None]
    f*=np.exp(-.5*((fx/kx)**2+(fy/ky)**2))
    v=np.fft.ifft2(f).real
    return np.clip(v/max(v.std(),1e-8),-3,3).astype(np.float32)

def save(name,height,tone,rough,strength):
    dx=(np.roll(height,-1,axis=1)-np.roll(height,1,axis=1))*.5
    dy=(np.roll(height,-1,axis=0)-np.roll(height,1,axis=0))*.5
    nx=-dx*strength;ny=-dy*strength
    norm=np.sqrt(1+nx*nx+ny*ny)
    channels=np.stack([nx/norm*.5+.5,ny/norm*.5+.5,tone,rough],axis=-1)
    assert channels.shape==(N,N,4) and np.isfinite(channels).all()
    rgba=np.round(np.clip(channels,0,1)*255).astype(np.uint8)
    assert all(rgba[:,:,i].std()>1 for i in range(4)),name
    path=OUT/(name+'.rgba')
    path.write_bytes(rgba.tobytes())
    assert path.stat().st_size==N*N*4
    print(name,rgba.shape,'channel std',rgba.std(axis=(0,1)).round(2))

slub=periodic_noise(14,18)
micro=periodic_noise(180,180)
warp=np.cos(tau*128*x+.45*slub)
weft=np.cos(tau*128*y+.35*slub)
over=np.cos(tau*64*x)*np.cos(tau*64*y)
weave=.5*(warp+weft)+.20*over
fabric_h=.38*weave+.035*micro+.08*slub
save('fabric_pbr',fabric_h,.5+.13*weave+.055*slub,.88+.035*micro+.025*slub,1.3)

broad=periodic_noise(5,38)
fine=periodic_noise(7,160)
knots=periodic_noise(3,5)
phase=tau*58*y+4*broad+2*knots
grain=np.sin(phase)
pores=np.maximum(0,np.sin(phase*2+.6*fine))**7
wood_h=.25*grain-.15*pores+.05*fine
save('wood_pbr',wood_h,.5+.15*grain+.075*broad-.10*pores,.72+.045*grain+.035*fine,1.65)
