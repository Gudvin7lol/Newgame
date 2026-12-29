"""Reassemble verified R3.1 assets before flutter pub get."""
from pathlib import Path
from hashlib import sha256
import json, tempfile, zipfile, shutil
folder = Path(__file__).resolve().parent
app = folder.parents[1]
items = json.loads((app / 'assets/zamer157/catalog.json').read_text())['items']
expected = {r[k] for r in items for k in ('assetPath','photo','thumbnail')}
assert len({r['id'] for r in items}) == 157 and len(expected) == 471
with tempfile.TemporaryFile() as temp:
    digest = sha256()
    for part in sorted(folder.glob('pack.*')):
        data = part.read_bytes()
        digest.update(data)
        temp.write(data)
    if digest.hexdigest() != 'aa1250ba5f0d4953c5342ebf09db415b6267de923e288daad9d8e96cb2a792dd':
        raise ValueError('Damaged R3.1 bundle')
    with zipfile.ZipFile(temp) as z:
        if set(z.namelist()) != expected: raise ValueError('Mismatched catalog')
        z.extractall(app)
for row in items:
    if sha256((app/row['assetPath']).read_bytes()).hexdigest() != row['glbSha256']:
        raise ValueError(row['id'])
assert set((app/'assets/models').rglob('*.glb')) == {app/r['assetPath'] for r in items}
print('R3.1 verified 157 GLB and 314 WebP')
