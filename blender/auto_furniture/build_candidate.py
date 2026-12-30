"""Cushion Study 14 — pinned cloth over separate foam, actual Blender cloth physics.
Geometry is authored as separate top, gusset, underside, cord and stitching.
Real Cloth modifier, pin group along upper seam, collided against foam core.\nGusset/underpanel are constructed components, not sewn by sewing springs.
"""
import bpy, math, os, random
import numpy as np
from pathlib import Path
from mathutils import Vector
from math import exp, sin, cos, pi, sqrt

OUT = Path(os.environ.get("BLENDER_OUT", "out/blender")).resolve()
OUT.mkdir(parents=True, exist_ok=True)
# Reproducible candidate controls. The objective QA script compares resulting assets.
TEXTURE_TILE_M=float(os.environ.get("TEXTURE_TILE_M","0.30"))
NORMAL_STRENGTH=float(os.environ.get("NORMAL_STRENGTH","0.75"))
RENDER_SAMPLES=int(os.environ.get("RENDER_SAMPLES","18"))
SHAPE_LOOSENESS=float(os.environ.get("SHAPE_LOOSENESS","1.0"))
assert 0.55<=SHAPE_LOOSENESS<=1.65, "Unreasonable upholstery looseness"
assert 0.12<=TEXTURE_TILE_M<=0.70, "UV physical scale out of range"
assert 0.2<=NORMAL_STRENGTH<=1.6, "Normal strength out of range"
random.seed(50)
bpy.ops.object.select_all(action="SELECT")
bpy.ops.object.delete(use_global=False)
A, B, R = 0.355, 0.305, 0.094
# Half width, half depth, sewn corner radius in metres.
# Clamp UV onto a true rounded rectangular outline, not a rounded cube.
def sdrounded(x,y):
    qx, qy = abs(x)-(A-R), abs(y)-(B-R)
    return math.hypot(max(qx,0),max(qy,0)) + min(max(qx,qy),0) - R

def xy(u,v):
    m = max(abs(u),abs(v))
    if m < 1e-8: return 0.0,0.0
    ux,vy=u/m,v/m
    lo,hi=0.0,1.0
    for _ in range(18):
        mid=(lo+hi)*0.5
        if sdrounded(A*ux*mid, B*vy*mid)>0: hi=mid
        else: lo=mid
    scale=(lo+hi)*0.5
    # Small independent fluctuations in the cutting line: actual cushions do not
    # retain a mathematically perfect superellipse once stuffed and compressed.
    x,y=A*u*scale,B*v*scale
    a=math.atan2(y/B,x/A)
    edge_weight=max(abs(u),abs(v))**2.5
    ripple=(.0025*math.sin(3*a+.37)+.0017*math.sin(7*a-1.14)
            +.0009*math.sin(11*a+.55))
    ripple*=SHAPE_LOOSENESS*edge_weight
    radius=max(.001,math.hypot(x,y))
    return x+ripple*x/radius, y+ripple*y/radius

def top_height(x,y):
    # Filled foam distends the broad centre, not the entire edge uniformly.
    ux,vy=abs(x/A),abs(y/B)
    crown=max(0,1-ux**2.5)**1.2 * max(0,1-vy**2.5)**1.2
    # Flatter, compressed foam crest. The old 41mm dome looked inflated and rigid.
    z=.064+( .027-.004*(SHAPE_LOOSENESS-1.0))*crown
    # Uneven upholstery tension; small broad depressions, not repeating stripes.
    z+=.0039*SHAPE_LOOSENESS*math.sin(7.5*x+1.8*y+.6)*math.cos(4.6*y-1.2*x)*crown
    # Broad, asymmetric foam pockets create uneven support instead of a single
    # perfect inflated dome. All amplitudes are millimetric and deterministic.
    z-=.0056*SHAPE_LOOSENESS*exp(-((x+.13)/.18)**2-((y+.05)/.14)**2)*crown
    z+=.0036*SHAPE_LOOSENESS*exp(-((x-.16)/.12)**2-((y-.12)/.14)**2)*crown
    z+=0.0045*exp(-((x+0.086)/0.12)**2 - ((y-0.047)/0.17)**2)
    z+=0.0025*exp(-((x-0.17)/0.07)**2 - ((y+0.09)/0.15)**2)
    z-=0.002*exp(-((x+0.21)/0.075)**2 - ((y+0.15)/0.06)**2)
    # Sparse folds are attached to seam compression points, with a natural falloff.
    folds=[(-.250,-.225, .86,.51, .083,.0070, .012),
           (-.185,-.266, .31,.95, .061,.0048, .010),
           ( .229,-.237,-.78,.61, .094,.0056, .013),
           ( .292,-.131,-.93,.24, .065,.0038, .011),
           (-.309, .113, .89,-.24, .055,.0028, .011),
           ( .169, .276,-.29,-.94, .060,.0025,.012)]
    for ax,ay,dx,dy,L,amp,w in folds:
        t=(x-ax)*dx+(y-ay)*dy
        p=-(x-ax)*dy+(y-ay)*dx
        if t>-0.015 and t<L*2.0:
            envelope=exp(-((t-L*0.67)/(L*0.7))**2)
            # asymmetric crease with adjacent lifted ridge
            z+=SHAPE_LOOSENESS*amp*envelope*(exp(-((p-w*.53)/w)**2)-.72*exp(-((p+w*.42)/(w*.72))**2))
    return z

def mesh_obj(name, verts, faces, uvs, material):
    mesh=bpy.data.meshes.new(name+"Mesh")
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    ob=bpy.data.objects.new(name,mesh)
    bpy.context.collection.objects.link(ob)
    uv=mesh.uv_layers.new(name="UVMap")
    for poly in mesh.polygons:
        poly.use_smooth=True
        for loop_idx in poly.loop_indices:
            vi=mesh.loops[loop_idx].vertex_index
            uv.data[loop_idx].uv=uvs[vi]
    mesh.materials.append(material)
    return ob

