package ru.zamer.zamer_app
import com.google.ar.core.*
import kotlin.math.abs
import kotlin.math.hypot
internal object ScanFloorTarget {
    data class Target(val pose:Pose,val label:String,val estimated:Boolean)
    fun find(frame:Frame,x:Float,y:Float,floors:List<Plane>,origin:Anchor?):Target? {
        val camera=frame.camera.displayOrientedPose
        val dir=camera.rotateVector(floatArrayOf(0f,0f,-1f))
        val floorY=origin?.takeIf{it.trackingState==TrackingState.TRACKING}?.pose?.ty()
        val hits=frame.hitTest(x,y)
        fun target(p:Pose,label:String,estimated:Boolean)=Target(Pose.makeTranslation(p.tx(),p.ty(),p.tz()),label,estimated)
        val hit=hits.firstOrNull{
            val p=it.trackable as? Plane
            p!=null && p.trackingState==TrackingState.TRACKING &&
              p.type==Plane.Type.HORIZONTAL_UPWARD_FACING && p.isPoseInPolygon(it.hitPose) &&
              (floorY==null || abs(it.hitPose.ty()-floorY)<0.12f)
        }
        if(hit!=null)return target(hit.hitPose,"Плоскость пола",false)
        if(dir[1]>-0.10f)return null
        fun ray(y0:Float):Pose?{
            val t=(y0-camera.ty())/dir[1]
            if(t !in 0.15f..6f)return null
            return Pose.makeTranslation(camera.tx()+t*dir[0],y0,camera.tz()+t*dir[2])
        }
        if(floorY!=null)return ray(floorY)?.let{target(it,"По уровню пола · оценка",true)}
        val near=floors.mapNotNull{p->
            val c=p.centerPose
            val v=ray(c.ty())?:return@mapNotNull null
            if(camera.ty()-c.ty() !in 0.3f..2.4f)return@mapNotNull null
            val local=c.inverse().transformPoint(v.translation)
            val outside=hypot(maxOf(0f,abs(local[0])-p.extentX/2).toDouble(),
                maxOf(0f,abs(local[2])-p.extentZ/2).toDouble())
            if(outside>0.6)return@mapNotNull null
            Pair(v,outside)
        }.minByOrNull{it.second}
        if(near!=null)return target(near.first,"Продолжение пола · оценка",true)
        val d=hits.firstOrNull{
            it.trackable is DepthPoint && it.trackable.trackingState==TrackingState.TRACKING &&
            camera.ty()-it.hitPose.ty() in 0.35f..2.4f && it.distance in 0.35f..5f
        }
        return d?.let{target(it.hitPose,"Точка глубины · подтвердите пол",true)}
    }
}
