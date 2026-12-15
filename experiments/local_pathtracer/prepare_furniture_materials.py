"""P29: import actual CC0 linen/veneer material maps.
Pack tangent normal XY, relative linear luminance, roughness in RGBA8.
The catalog's material color is intentionally retained (tinted scan).
"""
from pathlib import Path
from io import BytesIO
import hashlib,json,urllib.request,urllib.parse
import numpy as np
from PIL import Image
ROOT=Path(__file__).resolve().parent/'app/src/main/assets'
N=1024
def fetch(url,cap):
    req=urllib.request.Request(url,headers={'User-Agent':'Zamer-Android-Renderer/1.0'})
    with urllib.request.urlopen(req,timeout=60) as f:
        data=f.read(cap+1)
    if len(data)>cap:raise ValueError('Asset exceeds download limit')
    return data
def read_map(meta,channel,report):
    choices=meta[channel]['1k']
    ext=next(e for e in ('png','jpg') if e in choices)
    entry=choices[ext];url=entry['url']
    assert urllib.parse.urlparse(url).scheme=='https' and urllib.parse.urlparse(url).hostname in ('dl.polyhaven.org','dl.polyhaven.com')
    raw=fetch(url,16_000_000)
    if entry.get('size') is not None:assert len(raw)==entry['size']
    assert entry.get('md5') and hashlib.md5(raw).hexdigest()==entry['md5'].lower()
    report[channel]={'url':url,'sha256':hashlib.sha256(raw).hexdigest(),'md5':entry['md5']}
    with Image.open(BytesIO(raw)) as im:
        im=im.convert('RGB').resize((N,N),Image.Resampling.LANCZOS)
        # GL v=0 corresponds to the bottom row; preserve OpenGL normal Y.
        pixels=np.asarray(im,dtype=np.float32)[::-1].copy()/255.
    return pixels
report=[]
for name,asset in [('fabric','rough_linen'),('wood','oak_veneer_01')]:
    meta=json.loads(fetch('https://api.polyhaven.com/files/'+asset,2_000_000))
    maps={}
    diff=read_map(meta,'diff',maps)
    nor=read_map(meta,'nor_gl',maps)*2.-1.
    rough=read_map(meta,'rough',maps)[:,:,0]
    linear=np.where(diff<=.04045,diff/12.92,((diff+.055)/1.055)**2.4)
    lum=linear@np.array([.2126,.7152,.0722],dtype=np.float32)
    median=float(np.median(lum))
    assert median>.001
    ratio=np.clip(lum/median,.5,1.5)
    normal=nor/np.maximum(np.linalg.norm(nor,axis=-1,keepdims=True),1e-6)
    assert np.percentile(normal[:,:,2],1)>0
    packed=np.stack([normal[:,:,0]*.5+.5,normal[:,:,1]*.5+.5,ratio-.5,rough],axis=-1)
    assert np.isfinite(packed).all()
    data=np.rint(np.clip(packed,0,1)*255).astype(np.uint8)
    assert (data.std(axis=(0,1))[:3]>.3).all()
    assert data.shape==(N,N,4)
    path=ROOT/f'{name}_scan.rgba'
    path.write_bytes(data.tobytes())
    assert path.stat().st_size==N*N*4
    report.append({'material':name,'asset':asset,'source':'https://polyhaven.com/a/'+asset,'license':'CC0','maps':maps,'resolution':[N,N],'median_linear_luma':median,'channel_std':data.std(axis=(0,1)).tolist(),'color_policy':'catalog tint multiplied by relative scanned luminance; source chroma not retained'})
    print('FURNITURE_SCAN_OK',name,report[-1]['channel_std'],flush=True)
(ROOT/'furniture_scan_qa.json').write_text(json.dumps(report,indent=2))