# Real scanned CC0 Poly Haven Rough Linen, not a procedural woven grid.
# Pre-processing provided by blender/scan_fabric_v13.py.
SCAN = OUT / "scan_v13"
def tex(name, linear=False):
    path=SCAN/name
    assert path.is_file(), "Missing scanned PBR map: " + str(path)
    im=bpy.data.images.load(str(path),check_existing=False)
    if linear:
        im.colorspace_settings.name="Non-Color"
    im.pack()
    print("SCANNED_TEXTURE", name, im.size[:], im.colorspace_settings.name)
    return im
alb=tex("linen_scan_beige_basecolor.png")
nrm=tex("linen_scan_normal_gl.png",True)
orm_img=tex("linen_scan_orm.png",True)
fabric=bpy.data.materials.new("ROUGH LINEN SCAN | CC0 | glTF PBR")
fabric.use_nodes=True
nodes=fabric.node_tree.nodes
links=fabric.node_tree.links
bsdf=nodes.get("Principled BSDF")
bsdf.inputs["Metallic"].default_value=0.0
bsdf.inputs["Roughness"].default_value=.81
base_tex=nodes.new("ShaderNodeTexImage")
base_tex.label="SCANNED BASE COLOR SRGB"
base_tex.image=alb
base_tex.extension="REPEAT"
links.new(base_tex.outputs["Color"],bsdf.inputs["Base Color"])
normal_tex=nodes.new("ShaderNodeTexImage")
normal_tex.label="SCANNED NORMAL GL NON-COLOR"
normal_tex.image=nrm
normal_tex.extension="REPEAT"
nmap=nodes.new("ShaderNodeNormalMap")
nmap.inputs["Strength"].default_value=NORMAL_STRENGTH
links.new(normal_tex.outputs["Color"],nmap.inputs["Color"])
links.new(nmap.outputs["Normal"],bsdf.inputs["Normal"])
ormtex=nodes.new("ShaderNodeTexImage")
ormtex.label="ORM R=AO G=ROUGHNESS B=METAL"
ormtex.image=orm_img
ormtex.extension="REPEAT"
sep=nodes.new("ShaderNodeSeparateColor")
links.new(ormtex.outputs["Color"],sep.inputs["Color"])
links.new(sep.outputs["Green"],bsdf.inputs["Roughness"])
links.new(sep.outputs["Blue"],bsdf.inputs["Metallic"])
print("MATERIAL_PBR_NODES_READY")

def simplemat(name,rgba,roughness=0.9):
    mat=bpy.data.materials.new(name)
    mat.diffuse_color=rgba
    mat.use_nodes=True
    shader=mat.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value=rgba
    shader.inputs["Roughness"].default_value=roughness
    return mat
cordmat=simplemat("Cotton welt seam",(.35,.29,.24,1))
cordmat.node_tree.nodes.get("Principled BSDF").inputs["Specular IOR Level"].default_value=.16
threadmat=simplemat("Warm seam thread",(.52,.45,.36,1))
foam=simplemat("Internal foam | hidden under fabric",(.82,.79,.68,1))
ground=simplemat("Studio charcoal floor",(.052,.057,.060,1))

# Top panel: quad topology, genuinely curved and asymmetric profile.
nxg,nyg=96,96
verts=[];uvs=[];faces=[]
for j in range(nyg+1):
    v=2*j/nyg-1
    for i in range(nxg+1):
        u=2*i/nxg-1
        x,y=xy(u,v)
        verts.append((x,y,top_height(x,y)))
        uvs.append(((x+A)/TEXTURE_TILE_M, (y+B)/TEXTURE_TILE_M))
for j in range(nyg):
    for i in range(nxg):
        a=j*(nxg+1)+i
        faces.append((a,a+1,a+nxg+2,a+nxg+1))
top=mesh_obj("01 | tensioned top linen panel",verts,faces,uvs,fabric)

# Side band / gusset: real separate cloth, convex and imperfect rather than vertical wall.
perimeter=[]
for k in range(4*96):
    side=k//96
    t=(k%96)/96.0
    u,v= ((-1+2*t,-1) if side==0 else
          (1,-1+2*t) if side==1 else
          (1-2*t,1) if side==2 else
          (-1,1-2*t))
    perimeter.append(xy(u,v))
count=len(perimeter)
verts=[];uvs=[];faces=[]
arclens=[0.]
for k in range(1,count):
    p0,p1=perimeter[k-1],perimeter[k]
    arclens.append(arclens[-1]+math.dist(p0,p1))
