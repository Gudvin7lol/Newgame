"""P38: offline ASTC 4x4 LDR for packed linear RGBA material textures.

ZAC1: six little-endian uint32: magic, width, height, layers, mip count, block size.
Payload is level-major, then array-layer-major. No alpha premultiplication,
gamma conversion or runtime mip generation. Original RGBA8 retained.
"""
from pathlib import Path
import tempfile,subprocess,struct,json
import numpy as np
from PIL import Image
ROOT=Path(__file__).resolve().parent/'app/src/main/assets'
SPECS=[('fabric_pbr.rgba',1024,1),('wood_pbr.rgba',1024,1),
       ('fabric_scan.rgba',1024,1),('wood_scan.rgba',1024,1),
       ('room_finishes.rgba',512,3),('room_scan.rgba',512,3)]
def block_bytes(n):return ((n+3)//4)**2*16
def command(*args):
    subprocess.run(['astcenc',*map(str,args)],check=True,stdout=subprocess.DEVNULL,timeout=180)
def encode(source,n,folder,qa):
    inp=folder/'input.png';out=folder/'output.astc';decoded=folder/'decoded.png'
    Image.fromarray(source,'RGBA').save(inp)
    command('-cl',inp,out,'4x4','-medium','-j','2')
    raw=out.read_bytes()
    assert raw[:4]==bytes.fromhex('13aba15c') and raw[4:7]==bytes((4,4,1))
    dims=[int.from_bytes(raw[i:i+3],'little') for i in (7,10,13)]
    assert dims==[n,n,1] and len(raw)==16+block_bytes(n)
    if qa:
        command('-dl',out,decoded)
        with Image.open(decoded) as im:
            restored=np.asarray(im.convert('RGBA'),dtype=np.float32)
        assert restored.shape==source.shape
        rmse=np.sqrt(np.mean((restored-source.astype(np.float32))**2,axis=(0,1)))
        # Guard against channel swaps, flipped scanlines and excessive error.
        assert (rmse<20).all(),rmse.tolist()
        return raw[16:],rmse.tolist()
    return raw[16:],None
def downsample(source,n):
    # Packed channels are independent scalar data, not RGBA color/opacity.
    return np.stack([np.asarray(Image.fromarray(source[:,:,i]).resize((n,n),Image.Resampling.BOX)) for i in range(4)],axis=-1)
report=[]
with tempfile.TemporaryDirectory() as tmp:
    folder=Path(tmp)
    for name,n,layers in SPECS:
        src=np.frombuffer((ROOT/name).read_bytes(),dtype=np.uint8).reshape(layers,n,n,4)
        levels=n.bit_length()
        data=bytearray(struct.pack('<6I',0x3143415a,n,n,layers,levels,4))
        raw_bytes=0;qa=[]
        for level in range(levels):
            d=max(1,n>>level)
            raw_bytes+=d*d*4*layers
            for layer in range(layers):
                image=src[layer] if level==0 else downsample(src[layer],d)
                blocks,rmse=encode(image,d,folder,level==0)
                data.extend(blocks)
                if rmse is not None:qa.append(rmse)
        expected=sum(block_bytes(max(1,n>>i))*layers for i in range(levels))
        assert len(data)==24+expected
        (ROOT/(name+'.zac')).write_bytes(data)
        item={'name':name,'dimensions':[n,n,layers],'levels':levels,'block':'4x4','raw_mip_bytes':raw_bytes,'astc_mip_bytes':expected,'base_layer_rmse_rgba_0_255':qa}
        report.append(item);print('ASTC_OK',item,flush=True)
(ROOT/'astc_qa.json').write_text(json.dumps(report,indent=2))
print('ASTC_TOTAL',sum(x['raw_mip_bytes'] for x in report),sum(x['astc_mip_bytes'] for x in report),flush=True)
