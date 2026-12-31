"""Make a compact normal-map set in the disposable Android packaging tree.

Keep every base colour, texture coordinate, model and gallery render intact.
Run after desktop quality validation, before flutter build apk.
"""
from pathlib import Path
import numpy as np
from PIL import Image


def compact(path):
    with Image.open(path) as src:
        w, h = src.size
        if w < 2048 or src.mode != 'RGB':
            return 0
        pixels = np.asarray(src.resize((w // 2, h // 2), Image.Resampling.BOX), dtype=np.float32)
    pixels = pixels / 127.5 - 1
    length = np.linalg.norm(pixels, axis=2, keepdims=True)
    pixels /= np.maximum(length, 1.e-6)
    packed = Image.fromarray(np.clip(np.rint(pixels * 127.5 + 127.5), 0, 255).astype('uint8'))
    old = path.stat().st_size
    output = path.with_suffix('.tmp')
    packed.save(output, 'PNG', compress_level=7)
    saved = old - output.stat().st_size
    if saved <= 0:
        output.unlink()
        return 0
    output.replace(path)
    return saved


if __name__ == '__main__':
    base = Path(__file__).resolve().parents[1] / 'assets/textures/runtime_v4'
    print('Normal maps, bytes saved:', sum(compact(p) for p in base.glob('*_normal.png')))