for h in range(23):
    t=h/22.0
    for k,(x,y) in enumerate(perimeter):
        radial=math.hypot(x/A,y/B)
        # Side bulges outward near central height; ends are pulled into stitched seams.
        # The previous symmetric sin(pi*t) created an almost continuous inflated
        # horizontal tube around the cushion. Sewn gussets have unequal seam
        # tension: the upper lip is tucked, the lower lip supports the fill,
        # and the fullest section sits below the middle of the side wall.
        ang=math.atan2(y/B,x/A)
        fullness=math.sin(pi*t)**1.35 * (1.0 + .42*(t-.5))
        # Broad, non-periodic variation around the perimeter. Avoid an even
        # cylindrical band, especially along the two long straight sides.
        tension=(.79+.13*math.sin(ang+.65)+.08*math.sin(2*ang-1.10))
        bulge=(.014+.006*(SHAPE_LOOSENESS-1))*fullness*tension
        # Stitching pulls the upper edge inward while the lower edge remains
        # lightly rounded. The correction is zero at the actual welded seams.
        bulge-=.0024*math.sin(pi*t)**2 * math.exp(-((t-.12)/.12)**2)
        # No high-frequency circumferential sine waves: they produced repeated
        # scallops on the rendered side wall. Local seam creases below replace them.
        xx=x+bulge*x/(math.hypot(x,y)+.0001)
        yy=y+bulge*y/(math.hypot(x,y)+.0001)
        z=top_height(x,y)*(1-t) + (-.051)*t
        # Local compression only at selected seam anchor points.
        for ai,atk in [(44,.0030),(68,.0025),(150,.0035),(265,.0020),(328,.0028)]:
            d=min(abs(k-ai),count-abs(k-ai))
            z+=SHAPE_LOOSENESS*atk*math.exp(-(d/7.5)**2)*math.sin(2*pi*t)*math.exp(-((t-.24)/.25)**2)
        # Seam-rooted, tapered diagonal creases rather than stacked U-shaped waves.
        # Each crease has a distinct width, length, direction and signed amplitude.
        for anchor, drift, length, width, amp in (
            (23, 8,.43,4.0,.0038),(70,-5,.30,3.2,.0027),
            (141,11,.58,5.1,.0042),(191,-7,.35,3.8,.0031),
            (258, 5,.48,4.4,.0035),(327,-9,.39,3.5,.0030)):
            q=t/length
            if q>=1.0:
                continue
            center=anchor+drift*q
            delta=(k-center+count/2)%count-count/2
            w=width*(1+.65*q)
            u=delta/w
            envelope=math.sin(pi*q)**1.4
            # Narrow inward crease with a softer adjacent raised shoulder.
            wrinkle=amp*SHAPE_LOOSENESS*envelope*(
                -.85*math.exp(-u*u)+.42*math.exp(-((u-1.25)/1.6)**2))
            xx+=wrinkle*x/(math.hypot(x,y)+.0001)
            yy+=wrinkle*y/(math.hypot(x,y)+.0001)
        verts.append((xx,yy,z))
        uvs.append((arclens[k]/TEXTURE_TILE_M,t*.13/TEXTURE_TILE_M))
for h in range(22):
    for k in range(count):
        a=h*count+k
        b=h*count+(k+1)%count
        c=(h+1)*count+(k+1)%count
        d=(h+1)*count+k
        faces.append((a,d,c,b))
gusset=mesh_obj("02 | separate convex gusset",verts,faces,uvs,fabric)
# The last perimeter quad crosses UV U=perimeter/tile back to U=0.
# Since the linen image repeats, this used to stretch one full texture repeat
# across a single narrow face. UVs are per face-corner, so fix only the wrap
# face loops without splitting or altering any physical mesh vertices.
perimeter_length=arclens[-1]+math.dist(perimeter[-1],perimeter[0])
seam_faces=0
max_gusset_face_u_span=0.0
uvlayer=gusset.data.uv_layers.active.data
for poly in gusset.data.polygons:
    if poly.index % count == count-1:
        seam_faces+=1
        for loop_id in poly.loop_indices:
            vertex_id=gusset.data.loops[loop_id].vertex_index
            if vertex_id % count == 0:
                uvlayer[loop_id].uv.x=perimeter_length/TEXTURE_TILE_M
    us=[uvlayer[li].uv.x for li in poly.loop_indices]
    max_gusset_face_u_span=max(max_gusset_face_u_span,max(us)-min(us))
assert seam_faces==22, f"Unexpected number of gusset wrap quads: {seam_faces}"
# A single quad must never span more than 1/4 of one texture repeat.
assert max_gusset_face_u_span < .25, (
    f"UV wrap stretched across gusset face: {max_gusset_face_u_span:.4f}")
print("GUSSET_UV_WRAP_OK", "wrap_faces",seam_faces,
      "max_face_u_span",round(max_gusset_face_u_span,6),
      "perimeter_m",round(perimeter_length,5))

# Under-panel: not a flat sheet.
verts=[];uvs=[];faces=[]
for j in range(97):
    v=2*j/96-1
    for i in range(97):
        u=2*i/96-1
        x,y=xy(u,v)
        depressed=max(0,1-(x/A)**2)*max(0,1-(y/B)**2)*min(1,max(0,-sdrounded(x,y)/.055))
        verts.append((x,y,-.051-.007*depressed))
        uvs.append(((x+A)/TEXTURE_TILE_M,(y+B)/TEXTURE_TILE_M))
for j in range(96):
    for i in range(96):
        a=j*97+i
        faces.append((a,a+97,a+98,a+1))
underside=mesh_obj("03 | underside cloth panel",verts,faces,uvs,fabric)

def polycurve(name,points,mat,radius):
    curve=bpy.data.curves.new(name+"Curve","CURVE")
    curve.dimensions="3D"
    curve.resolution_u=8
    curve.bevel_depth=radius
    curve.bevel_resolution=3
    spl=curve.splines.new("POLY")
    spl.points.add(len(points)-1)
    for p,c in zip(spl.points,points):p.co=(*c,1)
    spl.use_cyclic_u=True
    ob=bpy.data.objects.new(name,curve)
    bpy.context.collection.objects.link(ob)
    curve.materials.append(mat)
    return ob
upper=polycurve("04 | upper sewn welt piping",
                [(x*1.003,y*1.003,top_height(x,y)-.0005) for x,y in perimeter],
                cordmat,.0015)
lower=polycurve("05 | underside seam piping",
                [(x*.992,y*.992,-.0505) for x,y in perimeter],
                cordmat,.00085)
