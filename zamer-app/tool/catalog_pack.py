"""Lossless transport for shared GLB images, optional draw-index LOD patches."""
import collections
import hashlib
import json
import math
from pathlib import Path
import re
import struct
import sys
import zlib

def parse(data):
    magic, version, length, size, kind = struct.unpack_from('<4sIIII', data)
    assert (magic, version, length, kind) == (b'glTF', 2, len(data), 0x4e4f534a)
    return json.loads(data[20:20+size]), 28+size

def ranges(data):
    doc, base = parse(data)
    for i in doc.get('images', []):
        v = doc['bufferViews'][i['bufferView']]
        start = base + v.get('byteOffset', 0)
        end = start + v['byteLength']
        assert end <= len(data)
        yield start, end, hashlib.sha256(data[start:end]).digest()

def restore(data, read):
    if data[:4] == b'glTF':
        return data
    magic, length, count = struct.unpack_from('<4sII',data)
    assert magic == b'ZMP1'
    pos = 12 + count*12
    raw = bytearray()
    for i in range(count):
        start, size, key = struct.unpack_from('<III',data,12+i*12)
        n = start - len(raw)
        assert n >= 0
        raw += data[pos:pos+n]
        pos += n
        tex = read('t%d.bin'%key)
        assert size == len(tex)
        raw += tex
    raw += data[pos:]
    assert len(raw) == length
    return bytes(raw)

def make_lods(raw):
    # Retain material boundaries. Leave small parts and sharp seams alone.
    doc, base = parse(raw)
    access = doc['accessors']
    counts = list(re.finditer(rb'"count":(\d+)',raw[:base]))
    if len(counts) != len(access):
        return []
    def loc(a):
        v=doc['bufferViews'][a['bufferView']]
        return base+v.get('byteOffset',0)+a.get('byteOffset',0),v.get('byteStride',12)
    edits=[[],[]]
    done=set()
    for mesh in doc['meshes']:
        for p in mesh['primitives']:
            k=p.get('indices')
            if k is None or k in done or p.get('mode',4)!=4: continue
            done.add(k)
            a=access[k]
            if a['componentType']!=5123 or a['count']<900: continue
            attr=p['attributes']
            if 'NORMAL' not in attr: continue
            v=access[attr['POSITION']]
            norm=access[attr['NORMAL']]
            if v['componentType']!=5126 or norm['componentType']!=5126: continue
            size=max(b-a0 for a0,b in zip(v['min'],v['max']))
            if not size: continue
            start=loc(a)[0]
            idx=struct.unpack_from('<%dH'%a['count'],raw,start)
            assert max(idx)<v['count'] and int(counts[k][1])==len(idx)
            off,stride=loc(v)
            no,ns=loc(norm)
            vertices=[struct.unpack_from('<3f',raw,off+i*stride) for i in range(v['count'])]
            normals=[struct.unpack_from('<3f',raw,no+i*ns) for i in range(v['count'])]
            for level,res in enumerate((56,28)):
                cells={}
                remap=[]
                for i,(pt,n) in enumerate(zip(vertices,normals)):
                    key=tuple(round(x*res/size) for x in pt)+tuple(round(x*2) for x in n)
                    remap.append(cells.setdefault(key,i))
                out=[]
                for i in range(0,len(idx),3):
                    x,y,z=remap[idx[i]],remap[idx[i+1]],remap[idx[i+2]]
                    if x!=y and y!=z and x!=z: out.extend((x,y,z))
                if not (len(idx)*.35 <= len(out) < len(idx)*.97): continue
                count=str(len(out)).encode().ljust(len(counts[k][1]))
                edits[level].append((counts[k].start(1),count))
                edits[level].append((start,struct.pack('<%dH'%len(out),*out)))
    return edits

def pack(root):
    paths=sorted((root/'assets/models/zamer_catalog').glob('*.glb'))
    assert len(paths)==157
    dst=root/'assets/zamer157/shared'
    dst.mkdir(parents=True,exist_ok=True)
    freq=collections.Counter()
    for path in paths:
        for a,b,key in ranges(path.read_bytes()):
            if b-a>=4096:freq[key]+=1
    keys={k:i for i,k in enumerate(sorted(k for k,n in freq.items() if n>1))}
    original=compact=0
    levels=[0,0]
    for path in paths:
        raw=path.read_bytes()
        original+=len(zlib.compress(raw))
        edits=make_lods(raw)
        for level,items in enumerate(edits,1):
            if not items:continue
            levels[level-1]+=1
            patch=bytearray()
            verify=bytearray(raw)
            end=0
            for offset,part in sorted(items):
                assert end<=offset and offset+len(part)<=len(raw)
                end=offset+len(part)
                patch+=struct.pack('<II',offset,len(part))+part
                verify[offset:end]=part
            doc,base=parse(verify)
            for m in doc['meshes']:
                for p in m['primitives']:
                    assert doc['accessors'][p['indices']]['count']%3==0
            (dst/(path.stem+'.%d.bin'%level)).write_bytes(patch)
        blocks=sorted(set((a,b,k) for a,b,k in ranges(raw) if k in keys))
        if blocks:
            buf=bytearray(struct.pack('<4sII',b'ZMP1',len(raw),len(blocks)))
            body=bytearray()
            pos=0
            for a,b,k in blocks:
                assert a>=pos
                buf+=struct.pack('<III',a,b-a,keys[k])
                shared=dst/('t%d.bin'%keys[k])
                if not shared.exists(): shared.write_bytes(raw[a:b])
                body+=raw[pos:a]
                pos=b
            buf+=body+raw[pos:]
            assert restore(buf,lambda name:(dst/name).read_bytes())==raw
            path.write_bytes(buf)
        compact+=len(zlib.compress(path.read_bytes()))
    compact+=sum(len(zlib.compress(p.read_bytes())) for p in dst.glob('*.bin'))
    print('157 verified models, shared images:',len(keys),'LOD1/2:',levels,'compressed bytes:',original,compact)
    assert compact < original
    catalog=root/'lib/renderer3d/model_asset_catalog.dart'
    if catalog.exists():
        source=catalog.read_text()
        for level,name in [(1,'mediumIds'),(2,'lowIds')]:
            ids=sorted(p.name.split('.')[0] for p in dst.glob('*.'+str(level)+'.bin'))
            token=name+' = <String>{};'
            assert token in source
            source=source.replace(token,name+' = <String>{'+','.join(map(repr,ids))+'};')
        catalog.write_text(source)
        manifest=root/'pubspec.yaml'
        lines=manifest.read_text().splitlines()
        key='    - assets/zamer157/photo/'
        lines.insert(lines.index(key),'    - assets/zamer157/shared/')
        manifest.write_text(chr(10).join(lines)+chr(10))

if __name__=='__main__': pack(Path(sys.argv[1]))
