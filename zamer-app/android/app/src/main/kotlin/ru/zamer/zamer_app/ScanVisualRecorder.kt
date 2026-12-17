package ru.zamer.zamer_app

import android.content.Context
import android.graphics.ImageFormat
import android.graphics.Rect
import android.graphics.YuvImage
import android.media.Image
import com.google.ar.core.*
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import kotlin.math.*

/** Opt-in, local-only keyframes. ARCore images are copied and closed on the GL thread;
 * JPEG encoding and file writes run on a bounded single worker. */
internal class ScanVisualRecorder(context:Context) {
    private val root=File(context.filesDir,"visual_scans").apply{mkdirs()}
    private val id=UUID.randomUUID().toString()
    private val work=File(root,".partial-$id").apply{mkdirs()}
    private val executor=Executors.newSingleThreadExecutor()
    private val pending=AtomicBoolean(false)
    private var sealed=false
    private var lastAttempt=0L
    private var previous:Pose?=null
    private var previousDepthTimestamp=-1L
    private val frames=JSONArray()
    private var bytes=0L
    @Volatile var count=0
        private set
    @Volatile var depthCount=0
        private set
    @Volatile var issue=""
        private set
    private data class Depth(val width:Int,val height:Int,val timestamp:Long,
        val raw:ByteArray,val confidence:ByteArray,val cpuCoords:FloatArray,val fresh:Boolean,val dense:ByteArray?)
    private data class Sample(val width:Int,val height:Int,val timestamp:Long,val nv21:ByteArray,
        val pose:Pose,val focal:FloatArray,val principal:FloatArray,val depth:Depth?)
    data class Result(val path:String?,val count:Int,val depthCount:Int,val error:String?)