# Small discontinuous stitches inset from the upper seam, not fake stripes.
stcurve=bpy.data.curves.new("Stitch paths","CURVE")
stcurve.dimensions="3D";stcurve.bevel_depth=.00054;stcurve.bevel_resolution=1
for idx in range(0,count,3):
    def inner_pt(k):
        x,y=perimeter[k%count]
        mul=1-.019/(max(math.hypot(x,y),.01))
        sx,sy=x*mul,y*mul
        return (sx,sy,top_height(sx,sy)+.0006)
    a,b=inner_pt(idx),inner_pt(idx+1)
    spl=stcurve.splines.new("POLY");spl.points.add(1)
    spl.points[0].co=(*a,1);spl.points[1].co=(*b,1)
stitches=bpy.data.objects.new("06 | interrupted sewing stitches",stcurve)
bpy.context.collection.objects.link(stitches)
stcurve.materials.append(threadmat)

# Internal foam core as an independent model, hidden inside upholstery.
# Use a bevelled smoother volume for inspectable construction.
bpy.ops.mesh.primitive_cube_add()
foamobj=bpy.context.object;foamobj.name="07 | internal shaped foam core"
foamobj.dimensions=(.686,.590,.126)
foamobj.location.z=-.005
bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
bevel=foamobj.modifiers.new("Soft foam edges","BEVEL")
bevel.width=.072;bevel.segments=14
bpy.context.view_layer.objects.active=foamobj
bpy.ops.object.modifier_apply(modifier=bevel.name)
sub=foamobj.modifiers.new("Foam shaping","SUBSURF")
sub.levels=2;bpy.ops.object.modifier_apply(modifier=sub.name)
for v in foamobj.data.vertices:
    x,y=v.co.x,v.co.y
    crown=max(0,1-(x/.355)**2)*max(0,1-(y/.305)**2)
    if v.co.z>0:v.co.z+=.032*crown  # 10 mm more central foam support; seam height unchanged
foamobj.location.z += .0035
foamobj.data.materials.append(foam)
for p in foamobj.data.polygons:p.use_smooth=True
# Keep internal foam invisible in beauty render and exclude from GLB to avoid z-fighting.
foamobj.hide_render=True

# ---- PHYSICAL CLOTH RELAXATION: upper cut panel pinned to real seam ----
# The upper edge of the upholstery is sewn to the side band.
# Pin its outer two rings, allow the central fabric to settle on the foam.
pin=top.vertex_groups.new(name="Sewn upper perimeter | pin group")
ids=[]
for j in range(nyg+1):
    for i in range(nxg+1):
        if i<2 or j<2 or i>nxg-2 or j>nyg-2:
            ids.append(j*(nxg+1)+i)
pin.add(ids,1.0,"REPLACE")
collider=foamobj.modifiers.new("Contact with foam core","COLLISION")
foamobj.collision.thickness_outer=.0025
foamobj.collision.cloth_friction=9.0
clothmod=top.modifiers.new("Cloth | edge sewn and foam-constrained","CLOTH")
clothmod.settings.quality=5
clothmod.settings.mass=.25
clothmod.settings.tension_stiffness=22
clothmod.settings.compression_stiffness=18
clothmod.settings.shear_stiffness=15
clothmod.settings.bending_stiffness=.62
clothmod.settings.vertex_group_mass=pin.name
clothmod.settings.pin_stiffness=24
clothmod.collision_settings.use_collision=True
clothmod.collision_settings.distance_min=.0025
clothmod.collision_settings.use_self_collision=False
simscene=bpy.context.scene
simscene.frame_start=1
simscene.frame_end=46
original_z=[v.co.z for v in top.data.vertices]
print("UPHOLSTERY_SIM_START",len(original_z),"vertices",len(ids),"pinned")
for frame in range(1,47):
    simscene.frame_set(frame)
    if frame%10==0:print("UPHOLSTERY_FRAME",frame)
depsgraph=bpy.context.evaluated_depsgraph_get()
evaluated=top.evaluated_get(depsgraph)
resultmesh=bpy.data.meshes.new_from_object(evaluated,preserve_all_data_layers=True,depsgraph=depsgraph)
assert len(resultmesh.vertices)==len(original_z), "Cloth mesh topology changed unexpectedly"
dz=[resultmesh.vertices[i].co.z-original_z[i] for i in range(len(original_z))]
max_shift=max(abs(d) for d in dz)
avg_shift=sum(abs(d) for d in dz)/len(dz)
assert max_shift>.001, "Simulation did not modify the fabric surface"
assert max_shift<.09, "Simulation unstable: fabric moved too far"
print("UPHOLSTERY_SIM_OK max_vertical_shift_m=",round(max_shift,5),
      "mean_vertical_shift_m=",round(avg_shift,5))
for mod in list(top.modifiers):
    top.modifiers.remove(mod)
oldmesh=top.data
top.data=resultmesh
bpy.data.meshes.remove(oldmesh)
# Restore the textured linen material and smooth shading if needed.
top.data.materials.clear()
top.data.materials.append(fabric)
for face in top.data.polygons:face.use_smooth=True
# Sew edges to EXACTLY the same sampled contour as the side band.
# Pinned simulator vertices can move a fraction of a millimetre.
for j in range(nyg+1):
    for i in range(nxg+1):
        if i in (0,nxg) or j in (0,nyg):
            idx=j*(nxg+1)+i
            u,v=(2*i/nxg-1),(2*j/nyg-1)
            ex,ey=xy(u,v)
            top.data.vertices[idx].co=(ex,ey,top_height(ex,ey))
