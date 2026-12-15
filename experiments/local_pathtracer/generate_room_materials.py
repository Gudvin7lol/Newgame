"""P21: original periodic room finish textures, in physical metre units.
Three 512x512 layers: oak, plaster, woven rug.
RGBA8 = signed tangent normal XY, linear albedo variation, roughness.
The renderer adds board seams and rug binding analytically in world space.
"""
from pathlib import Path
import numpy as np
N=512
OUT=Path(__file__).resolve().parent/'app/src/main/assets'
rng=np.random.default_rng(20261221)
y,x=np.mgrid[0:N,0:N].astype(np.float32)/N
fx=np.fft.fftfreq(N)*N
fy=fx[:,None]
TAU=2*np.pi
def field(kx,ky):
    f=np.fft.fft2(rng.standard_normal((N,N)))
    f*=np.exp(-.5*((fx/kx)**2+(fy/ky)**2))
    z=np.fft.ifft2(f).real
    return np.clip(z/max(z.std(),1e-10),-3,3).astype(np.float32)
def pack(name,h,tone,rough,sx,sy):
    # Height in metres and physical tile extent in metres.
    dx=(np.roll(h,-1,axis=1)-np.roll(h,1,axis=1))*(N/(2*sx))
    dy=(np.roll(h,-1,axis=0)-np.roll(h,1,axis=0))*(N/(2*sy))
    norm=np.sqrt(1+dx*dx+dy*dy)
    data=np.stack([.5-.5*dx/norm,.5-.5*dy/norm,tone,rough],axis=-1)
    assert data.shape==(N,N,4) and np.isfinite(data).all()
    data=np.rint(np.clip(data,0,1)*255).astype(np.uint8)
    assert (data.std(axis=(0,1))>.5).all(),(name,data.std(axis=(0,1)))
    uv=data[:,:,:2].astype(float)/255*2-1
    assert (np.sum(uv*uv,axis=-1)<1.02).all()
    print('ROOM_FINISH_OK',name,data.std(axis=(0,1)).round(2),flush=True)
    return data

# Longitudinal wood pores, irregular growth rings, fine medullary rays.
slow=field(3,12)
grain=field(5,70)
fine=field(12,180)
phase=TAU*34*y+3*slow
ring=np.sin(phase)
pores=np.maximum(0,grain-.35)**1.4
pores=np.clip(pores,0,2)
rays=np.maximum(0,field(95,4)-.9)
oak=pack('oak',
    .00012*ring-.00009*pores+.000025*fine,
    .52+.085*ring-.045*pores+.035*slow+.018*rays,
    .48+.035*ring+.028*grain+.015*fine,.60,.19)

# Trowelled plaster: low-amplitude broad mottling and mineral microtexture.
cloud=field(4,5)
aggregate=field(85,85)
micro=field(170,170)
plaster=pack('plaster',
    .00019*cloud+.00007*aggregate+.000018*micro,
    .51+.045*cloud+.025*aggregate+.012*micro,
    .84+.024*cloud+.025*aggregate,.45,.45)

# Short woven pile. Small yarn groups, irregular fiber density and cross weave.
slub=field(12,15)
fiber=field(125,155)
warp=np.cos(TAU*64*x+.35*slub)
weft=np.cos(TAU*64*y+.35*slub)
cross=np.cos(TAU*32*x)*np.cos(TAU*32*y)
pile=.5*(warp+weft)+.24*cross
rug=pack('rug',
    .00017*pile+.00007*fiber+.00009*slub,
    .50+.07*pile+.045*slub+.035*fiber,
    .91+.02*slub+.022*fiber,.24,.24)
data=np.stack([oak,plaster,rug])
OUT.mkdir(parents=True,exist_ok=True)
path=OUT/'room_finishes.rgba'
path.write_bytes(data.tobytes())
assert path.stat().st_size==3*N*N*4