    private fun copyPlane(image:Image,index:Int,w:Int,h:Int,bytesPerPixel:Int):ByteArray {
        val p=image.planes[index];val buffer=p.buffer.duplicate();val start=buffer.position()
        val out=ByteArray(w*h*bytesPerPixel)
        for(y in 0 until h)for(x in 0 until w){
            val offset=start+y*p.rowStride+x*p.pixelStride
            if(offset+bytesPerPixel>buffer.limit())throw IllegalStateException("Image stride")
            for(k in 0 until bytesPerPixel)out[(y*w+x)*bytesPerPixel+k]=buffer.get(offset+k)
        }
        return out
    }
    private fun depth(frame:Frame):Depth? {
        return try{
            frame.acquireRawDepthImage16Bits().use{d->
                frame.acquireRawDepthConfidenceImage().use{c->
                    if(d.width!=c.width||d.height!=c.height||d.timestamp!=c.timestamp||
                        d.width*d.height>1000000)return null
                    val input=floatArrayOf(0f,0f,1f,0f,0f,1f,1f,1f)
                    val output=FloatArray(8)
                    frame.transformCoordinates2d(Coordinates2d.TEXTURE_NORMALIZED,input,
                        Coordinates2d.IMAGE_PIXELS,output)
                    val fresh=d.timestamp!=previousDepthTimestamp
                    previousDepthTimestamp=d.timestamp
                    val dense=try{
                        frame.acquireDepthImage16Bits().use{full->
                            if(full.width==d.width&&full.height==d.height&&
                                abs(full.timestamp-frame.timestamp)<=100_000_000L)
                                copyPlane(full,0,full.width,full.height,2)else null
                        }
                    }catch(_:Exception){null}
                    Depth(d.width,d.height,d.timestamp,copyPlane(d,0,d.width,d.height,2),
                        copyPlane(c,0,c.width,c.height,1),output,fresh,dense)
                }
            }
        }catch(_:Exception){null}
    }
    fun capture(frame:Frame,origin:Anchor,depthEnabled:Boolean){
        if(sealed||count>=160||bytes>=120_000_000L||pending.get()||
            origin.trackingState!=TrackingState.TRACKING||frame.camera.trackingState!=TrackingState.TRACKING)return
        if(frame.timestamp-lastAttempt<450_000_000L)return
        lastAttempt=frame.timestamp
        if(root.usableSpace<250_000_000L){issue="Мало памяти для фото";return}
        val pose=origin.pose.inverse().compose(frame.camera.pose)
        val old=previous
        if(old!=null){
            val dist=sqrt((pose.tx()-old.tx()).pow(2)+(pose.ty()-old.ty()).pow(2)+(pose.tz()-old.tz()).pow(2))
            val a=pose.rotationQuaternion;val b=old.rotationQuaternion
            val angle=2*acos(abs(a.indices.sumOf{(a[it]*b[it]).toDouble()}).coerceIn(0.0,1.0))
            if(dist<0.09f&&angle<Math.toRadians(9.0))return
        }
        if(!pending.compareAndSet(false,true))return
        try{
            val sample=frame.acquireCameraImage().use{im->
                val w=im.width;val h=im.height
                if(im.format!=ImageFormat.YUV_420_888||w%2!=0||h%2!=0||w*h>8000000||
                    im.timestamp!=frame.timestamp)throw IllegalStateException("RGB frame mismatch")
                val intr=frame.camera.imageIntrinsics
                val dims=intr.imageDimensions
                if(dims[0]!=w||dims[1]!=h)throw IllegalStateException("RGB intrinsics mismatch")
                val y=copyPlane(im,0,w,h,1)
                val u=copyPlane(im,1,w/2,h/2,1);val v=copyPlane(im,2,w/2,h/2,1)
                val nv=ByteArray(w*h*3/2)
                y.copyInto(nv)
                for(i in u.indices){nv[y.size+i*2]=v[i];nv[y.size+i*2+1]=u[i]}
                Sample(w,h,im.timestamp,nv,pose,intr.focalLength,intr.principalPoint,
                    if(depthEnabled)depth(frame)else null)
            }
            executor.execute{
                try{write(sample);previous=sample.pose;issue=""}
                catch(e:Exception){issue="Фото: "+e.javaClass.simpleName}
                finally{pending.set(false)}
            }
        }catch(e:Exception){issue="RGB: "+e.javaClass.simpleName;pending.set(false)}
    }
    private fun write(s:Sample){
        val stem="frame_%04d".format(java.util.Locale.US,count)
        val jpg=File(work,"$stem.jpg")
        try{
            jpg.outputStream().use{
                if(!YuvImage(s.nv21,ImageFormat.NV21,s.width,s.height,null)
                    .compressToJpeg(Rect(0,0,s.width,s.height),92,it))throw IllegalStateException("JPEG")
            }
            val row=JSONObject().put("rgb",jpg.name).put("timestampNs",s.timestamp)
                .put("width",s.width).put("height",s.height)
                .put("fx",s.focal[0]).put("fy",s.focal[1]).put("cx",s.principal[0]).put("cy",s.principal[1])
                .put("translationM",JSONArray(s.pose.translation.toList()))
                .put("quaternionXYZW",JSONArray(s.pose.rotationQuaternion.toList()))
            var size=jpg.length()
            val d=s.depth
            if(d!=null){
                val raw=File(work,"$stem.depth16");val conf=File(work,"$stem.conf8")
                raw.writeBytes(d.raw);conf.writeBytes(d.confidence)
                size+=raw.length()+conf.length()
                val meta=JSONObject().put("file",raw.name).put("confidence",conf.name)
                    .put("width",d.width).put("height",d.height).put("timestampNs",d.timestamp)
                    .put("fresh",d.fresh).put("textureCornersToImagePixels",JSONArray(d.cpuCoords.toList()))
                d.dense?.let{
                    val file=File(work,"$stem.full16")
                    file.writeBytes(it);size+=file.length()
                    meta.put("denseFile",file.name)
                }
                row.put("depth",meta)
            }
            if(bytes+size>120_000_000L)throw IllegalStateException("Scan limit")
            frames.put(row);bytes+=size;count++
            if(d!=null)depthCount++
        }catch(e:Exception){
            work.listFiles()?.filter{it.name.startsWith(stem)}?.forEach{it.delete()}
            throw e
        }
    }
    /** Call on GL thread after capture stops; callback runs on worker. */
    fun finish(geometry:JSONObject,callback:(Result)->Unit){
        if(sealed)return
        sealed=true
        executor.execute{
            var output:File?=null
            try{
                if(count==0)throw IllegalStateException("Нет сохранённых фотографий")
                val manifest=JSONObject().put("schemaVersion",1).put("coordinateSystem","ARCore camera-to-floor; metres; +Y up, camera -Z forward")
                    .put("imageOrientation","native CPU image, not display rotated")
                    .put("depthEncoding","uint16 little endian axial millimetres; zero invalid; confidence uint8")
                    .put("depthCornerOrder","(0,0),(1,0),(0,1),(1,1)")
                    .put("frames",frames).put("geometry",geometry)
                File(work,"manifest.json").writeText(manifest.toString(2))
                val temp=File(root,"$id.zip.part");output=temp
                ZipOutputStream(temp.outputStream().buffered()).use{zip->
                    for(file in work.listFiles().orEmpty().filter{it.isFile}){
                        zip.putNextEntry(ZipEntry(file.name));file.inputStream().use{it.copyTo(zip)};zip.closeEntry()
                    }
                }
                val final=File(root,"$id.zip")
                if(!temp.renameTo(final))throw IllegalStateException("ZIP rename")
                output=null
                callback(Result(final.absolutePath,count,depthCount,null))
            }catch(e:Exception){output?.delete();callback(Result(null,count,depthCount,e.message?:e.javaClass.simpleName))}
            finally{work.deleteRecursively()}
        }
        executor.shutdown()
    }
    fun cancel(){
        if(sealed)return
        sealed=true
        executor.execute{work.deleteRecursively()}
        executor.shutdown()
    }
}
