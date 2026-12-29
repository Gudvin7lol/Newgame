"""Rest pose bake for R3.1. All distances in metres. No topology changes."""
import json, struct, math
from math import sin, cos, exp, sqrt
from collections import defaultdict

def bell(t):
    return exp(-t*t)

def clamp(t):
    return min(1.,max(0.,t))

def press(x, limit, softness=.004):
    d=x-limit
    return limit+.5*(d+sqrt(d*d+softness*softness))

class Surface:
    """Front/top facing envelope from exact indexed triangles, in a 5 cm grid."""
    def __init__(self, mesh, axis):
        self.axis=axis
        self.cells=defaultdict(list)
        verts,faces=mesh
        for tri in faces:
            a,b,c=(self.project(verts[i]) for i in tri)
            dx,dy=b[0]-a[0],b[1]-a[1]
            ex,ey=c[0]-a[0],c[1]-a[1]
            det=dx*ey-dy*ex
            if abs(det)<1e-12:continue
            def span(k):
                return range(math.floor(20*min(a[k],b[k],c[k])),math.floor(20*max(a[k],b[k],c[k]))+1)
            for x in span(0):
                for y in span(1):
                    self.cells[x,y].append((a,ey/det,-ex/det,-dy/det,dx/det,b[2]-a[2],c[2]-a[2]))

    def project(self,p):
        return (p[0],p[3-self.axis],p[self.axis])

    def height(self,p,default=-10.):
        x,y,_=self.project(p)
        h=default
        for a,b,c,d,e,f,g in self.cells[math.floor(x*20),math.floor(y*20)]:
            dx=x-a[0];dy=y-a[1]
            u=b*dx+c*dy;v=d*dx+e*dy
            if u>=-1e-7 and v>=-1e-7 and u+v<=1.0000001:h=max(h,a[2]+f*u+g*v)
        return h

def unit(p):
    n=sqrt(sum(x*x for x in p))
    return tuple(x/n for x in p) if n>1e-14 else (0.,0.,0.)

def cross(a,b):
    x,y,z=a;u,v,w=b
    return (y*w-z*v,z*u-x*w,x*v-y*u)

def sub(a,b):
    return tuple(x-y for x,y in zip(a,b))

