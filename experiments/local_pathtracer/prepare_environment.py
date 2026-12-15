"""CC0 Poly Haven panorama, scene-linear mobile texture."""
from pathlib import Path
import urllib.request,urllib.parse,json,hashlib,struct
import cv2
import numpy as np
ROOT=Path(__file__).resolve().parent/'app/src/main/assets'
ASSET='urban_street_03'
def fetch(url,cap):
    req=urllib.request.Request(url,headers={'User-Agent':'Zamer-Android-Renderer/1.0'})
    with urllib.request.urlopen(req,timeout=60) as f:
        data=f.read(cap+1)
    if len(data)>cap:raise ValueError('Asset exceeds download limit')
    return data
meta=json.loads(fetch('https://api.polyhaven.com/files/'+ASSET,2_000_000))
entry=meta['hdri']['1k']['hdr']
url=entry['url']
assert urllib.parse.urlparse(url).scheme=='https' and urllib.parse.urlparse(url).hostname in ('dl.polyhaven.org','dl.polyhaven.com')
raw=fetch(url,16_000_000)
if entry.get('size') is not None:assert len(raw)==entry['size']
md5=entry.get('md5')
assert md5 and hashlib.md5(raw).hexdigest()==md5.lower(), 'Poly Haven checksum mismatch'
assert raw.startswith((b'#?RADIANCE',b'#?RGBE'))
img=cv2.imdecode(np.frombuffer(raw,np.uint8),cv2.IMREAD_UNCHANGED)
assert img is not None and img.ndim==3 and img.shape[2]==3 and img.dtype==np.float32
rgb=cv2.resize(img[:,:,::-1],(1024,512),interpolation=cv2.INTER_AREA)
assert np.isfinite(rgb).all() and (rgb>=0).all()
# Scanline 0 = north; u=0 faces -Z in both bake and renderer.
v,u=np.mgrid[0:512,0:1024].astype(float)
phi=((u+.5)/1024-.5)*2*np.pi;theta=(v+.5)/512*np.pi
dy=np.cos(theta);dz=np.cos(phi)*np.sin(theta)
weights=np.maximum(-dz,0)*np.sin(theta)*(dy>.03)*(dy<.95)
W=np.array([.2126,.7152,.0722])
mean=(rgb*weights[:,:,None]).sum(axis=(0,1))/weights.sum()
scale=7./max(float(mean@W),1e-6)
rgb=np.clip(rgb*scale,0,64)
day=(rgb*weights[:,:,None]).sum(axis=(0,1))/weights.sum()
assert np.isfinite(day).all() and day.min()>.01 and day.max()<64
assert np.percentile(rgb@W,95)>np.percentile(rgb@W,20)*1.5
rgba=np.ones((512,1024,4),dtype='<f2');rgba[:,:,:3]=rgb
assert np.isfinite(rgba).all()
ROOT.mkdir(parents=True,exist_ok=True)
(ROOT/'environment.rgba16f').write_bytes(rgba.tobytes())
(ROOT/'environment_day.bin').write_bytes(struct.pack('<3f',*day))
(ROOT/'environment_qa.json').write_text(json.dumps({
 'asset':ASSET,'source':'https://polyhaven.com/a/'+ASSET,
 'author':'Andreas Mischok','license':'CC0','url':url,
 'sha256':hashlib.sha256(raw).hexdigest(),'md5':md5,'resolution':[1024,512],
 'exposure_scale':scale,'day_rgb':day.tolist(),'calibration':'cosine-weighted upper outward hemisphere, mean luminance 7 before clipping',
 'peak_clamp':64,'gpu_tested':False},indent=2))
print('HDRI_IMPORT_OK',day.tolist(),flush=True)