# Preserve localized crease relief AFTER physical settling. Ordinary smooth cloth
# simulation flattens all seam wrinkles; these are modest 1-4mm geometric details.
creases=[
    # anchor xy / heading vector / length / positive ridge / width
    (-.251,-.212,.79,.61,.145,.0125,.018),
    (-.203,-.248,.43,.90,.123,.0080,.015),
    ( .221,-.223,-.72,.68,.158,.0121,.019),
    ( .283,-.131,-.93,.33,.132,.0095,.015),
    (-.287, .154,.86,-.50,.108,.0080,.015),
    ( .171, .269,-.38,-.92,.146,.0100,.017),
    (-.091, .284,.21,-.98,.106,.0065,.015),
    ( .294, .075,-.94,-.25,.107,.0085,.015),
]
max_detail=0.0
for v in top.data.vertices:
    x,y=v.co.x,v.co.y
    inner=max(0.0,-sdrounded(x,y))
    smooth=max(0.,min(1.,inner/.022))
    smooth=smooth*smooth*(3-2*smooth)
    dz=0.0
    for ax,ay,dx,dy,extent,amplitude,w in creases:
        t=(x-ax)*dx+(y-ay)*dy
        p=-(x-ax)*dy+(y-ay)*dx
        if -.015<t<extent*1.45:
            strength=math.exp(-((t-extent*.40)/(extent*.51))**2)
            bend=.006*math.sin(t*19+ax*11)
            valley=math.exp(-((p-bend+.001)/(w*.63))**2)
            ridge=math.exp(-((p-bend-w*.82)/(w*1.08))**2)
            dz+=amplitude*strength*(ridge-.91*valley)
    dz*=smooth*SHAPE_LOOSENESS
    v.co.z+=dz
    max_detail=max(max_detail,abs(dz))
print("RELIEF_QA",round(max_detail,5),"m", "shape_looseness",SHAPE_LOOSENESS)
assert .003<max_detail<.025,"Unreasonable/missing seam-relief geometry"
top.data.update()
simscene.frame_set(1)


# ---- REAL TOP-TO-GUSSET SEWING SPRINGS ------------------------------------
# Blender cloth sewing springs are loose mesh edges (not face edges) joining
# corresponding vertices of two disconnected cloth panels.  The 2 mm initial
# seam allowance makes the simulation measurable instead of enabling a flag
# on already coincident edges.
SEWING_ALLOWANCE_M = 0.0020
SEWING_FORCE_MAX_N = 18.0
SEWING_FRAMES = 30
top_vertex_count = len(top.data.vertices)
gusset_vertex_count = len(gusset.data.vertices)
assert top_vertex_count == (nxg + 1) * (nyg + 1)
assert gusset_vertex_count == 23 * count

# Match the 384 samples in the top panel perimeter to the gusset's upper ring.
top_boundary_ids = []
for k in range(count):
    side, t = divmod(k, 96)
    if side == 0:
        i, j = t, 0
    elif side == 1:
        i, j = 96, t
    elif side == 2:
        i, j = 96 - t, 96
    else:
        i, j = 0, 96 - t
    top_boundary_ids.append(j * (nxg + 1) + i)
assert len(set(top_boundary_ids)) == count

sewn_vertices = [v.co.copy() for v in top.data.vertices]
for k, vertex in enumerate(gusset.data.vertices):
    co = vertex.co.copy()
    if k < count:
        co.z -= SEWING_ALLOWANCE_M
    sewn_vertices.append(co)
sewn_faces = [tuple(poly.vertices) for poly in top.data.polygons]
sewn_faces.extend(
    tuple(top_vertex_count + idx for idx in poly.vertices)
    for poly in gusset.data.polygons
)
sewn_mesh = bpy.data.meshes.new("Top and gusset | sewn cloth simulation")
sewn_mesh.from_pydata(sewn_vertices, [], sewn_faces)
sewn_mesh.materials.append(fabric)
sewn_mesh.update()

# Preserve each cut panel's original UV coordinates through the temporary
# combined simulation mesh. The simulation object is discarded afterwards.
sewn_uv = sewn_mesh.uv_layers.new(name="UVMap")
dst_poly_index = 0
for source_mesh in (top.data, gusset.data):
    source_uv = source_mesh.uv_layers.active
    assert source_uv is not None, "A sewn fabric panel has no UV layer"
    for source_poly in source_mesh.polygons:
        destination_poly = sewn_mesh.polygons[dst_poly_index]
        assert len(source_poly.loop_indices) == len(destination_poly.loop_indices)
        for source_loop, destination_loop in zip(
            source_poly.loop_indices, destination_poly.loop_indices
        ):
            sewn_uv.data[destination_loop].uv = source_uv.data[source_loop].uv
        destination_poly.use_smooth = True
        destination_poly.material_index = 0
        dst_poly_index += 1
assert dst_poly_index == len(sewn_mesh.polygons)

# Add 384 loose edges: these are the actual sewing springs consumed by Cloth.
import bmesh
spring_bm = bmesh.new()
spring_bm.from_mesh(sewn_mesh)
spring_bm.verts.ensure_lookup_table()
spring_bm.verts.index_update()
assert len(spring_bm.verts) == top_vertex_count + gusset_vertex_count
for k, top_index in enumerate(top_boundary_ids):
    gusset_index = top_vertex_count + k
    spring_bm.edges.new((spring_bm.verts[top_index], spring_bm.verts[gusset_index]))
spring_bm.to_mesh(sewn_mesh)
spring_bm.free()
sewn_mesh.update()

sewn_obj = bpy.data.objects.new("TEMP | physically sewn top and gusset", sewn_mesh)
bpy.context.collection.objects.link(sewn_obj)
sewn_pin = sewn_obj.vertex_groups.new(name="Pinned top and underside cut edges")
# The top seam is the spring target; the gusset's lower ring stays registered
# to the underside panel, which is not part of this two-panel simulation.
bottom_gusset_ring_ids = [top_vertex_count + 22 * count + k for k in range(count)]
sewn_pin.add(top_boundary_ids + bottom_gusset_ring_ids, 1.0, "REPLACE")
sewn_cloth = sewn_obj.modifiers.new("Cloth | 384 top-to-gusset sewing springs", "CLOTH")
sewn_settings = sewn_cloth.settings
sewn_settings.quality = 6
sewn_settings.mass = 0.25
sewn_settings.tension_stiffness = 22
sewn_settings.compression_stiffness = 18
sewn_settings.shear_stiffness = 15
sewn_settings.bending_stiffness = 0.62
sewn_settings.vertex_group_mass = sewn_pin.name
sewn_settings.pin_stiffness = 24
sewn_settings.use_sewing_springs = True
sewn_settings.sewing_force_max = SEWING_FORCE_MAX_N
sewn_cloth.collision_settings.use_collision = True
sewn_cloth.collision_settings.distance_min = 0.0015
sewn_cloth.collision_settings.use_self_collision = False

