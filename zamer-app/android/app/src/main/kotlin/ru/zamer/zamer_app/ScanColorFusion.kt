package ru.zamer.zamer_app

import android.graphics.BitmapFactory
import android.graphics.Color
import com.google.ar.core.Pose
import org.json.JSONObject
import java.io.File
import java.io.DataOutputStream
import java.util.zip.ZipFile
import kotlin.math.*

/** Offline RGB-D fusion. Input is a private S7 archive; no network or guessed geometry. */
internal object ScanColorFusion {
    private data class Key(val x:Int,val y:Int,val z:Int)
    private data class Cell(var x:Double,var y:Double,var z:Double,
        var r:Double,var g:Double,var b:Double,var n:Int,val index:Int)
    private data class Face(val a:Int,val b:Int,val c:Int,val frame:Int=-1,val uv:FloatArray?=null,val quality:Double=0.0)
    private data class FaceKey(val a:Int,val b:Int,val c:Int)
    private const val faceLimit=180000
    private const val voxel=0.025
    private const val limit=120000
    private fun validTriangle(a:Cell,b:Cell,c:Cell):Boolean{
        fun d(p:Cell,q:Cell)=(p.x-q.x).pow(2)+(p.y-q.y).pow(2)+(p.z-q.z).pow(2)
        val ab=d(a,b);val bc=d(b,c);val ca=d(c,a)
        if(maxOf(ab,bc,ca)>0.12*0.12||minOf(ab,bc,ca)<0.003*0.003)return false
        val ux=b.x-a.x;val uy=b.y-a.y;val uz=b.z-a.z
        val vx=c.x-a.x;val vy=c.y-a.y;val vz=c.z-a.z
        val cross=(uy*vz-uz*vy).pow(2)+(uz*vx-ux*vz).pow(2)+(ux*vy-uy*vx).pow(2)
        return cross>1e-10 && cross/(maxOf(ab,bc,ca).pow(2))>0.0025
    }
    private fun read(zip:ZipFile,name:String,max:Int):ByteArray {
        require(name.matches(Regex("[A-Za-z0-9_.-]+")))
        val e=zip.getEntry(name)?:throw IllegalArgumentException("Нет файла $name")
        require(e.size in 0..max.toLong())
        return zip.getInputStream(e).use{input->
            val out=java.io.ByteArrayOutputStream()
            val buffer=ByteArray(8192)
            while(true){val n=input.read(buffer);if(n<0)break
                require(out.size()+n<=max);out.write(buffer,0,n)}
            out.toByteArray()
        }
    }
    fun build(root:File,path:String,mesh:Boolean=false,textured:Boolean=false):Map<String,Any> {
        val source=File(path).canonicalFile
        require(source.parentFile==root.canonicalFile&&source.extension=="zip"&&source.isFile)
        require(source.length()<=130_000_000L)
        val cells=LinkedHashMap<Key,Cell>()
        val faces=ArrayList<Face>()
        val faceKeys=HashMap<FaceKey,Int>()
        val imageNames=HashMap<Int,String>()
        val vertices=ArrayList<Cell>()
        var used=0;var skipped=0;var saturated=false;var denseFrames=0;var estimatedSamples=0
        ZipFile(source).use{zip->
            val manifest=JSONObject(String(read(zip,"manifest.json",4_000_000),Charsets.UTF_8))
            require(manifest.getInt("schemaVersion")==1)
            val frames=manifest.getJSONArray("frames")
            require(frames.length()<=160)
            val seen=HashSet<Long>()
            for(i in 0 until frames.length()){
                val f=frames.getJSONObject(i)
                val d=f.optJSONObject("depth")
                if(d==null||!d.optBoolean("fresh")||!seen.add(d.getLong("timestampNs"))){skipped++;continue}
                val w=d.getInt("width");val h=d.getInt("height")
                require(w in 1..2000&&h in 1..2000&&w*h<=1000000)
                val raw=read(zip,d.getString("file"),w*h*2)
                val conf=read(zip,d.getString("confidence"),w*h)
                require(raw.size==w*h*2&&conf.size==w*h)
                val full=if(mesh&&d.has("denseFile"))read(zip,d.getString("denseFile"),w*h*2)else null
                if(full!=null)require(full.size==w*h*2)
                if(full!=null)denseFrames++
                fun mmAt(data:ByteArray,j:Int)=(data[j*2].toInt() and 255) or ((data[j*2+1].toInt() and 255) shl 8)
                // Dense depth is a visual estimate. Reject samples with local discontinuities
                // or contradictory high-confidence raw measurements.
                fun visualDepth(x:Int,y:Int):Int{
                    val j=y*w+x;val rawMm=mmAt(raw,j)
                    if((conf[j].toInt() and 255)>=96&&rawMm in 250..6000)return rawMm
                    val dense=full?:return 0
                    val mm=mmAt(dense,j)
                    if(mm !in 250..6000)return 0
                    var smooth=0;var support=0;var contradictory=0
                    val tolerance=maxOf(55,mm/25).coerceAtMost(120)
                    for(yy in maxOf(0,y-3)..minOf(h-1,y+3) step 2)
                        for(xx in maxOf(0,x-3)..minOf(w-1,x+3) step 2){
                            val k=yy*w+xx;val v=mmAt(dense,k)
                            if(v in 250..6000&&abs(v-mm)<=tolerance)smooth++
                            val r=mmAt(raw,k)
                            if((conf[k].toInt() and 255)>=96&&r in 250..6000){
                                if(abs(r-mm)<=tolerance)support++ else contradictory++
                            }
                        }
                    if(smooth<4||contradictory>support)return 0
                    // No raw support nearby: retain only smooth dense visual surface,
                    // never feed these estimates into measurement geometry.
                    estimatedSamples++
                    return mm
                }
                val rgb=read(zip,f.getString("rgb"),12_000_000)
                val bounds=BitmapFactory.Options().apply{inJustDecodeBounds=true}
                BitmapFactory.decodeByteArray(rgb,0,rgb.size,bounds)
                require(bounds.outWidth==f.getInt("width")&&bounds.outHeight==f.getInt("height")&&
                    bounds.outWidth in 1..5000&&bounds.outHeight in 1..5000&&bounds.outWidth*bounds.outHeight<=8000000)
                val image=BitmapFactory.decodeByteArray(rgb,0,rgb.size)?:throw IllegalArgumentException("JPEG")
                try{
                    val fx=f.getDouble("fx");val fy=f.getDouble("fy")
                    val cx=f.getDouble("cx");val cy=f.getDouble("cy")
                    require(fx>0&&fy>0&&listOf(fx,fy,cx,cy).all{it.isFinite()})
                    val t=f.getJSONArray("translationM");val q=f.getJSONArray("quaternionXYZW")
                    val tr=FloatArray(3){t.getDouble(it).toFloat()}
                    val quat=FloatArray(4){q.getDouble(it).toFloat()}
                    require(tr.all{it.isFinite()}&&quat.all{it.isFinite()}&&abs(quat.sumOf{(it*it).toDouble()}-1)<0.02)
                    val pose=Pose(tr,quat)
                    val m=d.getJSONArray("textureCornersToImagePixels")
                    val uv=DoubleArray(8){m.getDouble(it)}
                    require(uv.all{it.isFinite()})
                    val step=maxOf(1,ceil(sqrt(w*h/(if(mesh)30000.0 else 10000.0))).toInt())
                    var accepted=0
                    val gw=(w+step-1)/step;val gh=(h+step-1)/step
                    val ids=if(mesh)IntArray(gw*gh){-1}else IntArray(0)
                    val depths=if(mesh)IntArray(gw*gh)else IntArray(0)
                    val tex=if(textured)FloatArray(gw*gh*2)else FloatArray(0)
                    val reliability=if(textured)FloatArray(gw*gh)else FloatArray(0)
                    if(textured)imageNames[i]=f.getString("rgb")
                    for(y in 0 until h step step)for(x in 0 until w step step){
                        val j=y*w+x;val confidence=conf[j].toInt() and 255
                        if(!mesh&&confidence<96)continue
                        val mm=if(mesh)visualDepth(x,y)else mmAt(raw,j)
                        if(mm !in 250..6000)continue
                        val u=(x+0.5)/w;val v=(y+0.5)/h
                        fun coord(k:Int)=uv[k]*(1-u)*(1-v)+uv[k+2]*u*(1-v)+uv[k+4]*(1-u)*v+uv[k+6]*u*v
                        val px=coord(0);val py=coord(1)
                        if(px<0||py<0||px>=image.width||py>=image.height)continue
                        val z=mm/1000.0
                        val p=pose.transformPoint(floatArrayOf(((px-cx)*z/fx).toFloat(),
                            (-(py-cy)*z/fy).toFloat(),-z.toFloat()))
                        if(p.any{!it.isFinite()||abs(it)>30f})continue
                        val key=Key(floor(p[0]/voxel).toInt(),floor(p[1]/voxel).toInt(),floor(p[2]/voxel).toInt())
                        val color=image.getPixel(px.toInt(),py.toInt())
                        val old=cells[key]
                        if(old==null){
                            if(cells.size>=limit){saturated=true;continue}
                            val cell=Cell(p[0].toDouble(),p[1].toDouble(),p[2].toDouble(),
                                Color.red(color).toDouble(),Color.green(color).toDouble(),Color.blue(color).toDouble(),1,vertices.size)
                            cells[key]=cell;vertices.add(cell)
                        }else{
                            val n=minOf(old.n+1,32)
                            old.x+=(p[0]-old.x)/n;old.y+=(p[1]-old.y)/n;old.z+=(p[2]-old.z)/n
                            old.r+=(Color.red(color)-old.r)/n;old.g+=(Color.green(color)-old.g)/n;old.b+=(Color.blue(color)-old.b)/n
                            old.n=n
                        }
                        if(mesh){
                            val k=(y/step)*gw+x/step
                            ids[k]=cells.getValue(key).index;depths[k]=mm
                            if(textured){
                                tex[k*2]=(px/image.width).toFloat()
                                tex[k*2+1]=(1.0-py/image.height).toFloat()
                                reliability[k]=if(confidence>=96)confidence/255f else 0.25f
                            }
                        }
                        accepted++
                    }
                    if(mesh){
                        val iFrame=i
                        fun tri(i:Int,j:Int,k:Int){
                            // Existing faces may receive better photo observations even at the cap.
                            val a=ids[i];val b=ids[j];val c=ids[k]
                            if(a<0||b<0||c<0||a==b||b==c||a==c)return
                            val lo=minOf(depths[i],depths[j],depths[k]);val hi=maxOf(depths[i],depths[j],depths[k])
                            if(hi-lo>maxOf(45.0,lo*0.035).coerceAtMost(110.0))return
                            if(!validTriangle(vertices[a],vertices[b],vertices[c]))return
                            val key=FaceKey(minOf(a,b,c),a+b+c-minOf(a,b,c)-maxOf(a,b,c),maxOf(a,b,c))
                            val existing=faceKeys[key]
                            if(existing==null&&faces.size>=faceLimit){saturated=true;return}
                            if(!textured){
                                if(existing==null){faceKeys[key]=faces.size;faces.add(Face(a,b,c))}
                                return
                            }
                            val ax=tex[i*2];val ay=tex[i*2+1];val bx=tex[j*2];val by=tex[j*2+1];val cx=tex[k*2];val cy=tex[k*2+1]
                            val area=abs((bx-ax)*(cy-ay)-(by-ay)*(cx-ax)).toDouble()*image.width*image.height
                            val quality=area*(reliability[i]+reliability[j]+reliability[k])/3.0
                            if(quality<0.5)return
                            val face=Face(a,b,c,iFrame,floatArrayOf(ax,ay,bx,by,cx,cy),quality)
                            if(existing==null){faceKeys[key]=faces.size;faces.add(face)}
                            else if(quality>faces[existing].quality*1.1)faces[existing]=face
                        }
                        for(y in 0 until gh-1)for(x in 0 until gw-1){
                            val a=y*gw+x;val b=a+1;val c=a+gw;val d=c+1
                            if(ids[a]>=0&&ids[b]>=0&&ids[c]>=0&&ids[d]>=0){
                                if(abs(depths[a]-depths[d])<=abs(depths[b]-depths[c])){tri(a,c,d);tri(a,d,b)}
                                else{tri(a,c,b);tri(b,c,d)}
                            }else{
                                if(ids[a]<0)tri(b,c,d)
                                else if(ids[b]<0)tri(a,c,d)
                                else if(ids[c]<0)tri(a,d,b)
                                else if(ids[d]<0)tri(a,c,b)
                            }
                        }
                    }
                    if(accepted>0)used++ else skipped++
                }finally{image.recycle()}
            }
        }
        require(cells.isNotEmpty()){"Нет подходящих RGB-D кадров. Повторите запись с Depth."}
        val validFaces=if(mesh)faces.filter{validTriangle(vertices[it.a],vertices[it.b],vertices[it.c])}else emptyList()
        if(mesh)require(validFaces.isNotEmpty()){"Недостаточно соседних измерений для сетки"}
        if(textured)return writeTextured(root,source,vertices,validFaces,imageNames,used,skipped,saturated)
        val suffix=if(mesh)"_mesh.ply" else ".ply"
        val output=File(root,source.nameWithoutExtension+suffix)
        val temp=File(root,source.nameWithoutExtension+suffix+".part")
        try{
            DataOutputStream(temp.outputStream().buffered()).use{out->
                out.writeBytes("ply\nformat binary_little_endian 1.0\ncomment Zamer metres Y up\nelement vertex ${vertices.size}\nproperty float x\nproperty float y\nproperty float z\nproperty uchar red\nproperty uchar green\nproperty uchar blue\n"+
                    (if(mesh)"element face ${validFaces.size}\nproperty list uchar int vertex_indices\n" else "")+"end_header\n")
                for(c in vertices){
                    out.writeInt(Integer.reverseBytes(c.x.toFloat().toRawBits()))
                    out.writeInt(Integer.reverseBytes(c.y.toFloat().toRawBits()))
                    out.writeInt(Integer.reverseBytes(c.z.toFloat().toRawBits()))
                    out.writeByte(c.r.roundToInt().coerceIn(0,255));out.writeByte(c.g.roundToInt().coerceIn(0,255));out.writeByte(c.b.roundToInt().coerceIn(0,255))
                }
                for(f in validFaces){
                    out.writeByte(3)
                    out.writeInt(Integer.reverseBytes(f.a));out.writeInt(Integer.reverseBytes(f.b));out.writeInt(Integer.reverseBytes(f.c))
                }
            }
            if(!temp.renameTo(output))throw IllegalStateException("PLY rename")
        }finally{temp.delete()}
        return mapOf("path" to output.absolutePath,"points" to cells.size,"frames" to used,
            "skipped" to skipped,"saturated" to saturated,"faces" to validFaces.size,"denseFrames" to denseFrames,"estimatedSamples" to estimatedSamples)
    }
    /** Each triangle uses one actual camera observation; textures are not synthesized. */
    private fun writeTextured(root:File,source:File,vertices:List<Cell>,faces:List<Face>,
        images:Map<Int,String>,used:Int,skipped:Int,saturated:Boolean):Map<String,Any>{
        require(faces.isNotEmpty()&&faces.all{it.uv!=null&&it.frame in images})
        val output=File(root,source.nameWithoutExtension+"_textured.zip")
        val temp=File(root,output.name+".part")
        val groups=faces.groupBy{it.frame}.toSortedMap()
        fun material(i:Int)="photo_"+i.toString().padStart(4,'0')
        try{
            java.util.zip.ZipOutputStream(temp.outputStream().buffered()).use{zip->
                fun entry(name:String,write:(java.io.Writer)->Unit){
                    zip.putNextEntry(java.util.zip.ZipEntry(name))
                    val writer=java.io.OutputStreamWriter(zip,Charsets.UTF_8).buffered()
                    write(writer);writer.flush();zip.closeEntry()
                }
                entry("apartment.obj"){w->
                    w.write("# Zamer S10, metres, Y up. Source-view projected UV.\nmtllib apartment.mtl\n")
                    for(v in vertices)w.write("v ${v.x.toFloat()} ${v.y.toFloat()} ${v.z.toFloat()}\n")
                    // OBJ UV indices are independent of welded spatial vertices.
                    for(group in groups.values)for(f in group){
                        val uv=f.uv!!
                        for(k in 0..2)w.write("vt ${uv[k*2]} ${uv[k*2+1]}\n")
                    }
                    var uvIndex=1
                    for((i,group)in groups){
                        w.write("usemtl ${material(i)}\n")
                        for(f in group){
                            w.write("f ${f.a+1}/$uvIndex ${f.b+1}/${uvIndex+1} ${f.c+1}/${uvIndex+2}\n")
                            uvIndex+=3
                        }
                    }
                }
                entry("apartment.mtl"){w->
                    for(i in groups.keys)w.write("newmtl ${material(i)}\nKa 0 0 0\nKd 1 1 1\nKs 0 0 0\nillum 1\nmap_Kd textures/${material(i)}.jpg\n\n")
                }
                ZipFile(source).use{input->
                    for(i in groups.keys){
                        val bytes=read(input,images.getValue(i),12_000_000)
                        zip.putNextEntry(java.util.zip.ZipEntry("textures/${material(i)}.jpg"))
                        zip.write(bytes);zip.closeEntry()
                    }
                }
                entry("README.txt"){it.write("Zamer S10. Unpack all files together, open apartment.obj in Blender. Metres, Y-up. Textures are original camera frames; seams, exposure differences and drift may remain. Do not use for verified measurement.\n")}
            }
            if(!temp.renameTo(output))throw IllegalStateException("Texture ZIP rename")
        }finally{temp.delete()}
        return mapOf("path" to output.absolutePath,"points" to vertices.size,"faces" to faces.size,
            "textures" to groups.size,"frames" to used,"skipped" to skipped,"saturated" to saturated)
    }

}
