"""P29: import actual CC0 linen/veneer material maps.
Pack tangent normal XY, relative linear luminance, roughness in RGBA8.
The catalog's material color is intentionally retained (tinted scan).
"""
from pathlib import Path
from io import BytesIO
import hashlib,json,urllib.request,urllib.parse,time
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
def read_map(asset,channel,report):
    # Same official 1K JPG endpoints as furniture_library/prepare_materials_v20.py.
    # Do not assume API dictionary keys match filename suffixes.
    url=f'https://dl.polyhaven.org/file/ph-assets/Textures/jpg/1k/{asset}/{asset}_{channel}_1k.jpg'
    for attempt in range(3):
        try:
            raw=fetch(url,16_000_000)
            with Image.open(BytesIO(raw)) as im:
                im.verify()
            break
        except (OSError,ValueError) as exc:
            print('SCAN_RETRY',asset,channel,attempt,str(exc),flush=True)
            if attempt==2:raise
            time.sleep(1.5)
    assert len(raw)>1024 and raw[:2]==b'\xff\xd8'
    report[channel]={'url':url,'sha256':hashlib.sha256(raw).hexdigest(),
                     'integrity':'JPEG decode and local SHA256; no upstream checksum verified'}
    with Image.open(BytesIO(raw)) as im:
        im=im.convert('RGB').resize((N,N),Image.Resampling.LANCZOS)
        # GL v=0 corresponds to the bottom row; preserve OpenGL normal Y.
        pixels=np.asarray(im,dtype=np.float32)[::-1].copy()/255.
    return pixels
report=[]
for name,asset in [('fabric','rough_linen'),('wood','oak_veneer_01'),('plaster','beige_wall_001')]:
    maps={}
    diff=read_map(asset,'diff',maps)
    nor=read_map(asset,'nor_gl',maps)*2.-1.
    rough=read_map(asset,'rough',maps)[:,:,0]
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
# Reuse the scanned wood and retain the physically scaled board/seam geometry.
# Plaster is toned down to suit a clean indoor wall; rug stays procedural.
room=np.frombuffer((ROOT/'room_finishes.rgba').read_bytes(),dtype=np.uint8).reshape(3,512,512,4).copy()
for index,name in [(0,'wood'),(1,'plaster')]:
    raw=np.frombuffer((ROOT/f'{name}_scan.rgba').read_bytes(),dtype=np.uint8).reshape(N,N,4)
    if name=='wood':
        # Source grain is vertical (V); room UV x is along plank length.
        raw=raw.transpose(1,0,2).copy()
        raw[:,:,:2]=raw[:,:,[1,0]]
    # Resize independently: no gamma or alpha premultiplication of packed data.
    resized=np.stack([np.asarray(Image.fromarray(raw[:,:,i]).resize((512,512),Image.Resampling.BOX)) for i in range(4)],axis=-1).astype(float)/255.
    if name=='plaster':
        resized[:,:,:2]=.5+(resized[:,:,:2]-.5)*.24
        resized[:,:,2]=.5+(resized[:,:,2]-.5)*.25
        resized[:,:,3]=np.clip(.85+(resized[:,:,3]-.85)*.35,.72,.98)
    else:
        resized[:,:,:2]=.5+(resized[:,:,:2]-.5)*.65
        resized[:,:,3]=np.clip(resized[:,:,3],.38,.85)
    room[index]=np.rint(np.clip(resized,0,1)*255).astype(np.uint8)
assert room.shape==(3,512,512,4)
assert not np.array_equal(room[0],room[1])
(ROOT/'room_scan.rgba').write_bytes(room.tobytes())
assert (ROOT/'room_scan.rgba').stat().st_size==3*512*512*4
# Plaster staging image is not needed in the APK.
(ROOT/'plaster_scan.rgba').unlink()
(ROOT/'furniture_scan_qa.json').write_text(json.dumps(report,indent=2))
