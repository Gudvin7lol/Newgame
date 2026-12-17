# S9
Experimental depth-grid triangulation and shared voxel vertices; no hole filling.
Each triangle requires three measured adjacent pixels, depth continuity, max edge 120mm and nondegenerate area. Duplicate triangle indices removed; final triangles rechecked after voxel averaging. Maximum 180k faces, 120k vertices. Binary PLY with vertex RGB and triangle indices. Preview samples 30k faces and depth sorts, not a hardware z-buffer; holes, overlapping surfaces and non-manifold edges may remain. Real device validation needed. This is vertex-color geometry, not phototextured or watertight mesh.