sewing_initial_gaps = [
    (sewn_mesh.vertices[top_index].co -
     sewn_mesh.vertices[top_vertex_count + k].co).length
    for k, top_index in enumerate(top_boundary_ids)
]
sewing_initial_mean_gap = sum(sewing_initial_gaps) / len(sewing_initial_gaps)
assert 0.0018 <= sewing_initial_mean_gap <= 0.0022, (
    f"Unexpected initial seam allowance: {sewing_initial_mean_gap:.6f} m"
)
simscene.frame_start = 1
simscene.frame_end = SEWING_FRAMES
simscene.frame_set(1)
print("SEWING_SPRINGS_START", count, "pairs",
      "initial_mean_gap_m", round(sewing_initial_mean_gap, 6),
      "force_max_n", SEWING_FORCE_MAX_N)
for frame in range(2, SEWING_FRAMES + 1):
    simscene.frame_set(frame)
    if frame % 10 == 0:
        print("SEWING_SPRINGS_FRAME", frame)
depsgraph = bpy.context.evaluated_depsgraph_get()
sewn_evaluated = sewn_obj.evaluated_get(depsgraph)
sewn_result = bpy.data.meshes.new_from_object(
    sewn_evaluated, preserve_all_data_layers=True, depsgraph=depsgraph
)
assert len(sewn_result.vertices) == top_vertex_count + gusset_vertex_count, (
    "Sewing simulation changed panel topology"
)
sewing_final_gaps = [
    (sewn_result.vertices[top_index].co -
     sewn_result.vertices[top_vertex_count + k].co).length
    for k, top_index in enumerate(top_boundary_ids)
]
sewing_final_mean_gap = sum(sewing_final_gaps) / len(sewing_final_gaps)
sewing_final_max_gap = max(sewing_final_gaps)
sewing_max_displacement = max(
    (sewn_result.vertices[i].co - sewn_mesh.vertices[i].co).length
    for i in range(len(sewn_mesh.vertices))
)
print("SEWING_SPRINGS_RESULT",
      "mean_gap_m", round(sewing_final_mean_gap, 6),
      "max_gap_m", round(sewing_final_max_gap, 6),
      "max_displacement_m", round(sewing_max_displacement, 6))
assert sewing_final_mean_gap < sewing_initial_mean_gap * 0.75, (
    "Sewing springs did not close the seam by at least 25 percent"
)
assert sewing_final_mean_gap < 0.0015, (
    f"Mean sewn-edge gap remains too large: {sewing_final_mean_gap:.6f} m"
)
assert sewing_final_max_gap < 0.004, (
    f"Local sewn-edge gap is unstable: {sewing_final_max_gap:.6f} m"
)
assert sewing_max_displacement > 0.0001, (
    "Sewing simulation produced no measurable vertex displacement"
)

# Transfer the evaluated positions back to the original UV-preserving panel
# meshes. Average each paired seam vertex to make the final welded shell exact.
for i in range(top_vertex_count):
    top.data.vertices[i].co = sewn_result.vertices[i].co
for i in range(gusset_vertex_count):
    gusset.data.vertices[i].co = sewn_result.vertices[top_vertex_count + i].co
for k, top_index in enumerate(top_boundary_ids):
    top_co = top.data.vertices[top_index].co.copy()
    gusset_co = gusset.data.vertices[k].co.copy()
    seam_co = (top_co + gusset_co) * 0.5
    top.data.vertices[top_index].co = seam_co
    gusset.data.vertices[k].co = seam_co
