"""Compile the production join kernel without Android or a second formula."""
from pathlib import Path
import tempfile
import subprocess

source = (Path(__file__).resolve().parents[2] /
          'experiments/local_pathtracer/app/src/main/java/ru/zamer/pathtracer/ProjectPreviewMesh.java').read_text()
kernel = source[source.index('    private static final class End'):source.index('    private static void walls(')]
with tempfile.TemporaryDirectory() as folder:
    file = Path(folder) / "Test.java"
    file.write_text('''import java.util.*;
class Test {
''' + kernel + '''
static void eq(double a,double b){if(Math.abs(a-b)>1e-6)throw new AssertionError(a+" != "+b);}
public static void main(String[] args){
  End a=new End(1,0,100,1500,0,2700,0),b=new End(0,1,60,900,0,1500,1);
  List<End> pair=List.of(a,b);
  eq(slope(a,pair,800),.6);eq(slope(b,pair,800),-100./60);eq(slope(a,pair,1800),0);
  TreeSet<Double> levels=new TreeSet<>();cuts(levels,pair,a);eq(levels.first(),1500);
  End c=new End(-1,0,100,1500,0,2700,2);
  eq(slope(a,List.of(a,b,c),500),0);eq(slope(a,List.of(a,c),500),0);
  eq(shift(-100,.6,50,true),-60);eq(shift(100,.6,50,true),24);
  for(int deg=30;deg<=150;deg+=5){
    double t=Math.toRadians(deg);
    End d=new End(Math.cos(t),Math.sin(t),60,900,0,2700,3);
    List<End> j=List.of(a,d);
    double u=-100*slope(a,j,20),v=60*slope(d,j,20);
    eq(u,v*d.x-60*d.z);eq(-100,v*d.z+60*d.x);
  }
  System.out.println("25 angles, split heights, tee, straight and short pier passed");
}
}''')
    subprocess.run(["java", str(file)], check=True)
