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
        var r:Double,var g:Double,var b:Double,var n:Int)
    private const val voxel=0.025
    private const val limit=120000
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
    fun build(root:File,path:String):Map<String,Any> {
        val source=File(path).canonicalFile
        require(source.parentFile==root.canonicalFile&&source.extension=="zip"&&source.isFile)
        require(source.length()<=130_000_000L)
        val cells=HashMap<Key,Cell>()
        var used=0;var skipped=0;var saturated=false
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
                    val step=maxOf(1,ceil(sqrt(w*h/10000.0)).toInt())
                    var accepted=0
                    for(y in 0 until h step step)for(x in 0 until w step step){
                        val j=y*w+x;val confidence=conf[j].toInt() and 255
                        if(confidence<96)continue
                        val mm=(raw[j*2].toInt() and 255) or ((raw[j*2+1].toInt() and 255) shl 8)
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
                            cells[key]=Cell(p[0].toDouble(),p[1].toDouble(),p[2].toDouble(),
                                Color.red(color).toDouble(),Color.green(color).toDouble(),Color.blue(color).toDouble(),1)
                        }else{
                            val n=minOf(old.n+1,32)
                            old.x+=(p[0]-old.x)/n;old.y+=(p[1]-old.y)/n;old.z+=(p[2]-old.z)/n
                            old.r+=(Color.red(color)-old.r)/n;old.g+=(Color.green(color)-old.g)/n;old.b+=(Color.blue(color)-old.b)/n
                            old.n=n
                        }
                        accepted++
                    }
                    if(accepted>0)used++ else skipped++
                }finally{image.recycle()}
            }
        }
        require(cells.isNotEmpty()){"Нет подходящих RGB-D кадров. Повторите запись с Depth."}
        val output=File(root,source.nameWithoutExtension+".ply")
        val temp=File(root,source.nameWithoutExtension+".ply.part")
        try{
            DataOutputStream(temp.outputStream().buffered()).use{out->
                out.writeBytes("ply\nformat binary_little_endian 1.0\ncomment Zamer S8 metres Y up\nelement vertex ${cells.size}\nproperty float x\nproperty float y\nproperty float z\nproperty uchar red\nproperty uchar green\nproperty uchar blue\nend_header\n")
                for(c in cells.values){
                    out.writeInt(Integer.reverseBytes(c.x.toFloat().toRawBits()))
                    out.writeInt(Integer.reverseBytes(c.y.toFloat().toRawBits()))
                    out.writeInt(Integer.reverseBytes(c.z.toFloat().toRawBits()))
                    out.writeByte(c.r.roundToInt().coerceIn(0,255));out.writeByte(c.g.roundToInt().coerceIn(0,255));out.writeByte(c.b.roundToInt().coerceIn(0,255))
                }
            }
            if(!temp.renameTo(output))throw IllegalStateException("PLY rename")
        }finally{temp.delete()}
        return mapOf("path" to output.absolutePath,"points" to cells.size,"frames" to used,
            "skipped" to skipped,"saturated" to saturated)
    }
}
