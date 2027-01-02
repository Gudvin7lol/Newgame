"""Compile the production native decoder on the host and verify restored bytes."""
from pathlib import Path
import tempfile,subprocess
root=Path(__file__).resolve().parents[2] if Path(__file__).resolve().parents[1].name=='zamer-app' else Path(__file__).resolve().parents[1]
src=(root/'experiments/local_pathtracer/app/src/main/java/ru/zamer/pathtracer/ProjectGlb.java').read_text()
kernel=src[src.index('    interface ImageSource'):src.index('    private static float part')]
with tempfile.TemporaryDirectory() as work:
    path=Path(work)/'Verify.java'
    path.write_text('''import java.nio.*;import java.nio.file.*;import java.io.*;import java.security.*;
class Verify {
''' + kernel + '''
public static void main(String[] args)throws Exception{
    Path root=Path.of(args[0]);
    try(var files=Files.list(root.resolve("models/zamer_catalog"))){
        for(Path f:files.filter(x->x.toString().endsWith(".glb")).toList()){
            byte[] b=Files.readAllBytes(f);
            if(b[0]=='Z')b=restoreShared(b,n->Files.newInputStream(root.resolve("zamer157/shared/"+n)));
            System.out.println(f.getFileName()+" "+java.util.HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(b)));
        }
    }
}
}''')
    import json,sys
    base=Path(sys.argv[1])/'assets'
    lines=subprocess.check_output(['java',str(path),str(base)],text=True).splitlines()
    hashes=dict(line.split() for line in lines)
    items=json.loads((base/'zamer157/catalog.json').read_text())['items']
    assert len(items)==len(hashes)==157
    for item in items:
        assert hashes[Path(item['assetPath']).name]==item['glbSha256']
    print('157 native model hashes verified')