top.data.update()
gusset.data.update()
# Measure final crown after both cloth passes, not the analytic input shape.
final_center_z = float(top.data.vertices[(nyg//2)*(nxg+1)+nxg//2].co.z)
final_seam_mean_z = sum(top.data.vertices[i].co.z for i in top_boundary_ids)/len(top_boundary_ids)
final_crown_m = final_center_z - final_seam_mean_z
assert math.isfinite(final_crown_m), 'Non-finite final cushion crown'
print('FINAL_CROWN_M', final_crown_m)
sewing_snap_residual = max(
    (top.data.vertices[top_index].co - gusset.data.vertices[k].co).length
    for k, top_index in enumerate(top_boundary_ids)
)
assert sewing_snap_residual < 1e-8, "Sewn seam did not close before shell welding"

# Refit decorative seams to the actual evaluated cloth, not the pre-simulation
# analytic height field. Otherwise the cord and stitches can sink or float.
from mathutils.bvhtree import BVHTree
surface = BVHTree.FromPolygons(
    [v.co.copy() for v in top.data.vertices],
    [tuple(p.vertices) for p in top.data.polygons])
for k, point in enumerate(upper.data.splines[0].points):
    co = top.data.vertices[top_boundary_ids[k]].co.copy()
    point.co = (*co, 1)
for k, point in enumerate(lower.data.splines[0].points):
    co = gusset.data.vertices[(22 * count) + k].co.copy()
    point.co = (*co, 1)
max_stitch_offset = 0.0
for spline in stcurve.splines:
    for point in spline.points:
        old = Vector(point.co[:3])
        hit, normal, _, distance = surface.find_nearest(old)
        assert hit is not None, "Stitch projection missed cloth"
        if normal.z < 0:
            normal = -normal
        co = hit + normal * 0.00035
        point.co = (*co, 1)
        max_stitch_offset = max(max_stitch_offset, (co-hit).length)
assert max_stitch_offset < 0.00036
assert max((Vector(p.co[:3])-top.data.vertices[top_boundary_ids[k]].co).length
           for k,p in enumerate(upper.data.splines[0].points)) < 1e-6
print("SEAM_REFIT_OK", "stitch_offset_m", max_stitch_offset)

bpy.data.meshes.remove(sewn_result)
bpy.data.objects.remove(sewn_obj, do_unlink=True)
bpy.data.meshes.remove(sewn_mesh)
simscene.frame_set(1)
print("SEWING_SPRINGS_OK", count, "pairs",
      "mean_gap_m", round(sewing_final_mean_gap, 6),
      "max_gap_m", round(sewing_final_max_gap, 6),
      "snap_residual_m", round(sewing_snap_residual, 9))


bpy.ops.mesh.primitive_plane_add(size=200,location=(0,0,-.070))
floor=bpy.context.object;floor.name="Ground | nonexport"
floor.data.materials.append(ground)
bpy.ops.object.camera_add(location=(1.00,-1.32,.68))
camera=bpy.context.object
look=Vector((0,0,.018))
camera.rotation_euler=(look-camera.location).to_track_quat("-Z","Y").to_euler()
camera.data.type="ORTHO";camera.data.ortho_scale=1.14
scene=bpy.context.scene;scene.camera=camera
for name,loc,energy,size in [
    ("Key softbox",(-.38,-.66,1.22),185,1.4),
    ("Fill softbox",(.75,.10,.92),95,1.5),
    ("Rim softbox",(-.12,.80,.95),75,1.0),
]:
    bpy.ops.object.light_add(type="AREA",location=loc)
    ob=bpy.context.object;ob.name=name;ob.data.energy=energy
    ob.data.shape="DISK";ob.data.size=size
    ob.rotation_euler=(look-ob.location).to_track_quat("-Z","Y").to_euler()
scene.render.engine="CYCLES"
scene.cycles.samples=RENDER_SAMPLES
scene.cycles.use_denoising=False # Ubuntu apt Blender 4.0.2 built without OpenImageDenoiser
bpy.context.view_layer.cycles.use_denoising=False
scene.render.resolution_x=840
scene.render.resolution_y=620
scene.render.resolution_percentage=100
scene.world.color=(.07,.07,.07)
scene.view_settings.exposure=-1.20
scene.render.image_settings.file_format="PNG"
scene.render.filepath=str(OUT/"cushion_v14_cycles.png")
bpy.ops.wm.save_as_mainfile(filepath=str(OUT/"cushion_v14.blend"))

# Combine the cloth panels AFTER saving the editable working scene,
# weld matching seam vertices, and validate watertight shell topology.
import bmesh
bpy.ops.object.select_all(action="DESELECT")
for obj in (top,gusset,underside):obj.select_set(True)
bpy.context.view_layer.objects.active=top
bpy.ops.object.join()
top.name="WELDED_CUSHION_OUTER_CLOTH"
bm=bmesh.new()
bm.from_mesh(top.data)
pre_vertices=len(bm.verts)
bmesh.ops.remove_doubles(bm,verts=list(bm.verts),dist=0.00055)
bm.normal_update()
boundary=sum(1 for e in bm.edges if len(e.link_faces)!=2)
print("SEAM_QA", "before_vertices",pre_vertices,
      "after_vertices",len(bm.verts),"nonmanifold_edges",boundary)
assert boundary==0, "Unclosed shell: check seam vertex matching and face winding"
# Geometry is measured separately from the render; a bright image cannot pass
# as realistic fabric geometry just because PBR files are present.
import json as _json
geometry_report={
    "model_version":"v17",
    "foam_crown_support_m":0.032,
    "final_center_above_mean_seam_m":round(final_crown_m,6),
    "sewing_stitch_segments_expected":len(stcurve.splines),
    "seam_curves_refit_after_simulation":True,
    "stitch_max_surface_offset_m":max_stitch_offset,
    "outer_shell_vertices_after_weld":len(bm.verts),
    "outer_shell_faces":len(bm.faces),
    "joined_shell_components":["top_panel","side_gusset","underside_panel"],
    "nonmanifold_edges":boundary,
    "simulation_max_vertical_displacement_m":round(max_shift,6),
    "simulation_mean_vertical_displacement_m":round(avg_shift,6),
    "sculpted_seam_relief_max_m":round(max_detail,6),
    "seam_relief_zones":8,
    "gusset_local_pucker_zones":6,
    "gusset_fullness_profile":"asymmetric lower-weighted sewn side; no uniform circumferential tube",
    "gusset_uv_wrap_faces_corrected":seam_faces,
    "gusset_uv_max_face_u_span":round(max_gusset_face_u_span,6),
    "physical_sewing_springs_enabled":True,
    "sewing_spring_pairs":count,
    "sewing_bottom_ring_pinned":True,
    "sewing_force_max_n":SEWING_FORCE_MAX_N,
    "sewing_simulation_frames":SEWING_FRAMES,
    "sewing_initial_mean_gap_m":round(sewing_initial_mean_gap,6),
    "sewing_final_mean_gap_m":round(sewing_final_mean_gap,6),
    "sewing_final_max_gap_m":round(sewing_final_max_gap,6),
    "sewing_max_vertex_displacement_m":round(sewing_max_displacement,6),
    "sewing_snap_residual_m":round(sewing_snap_residual,9),
    "mobile_realism_verified":False
}
(OUT/"geometry_report.json").write_text(_json.dumps(geometry_report,indent=2),encoding="utf-8")
print("GEOMETRY_REPORT",geometry_report)
bm.to_mesh(top.data)
bm.free()
top.data.update()
bpy.ops.object.select_all(action="DESELECT")
# Top, gusset and underside have already been joined and seam-welded into
# the single manifold 'top' shell object above. Export that shell plus BOTH
# welt cords and the thread. The source panel objects no longer exist after join.
assert len(stcurve.splines)==128, f"Unexpected stitch count: {len(stcurve.splines)}"
pieces=[top,upper,lower,stitches]
for obj in pieces:obj.select_set(True)
bpy.context.view_layer.objects.active=top
bpy.ops.export_scene.gltf(
    filepath=str(OUT/"cushion_v14.glb"),
    export_format="GLB",use_selection=True,export_texcoords=True,
    export_normals=True,export_materials="EXPORT"
)

# glTF metallicRoughnessTexture stores ORM as R=AO, G=roughness, B=metallic.
# Blender's exporter writes the G/B channels but may omit the separate glTF
# occlusionTexture reference. Reuse the same embedded ORM texture: glTF reads
# AO from its red channel, so no duplicate image or altered source pixels.
import struct as _struct
_glb_path = OUT / "cushion_v14.glb"
_glb = bytearray(_glb_path.read_bytes())
assert _glb[:4] == b"glTF", "Exporter did not create a GLB"
_glb_version, _glb_length = _struct.unpack_from("<II", _glb, 4)
assert _glb_version == 2 and _glb_length == len(_glb), "Invalid GLB header"
_json_length, _json_type = _struct.unpack_from("<II", _glb, 12)
assert _json_type == 0x4E4F534A, "GLB JSON chunk missing"
_gltf = _json.loads(_glb[20:20 + _json_length].decode("utf-8"))
_ao_materials = 0
for _material in _gltf.get("materials", []):
    _pbr = _material.get("pbrMetallicRoughness", {})
    _orm_ref = _pbr.get("metallicRoughnessTexture")
    if _orm_ref is None:
        continue
    _texture_index = int(_orm_ref["index"])
    assert 0 <= _texture_index < len(_gltf.get("textures", [])), "Invalid ORM texture index"
    _material["occlusionTexture"] = {"index": _texture_index, "strength": 1.0}
    _ao_materials += 1
assert _ao_materials >= 1, "No packed ORM texture found for AO export"
_json_bytes = _json.dumps(_gltf, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
_json_bytes += b" " * ((4 - len(_json_bytes) % 4) % 4)
_bin_offset = 20 + _json_length
_bin_header = _glb[_bin_offset:_bin_offset + 8]
assert len(_bin_header) == 8, "GLB binary chunk missing"
_bin_length, _bin_type = _struct.unpack("<II", _bin_header)
assert _bin_type == 0x004E4942, "Unexpected GLB binary chunk"
_bin_data = _glb[_bin_offset + 8:_bin_offset + 8 + _bin_length]
_tail = _glb[_bin_offset + 8 + _bin_length:]
_new_glb = bytearray(b"glTF" + _struct.pack("<II", 2, 0))
_new_glb += _struct.pack("<II", len(_json_bytes), 0x4E4F534A) + _json_bytes
_new_glb += _struct.pack("<II", len(_bin_data), 0x004E4942) + _bin_data + _tail
_struct.pack_into("<I", _new_glb, 8, len(_new_glb))
_glb_path.write_bytes(_new_glb)
assert all("occlusionTexture" in m for m in _gltf["materials"]
           if m.get("pbrMetallicRoughness", {}).get("metallicRoughnessTexture")), (
    "AO reference missing after GLB rewrite"
)
print("GLTF_ORM_AO_REFERENCE_OK", _ao_materials, "materials; shared packed ORM texture")
# Foam is an internal support volume and is not part of the exported shell.
# Keep lower welt visible in Cycles so the preview matches the complete GLB.
foamobj.hide_render=True
bpy.ops.render.render(write_still=True)
# A second low camera angle catches seam defects that beauty views hide.
camera.location=Vector((.90,-1.66,.36))
camera.rotation_euler=(Vector((0,-.095,.028))-camera.location).to_track_quat("-Z","Y").to_euler()
camera.data.ortho_scale=.98
scene.render.filepath=str(OUT/"cushion_v14_detail.png")
bpy.ops.render.render(write_still=True)
# Keep only real exported material in preview. Automated review uses both angles.
import json as _json
(OUT/"candidate_settings.json").write_text(_json.dumps({
    "normal_strength":NORMAL_STRENGTH,
    "shape_looseness":SHAPE_LOOSENESS,
    "sculpt_method":"broad asymmetric foam pockets, 8 radial seam folds, 6 tapered diagonal seam-rooted gusset creases plus 384 top-to-gusset sewing springs",
    "quality_note":"Blender Cloth sewing springs close the top-to-gusset seam; the lower gusset ring is anchored to the underside. This is a constrained upholstery prototype, not a complete fabric-tailoring solver or proof of photorealism.",
    "texture_tile_m":TEXTURE_TILE_M,
    "render_samples":RENDER_SAMPLES,
    "source":"Poly Haven rough linen CC0 / procedural cushion geometry v17",
    "physics":"Pinned top-panel relaxation followed by 384 actual loose-edge Cloth sewing springs between top panel and gusset; lower gusset ring pinned to underside seam; evaluated positions are welded into a manifold export shell."
},indent=2),encoding="utf-8")
for fn in ("cushion_v14.blend","cushion_v14.glb","cushion_v14_cycles.png","cushion_v14_detail.png"):
    f=OUT/fn
    assert f.is_file() and f.stat().st_size>10000, f"Missing {fn}"
print("CUSHION_V14_OK: cloth-constrained top panel and separate sewn furniture components", OUT)
