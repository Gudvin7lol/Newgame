"""Build a Y-up, metre-scale GLB from the existing Zamer catalog."""
from pathlib import Path
import numpy as np
import trimesh
from trimesh.visual.material import PBRMaterial
from trimesh.visual.texture import TextureVisuals

HERE = Path(__file__).resolve().parent
CATALOG = HERE.parents[1] / "zamer-app/assets/models/zamer_catalog"
scene = trimesh.Scene()

def box(name, size, pos, color, roughness=0.8, metallic=0.0):
    mesh = trimesh.creation.box(extents=size)
    mesh.visual = TextureVisuals(material=PBRMaterial(
        baseColorFactor=[*color, 255], roughnessFactor=roughness,
        metallicFactor=metallic))
    mesh.apply_translation(pos)
    scene.add_geometry(mesh, node_name=name, geom_name=name)

# Cutaway room: finished internal extents 5 x 4 x 2.7 m.
box("slab", [5, .12, 4], [0, -.065, 0], [100, 91, 83])
rng = np.random.default_rng(42)
for row in range(20):
    offset = 0 if row % 2 == 0 else .6
    edges = sorted(set([-2.5, 2.5] + [
        x for x in np.arange(-2.5 + offset, 2.5, 1.2) if -2.5 < x < 2.5
    ]))
    for j, (a, b) in enumerate(zip(edges, edges[1:])):
        shade = int(rng.integers(-12, 13))
        box(f"oak_{row}_{j}", [b-a-.002, .005, .198],
            [(a+b)/2, -.0025, -1.9+row*.2],
            [157+shade, 118+shade, 80+shade], .6)
wall = [218, 209, 195]
# Rear wall contains a 1.8 x 1.4 metre window opening.
box("rear_left", [1.6, 2.7, .15], [-1.7, 1.35, -2.075], wall)
box("rear_right", [1.6, 2.7, .15], [1.7, 1.35, -2.075], wall)
box("rear_sill", [1.8, .85, .15], [0, .425, -2.075], wall)
box("rear_head", [1.8, .45, .15], [0, 2.475, -2.075], wall)
for x in [-.88, 0, .88]:
    box(f"window_v_{x}", [.04, 1.4, .08], [x, 1.55, -2.075], [55,57,58], .4)
for y in [.87, 2.23]:
    box(f"window_h_{y}", [1.8, .04, .08], [0, y, -2.075], [55,57,58], .4)
# Left wall with a 0.9 x 2.1 m doorway.
box("left_rear", [.15, 2.7, 2.5], [-2.575, 1.35, -.75], wall)
box("left_front", [.15, 2.7, .6], [-2.575, 1.35, 1.7], wall)
box("door_header", [.15, .6, .9], [-2.575, 2.4, .95], wall)

def furniture(asset, size, x, z, angle=0):
    source = trimesh.load(CATALOG / (asset + ".glb"), force="scene", process=False)
    bounds = source.bounds
    assert np.all(source.extents > 0), asset
    center = (bounds[0] + bounds[1])/2
    center[1] = bounds[0,1]
    normalise = np.diag([*(np.asarray(size)/source.extents), 1.])
    translate = trimesh.transformations.translation_matrix(-center)
    rotate = trimesh.transformations.rotation_matrix(angle, [0, 1, 0])
    place = trimesh.transformations.translation_matrix([x, 0, z])
    for i, node in enumerate(source.graph.nodes_geometry):
        transform, geometry = source.graph[node]
        mesh = source.geometry[geometry].copy()
        mesh.apply_transform(place @ rotate @ normalise @ translate @ transform)
        scene.add_geometry(mesh, node_name=f"{asset}_{i}", geom_name=f"{asset}_{i}")

furniture("sofa-3", [2.2,.85,.9], -.8,-1.36)
furniture("armchair", [.85,.9,.85], 1.55,-.15, -.5)
furniture("table-rect", [1.4,.75,.8], -.65,.35)
furniture("wardrobe-2", [1,2.2,.6], 1.85,-1.6)
output = HERE / "assets/room.glb"
output.parent.mkdir(exist_ok=True)
output.write_bytes(scene.export(file_type="glb"))
check = trimesh.load(output, force="scene")
assert len(check.geometry) >= 100
assert np.isfinite(check.bounds).all()
print(f"{output}: {len(check.geometry)} meshes; bounds {check.bounds.tolist()}; {output.stat().st_size} bytes")