def bake(path):
    raw=bytearray(path.read_bytes())
    size=struct.unpack_from('<I',raw,12)[0]
    doc=json.loads(raw[20:20+size])
    sofa='l06' in path.name
    def field(idx):
        r=doc['accessors'][idx];view=doc['bufferViews'][r['bufferView']]
        fmt=struct.Struct('<'+{'SCALAR':'','VEC3':'3','VEC4':'4'}[r['type']]+{5126:'f',5125:'I',5123:'H',5121:'B'}[r['componentType']])
        offset=size+28+view.get('byteOffset',0)+r.get('byteOffset',0)
        step=view.get('byteStride',fmt.size)
        return r,fmt,range(offset,offset+step*r['count'],step)
    def read(idx):
        r,fmt,seq=field(idx)
        return [fmt.unpack_from(raw,j) for j in seq]
    def write(idx,values):
        r,fmt,seq=field(idx)
        assert len(values)==len(seq)
        for j,v in zip(seq,values):fmt.pack_into(raw,j,*v)
        if 'min' in r:
            data=list(zip(*read(idx)))
            r['min']=[min(k) for k in data];r['max']=[max(k) for k in data]
    def primitive(i):
        return doc['meshes'][doc['nodes'][i]['mesh']]['primitives'][0]
    def mesh(i):
        p=primitive(i)
        indices=[v[0] for v in read(p['indices'])]
        return read(p['attributes']['POSITION']),list(zip(*[iter(indices)]*3))
    def deform(i,func):
        pos,faces=mesh(i)
        attrs=primitive(i)['attributes']
        new=[func(*v) for v in pos]
        old=read(attrs['NORMAL'])
        # Weld UV splits for normals only, preserving intentional hard edges.
        keys=[tuple(round(x,6) for x in p+n) for p,n in zip(pos,old)]
        accum=defaultdict(lambda:[0.,0.,0.])
        for a,b,c in faces:
            k=cross(sub(new[b],new[a]),sub(new[c],new[a]))
            for j in (a,b,c):
                v=accum[keys[j]]
                for t in range(3):v[t]+=k[t]
        normals=[unit(accum[k]) if any(accum[k]) else n for k,n in zip(keys,old)]
        write(attrs['POSITION'],new)
        write(attrs['NORMAL'],normals)
        if 'TANGENT' in attrs:
            tangents=[]
            for t,n in zip(read(attrs['TANGENT']),normals):
                u=unit(cross(n,cross(t[:3],n)))
                if not any(u):u=unit(cross(n,(1,0,0) if abs(n[0])<.9 else (0,1,0)))
                tangents.append(u+(t[3],))
            write(attrs['TANGENT'],tangents)
        doc['nodes'][i]['name']='Rest / '+doc['nodes'][i]['name']
    def check(i,s):
        pts,faces=mesh(i)
        def probes():
            yield from pts
            edges=set()
            for a,b,c in faces:
                for u,v in ((a,b),(b,c),(c,a)):
                    key=min(u,v),max(u,v)
                    if key not in edges:
                        edges.add(key)
                        yield tuple((p+q)*.5 for p,q in zip(pts[u],pts[v]))
                yield tuple((p+q+r)/3 for p,q,r in zip(pts[a],pts[b],pts[c]))
        gap=min(v[s.axis]-s.height(v) for v in probes())*1000
        print(path.name,i,'xyz'[s.axis],'contact mm',round(gap,3))
        if not -2<=gap<=2:raise ValueError((path.name,i,gap))
    if sofa:
        for i,j,sign in [(18,11,-1),(36,29,1)]:
            def seat(x,y,z):
                depression=.013*bell((abs(x)-.797)/.154)*bell((z-.125)/.084)
                return x,y-depression*clamp((y-.34)/.065),z
            for k in range(j,j+3):deform(k,seat)
            floor=Surface(mesh(j),1);back=Surface(mesh(j+3),2)
            def cushion(x,y,z):
                # Rotate the corners towards the arms, slouch into the back.
                u=sign*x-.803; v=y-.563; w=z-.052
                angle=.31 if sign<0 else .19
                a=u*cos(angle)-w*sin(angle);b=u*sin(angle)+w*cos(angle)
                r=a/.194;t=v/.205
                fill=bell(1.3*r)*bell(t)
                pleat=bell((r+.48+.45*t)/.115)+.72*bell((r-.56-.27*t)/.088)
                x=sign*min(.986,.790+.95*a+.068*v-.013*fill)
                y=.553+v*.93-.07*b+.008*sign*r-.011*bell(r*2)*clamp(t)
                z=.059+1.12*b-.16*v+.012*fill-.011*pleat*bell((t+.46)/.54)
                z=press(z,back.height((x,y,z))-.0004,.006)
                y=press(y,floor.height((x,y,z))-.0004,.007)
                return x,y,z
            for k in [i,i+1]:deform(k,cushion)
            check(i,floor);check(i,back)
    else:
        def blanket(x,y,z):
            a=abs(x);u=clamp((.88-a)/.1);v=clamp((1.02-z)/.1)
            fold=.018*bell((x+.41+.26*z)/.065)-.009*bell((x+.47+.26*z)/.043)
            fold+=.014*bell((x-.48-.17*z)/.08)-.007*bell((x-.56-.17*z)/.055)
            fold+=.008*sin(12*x+3*z)*bell((z-.24)/.54)+.009*bell((z-.26-.083*sin(5*x))/.052)
            fold+=.004*sin(32*x+17*z)*bell((z-.8)/.21)
            if runner:fold+=.012+.017*bell((z-.415-.043*x-.024*sin(7*x))/.042)+.006*sin(13*z+8*x)
            edge=.011*sin(22*z+4*x)+.006*sin(39*z-2*x)
            return x+math.copysign(1,x)*(1-u)*edge*clamp((.56-y)/.15),y+fold*u*v+edge*(1-u),z+.009*(1-v)*sin(21*x)
        for k in range(28,32):
            runner=k>=30;deform(k,blanket)
        floor=Surface(mesh(17),1);duvet=Surface(mesh(28),1)
        for i,j,sign in [(20,11,-1),(24,14,1)]:
            head=Surface(mesh(j),2)
            for front in (False,True):
                def pillow(x,y,z):
                    u=(sign*x-.395)/.39
                    crease=bell((u+.58-.23*(y-.6))/.069)+.8*bell((u-.59+.3*(y-.6))/.076)
                    fill=bell(u*1.35)
                    x=sign*(.389+u*.384)
                    if front:
                        y+=-.009+.007*fill-.010*crease+.010*bell((z+.55)/.16)+.006*sin(10*x+6*z)
                        z+=.050+.005*u*sign
                        # Ease across the abrupt edge of the duvet and the rear row.
                        # A single pointwise clamp leaves triangle interiors crossing
                        # the steepest parts of the support. Use a tapered toe here.
                        base=floor.height((x,y,z))
                        for off in (0.,.008,.016,.024,.032,.04,.05,.06,.07,.08,.09,.1):
                            if z>-.45:
                                base=max(base,duvet.height((x,y,z+off))-.87*off)
                            if z<-.395:
                                base=max(base,rear.height((x,y,z-off))-1.41*off)
                        base+=.0058*bell((z+.33)/.046)+.002*bell((z+.25)/.02)
                        y=press(y,base+.00048,.005)
                    else:
                        v=y-.662;w=z+.71
                        y=.621+.83*v+.17*w-.018*fill*clamp(v/.16)+.005*u*sign
                        z=-.726+1.03*w-.19*v-.012*crease+.013*fill+.006*sin(13*x+7*y)
                        z=press(z,head.height((x,y,z))-.0004,.006)
                        y=press(y,floor.height((x,y,z))-.0004,.006)
                    return x,y,z
                k=i+2*front
                for m in [k,k+1]:deform(m,pillow)
                if not front:
                    check(k,head);check(k,floor);rear=Surface(mesh(i),1)
                else:check(k,floor);check(k,rear);check(k,duvet)
    meta=json.dumps(doc,separators=(',',':')).encode()
    meta+=b' '*(-len(meta)%4)
    out=raw[:12]+struct.pack('<I4s',len(meta),b'JSON')+meta+raw[20+size:]
    struct.pack_into('<I',out,8,len(out))
    path.write_bytes(out)
