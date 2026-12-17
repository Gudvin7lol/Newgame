package ru.zamer.zamer_app

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.opengl.Matrix
import android.view.View
import com.google.ar.core.Camera
import com.google.ar.core.Frame
import com.google.ar.core.Anchor
import com.google.ar.core.TrackingState
import com.google.ar.core.Plane
import com.google.ar.core.Pose
import kotlin.math.hypot

internal class ScanOverlay(context: Context): View(context) {
    data class Shape(val coordinates: FloatArray,val floor: Boolean)
    data class Marker(val x:Float,val y:Float,val label:String,val floor:Boolean)
    data class Scene(val shapes:List<Shape>,val feature:FloatArray,val depth:FloatArray,
        val markers:List<Marker>,val target:Boolean,val estimated:Boolean)
    private var scene=Scene(emptyList(),floatArrayOf(),floatArrayOf(),emptyList(),false,false)
    private val brush=Paint(Paint.ANTI_ALIAS_FLAG)
    fun update(value: Scene) { scene=value; invalidate() }
    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        for (shape in scene.shapes) {
            val p=Path()
            val xy=shape.coordinates
            if (xy.size<6) continue
            p.moveTo(xy[0]*width,xy[1]*height)
            for(i in 2 until xy.size step 2) p.lineTo(xy[i]*width,xy[i+1]*height)
            p.close()
            brush.color=if(shape.floor) 0x335CE0A8 else 0x3358B8FF
            brush.style=Paint.Style.FILL
            canvas.drawPath(p,brush)
            brush.color=if(shape.floor) 0xCC5CE0A8.toInt() else 0xCC58B8FF.toInt()
            brush.style=Paint.Style.STROKE
            brush.strokeWidth=3f
            canvas.drawPath(p,brush)
        }
        fun dots(points:FloatArray,color:Int,r:Float){
            brush.color=color;brush.style=Paint.Style.FILL
            for(i in points.indices step 2) canvas.drawCircle(points[i]*width,points[i+1]*height,r,brush)
        }
        dots(scene.feature,0xBBFFE09A.toInt(),2.3f)
        dots(scene.depth,0xE66CF6CB.toInt(),3.0f)
        for(m in scene.markers){
            val x=m.x*width;val y=m.y*height
            brush.style=Paint.Style.FILL
            brush.color=if(m.floor)0xFF64E9B1.toInt() else 0xFFFFDB90.toInt()
            canvas.drawCircle(x,y,10f,brush)
            brush.color=0xFF142522.toInt();canvas.drawCircle(x,y,4f,brush)
            brush.textSize=30f;brush.color=0xEE142522.toInt()
            canvas.drawRoundRect(x+14,y-28,x+28+brush.measureText(m.label),y+9,8f,8f,brush)
            brush.color=0xFFFFFFFF.toInt();canvas.drawText(m.label,x+20,y,brush)
        }
        brush.style=Paint.Style.STROKE;brush.strokeWidth=3f
        brush.color=if(!scene.target)0xFFE0E6E6.toInt() else if(scene.estimated)0xFFFFCB73.toInt() else 0xFF62E5B0.toInt()
        canvas.drawCircle(width/2f,height/2f,25f,brush)
        brush.style=Paint.Style.FILL
    }
    companion object {
        private fun worldVertices(plane: Plane): List<FloatArray> {
            val buffer=plane.polygon.duplicate()
            buffer.rewind()
            val out=ArrayList<FloatArray>()
            while(buffer.remaining()>=2) {
                val x=buffer.get();val z=buffer.get()
                out.add(plane.centerPose.transformPoint(floatArrayOf(x,0f,z)))
            }
            return out
        }
        fun project(frame:Frame,planes:List<Plane>,origin:Anchor?,corners:List<Anchor>,
            cloud:FloatArray,target:ScanFloorTarget.Target?):Scene{
            val camera=frame.camera
            val view=FloatArray(16);val projection=FloatArray(16);val vp=FloatArray(16)
            camera.getViewMatrix(view,0);camera.getProjectionMatrix(projection,0,0.05f,30f)
            Matrix.multiplyMM(vp,0,projection,0,view,0)
            val clip=FloatArray(4)
            fun screen(v:FloatArray):FloatArray?{
                Matrix.multiplyMV(clip,0,vp,0,floatArrayOf(v[0],v[1],v[2],1f),0)
                if(clip[3]<0.05f)return null
                val x=(clip[0]/clip[3]+1f)*0.5f;val y=(1f-clip[1]/clip[3])*0.5f
                if(x !in 0f..1f||y !in 0f..1f)return null
                return floatArrayOf(x,y)
            }
            fun polygon(vertices:List<FloatArray>):FloatArray{
                val clips=vertices.map{v->FloatArray(4).also{
                    Matrix.multiplyMV(it,0,vp,0,floatArrayOf(v[0],v[1],v[2],1f),0)
                }}
                if(clips.size<3)return floatArrayOf()
                val clipped=ArrayList<FloatArray>();var a=clips.last()
                for(b in clips){
                    val ai=a[3]>=0.08f;val bi=b[3]>=0.08f
                    if(ai!=bi){
                        val t=(0.08f-a[3])/(b[3]-a[3])
                        clipped.add(FloatArray(4){i->a[i]+t*(b[i]-a[i])})
                    }
                    if(bi)clipped.add(b)
                    a=b
                }
                return clipped.flatMap{v->listOf(((v[0]/v[3]+1f)*0.5f).coerceIn(-4f,5f),
                    ((1f-v[1]/v[3])*0.5f).coerceIn(-4f,5f))}.toFloatArray()
            }
            val shapes=planes.take(40).mapNotNull{plane->
                val xy=polygon(worldVertices(plane))
                if(xy.size<6)null else Shape(xy,plane.type==Plane.Type.HORIZONTAL_UPWARD_FACING)
            }
            val features=ArrayList<Float>()
            try{
                frame.acquirePointCloud().use{pc->
                    val b=pc.points.duplicate();b.rewind()
                    val step=maxOf(1,b.remaining()/4/800);var i=0
                    while(b.remaining()>=4){
                        val x=b.get();val y=b.get();val z=b.get();val confidence=b.get()
                        if(i++%step==0&&confidence>=0.25f)screen(floatArrayOf(x,y,z))?.let{
                            features.add(it[0]);features.add(it[1])
                        }
                    }
                }
            }catch(_:Exception){}
            val depth=ArrayList<Float>()
            val pose=origin?.takeIf{it.trackingState==TrackingState.TRACKING}?.pose
            if(pose!=null)for(i in cloud.indices step 3){
                if(i+2>=cloud.size)break
                val world=pose.transformPoint(floatArrayOf(cloud[i]/1000,cloud[i+1]/1000,cloud[i+2]/1000))
                screen(world)?.let{depth.add(it[0]);depth.add(it[1])}
            }
            val markers=ArrayList<Marker>()
            if(pose!=null)screen(pose.translation)?.let{markers.add(Marker(it[0],it[1],"ПОЛ",true))}
            corners.forEachIndexed{i,anchor->
                if(anchor.trackingState==TrackingState.TRACKING)screen(anchor.pose.translation)?.let{
                    markers.add(Marker(it[0],it[1],"Угол ${i+1}",false))
                }
            }
            return Scene(shapes,features.toFloatArray(),depth.toFloatArray(),markers,target!=null,target?.estimated==true)
        }
        // Observed plane polygon extent, not invented depth points.
        // Payload: x1,z1,x2,z2,vertical span, each mm.
        fun wallSegments(planes: List<Plane>,origin: Pose): DoubleArray {
            val data=ArrayList<Double>()
            for(plane in planes.take(40)){
                val pts=worldVertices(plane).map { origin.transformPoint(it) }
                if(pts.size<3)continue
                val low=pts.minOf { it[1] }
                val high=pts.maxOf { it[1] }
                if(high-low<0.7f)continue
                val center=origin.transformPoint(plane.centerPose.translation)
                if(center[1]<0.15f||center[1]>4.5f)continue
                var a=pts.first();var b=a;var best=0.0
                for(i in pts.indices)for(j in i+1 until pts.size){
                    val d=hypot((pts[i][0]-pts[j][0]).toDouble(),(pts[i][2]-pts[j][2]).toDouble())
                    if(d>best){best=d;a=pts[i];b=pts[j]}
                }
                if(best<0.75)continue
                data.add(a[0].toDouble()*1000);data.add(a[2].toDouble()*1000)
                data.add(b[0].toDouble()*1000);data.add(b[2].toDouble()*1000)
                data.add((high-low).toDouble()*1000)
            }
            return data.toDoubleArray()
        }
    }
}
