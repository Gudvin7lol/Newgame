package ru.zamer.zamer_app

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.opengl.Matrix
import android.view.View
import com.google.ar.core.Camera
import com.google.ar.core.Plane
import com.google.ar.core.Pose
import kotlin.math.hypot

internal class ScanOverlay(context: Context): View(context) {
    data class Shape(val coordinates: FloatArray,val floor: Boolean)
    private var shapes: List<Shape> = emptyList()
    private val brush=Paint(Paint.ANTI_ALIAS_FLAG)
    fun update(value: List<Shape>) { shapes=value; invalidate() }
    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        for (shape in shapes) {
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
        fun project(camera: Camera,planes: List<Plane>,w: Int,h: Int): List<Shape> {
            if(w<=0||h<=0)return emptyList()
            val view=FloatArray(16);val projection=FloatArray(16);val vp=FloatArray(16)
            camera.getViewMatrix(view,0)
            camera.getProjectionMatrix(projection,0,0.05f,30f)
            Matrix.multiplyMM(vp,0,projection,0,view,0)
            return planes.take(40).mapNotNull { plane ->
                val xy=ArrayList<Float>()
                val vertices=worldVertices(plane)
                if(vertices.size<3)return@mapNotNull null
                for(v in vertices){
                    val clip=FloatArray(4)
                    Matrix.multiplyMV(clip,0,vp,0,floatArrayOf(v[0],v[1],v[2],1f),0)
                    if(clip[3]<=0.05f)return@mapNotNull null
                    xy.add((clip[0]/clip[3]+1f)*0.5f)
                    xy.add((1f-clip[1]/clip[3])*0.5f)
                }
                Shape(xy.toFloatArray(),plane.type==Plane.Type.HORIZONTAL_UPWARD_FACING)
            }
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
