package ru.zamer.zamer_app

import com.google.ar.core.Anchor
import com.google.ar.core.Frame
import com.google.ar.core.TrackingState
import com.google.ar.core.exceptions.NotYetAvailableException
import java.nio.ByteOrder
import kotlin.math.floor

/** GL-thread-only accumulator. Coordinates are metres relative to the first floor anchor. */
class ScanDepthCloud {
    private data class Key(val x: Int, val y: Int, val z: Int)
    private data class Cell(var x: Float, var y: Float, var z: Float, var count: Int)
    private val cells = LinkedHashMap<Key, Cell>()
    private var lastTimestamp = -1L
    private var lastAttempt = 0L
    val size: Int get() = cells.size
    var lastIssue = ""
    var freshFrames: Int = 0
        private set
    fun clear() { cells.clear(); lastTimestamp = -1L; lastAttempt = 0L; freshFrames = 0; lastIssue = "" }

    fun addFrame(frame: Frame, origin: Anchor) {
        if (origin.trackingState != TrackingState.TRACKING ||
            frame.camera.trackingState != TrackingState.TRACKING) return
        if (frame.timestamp - lastAttempt < 180_000_000L) return
        lastAttempt = frame.timestamp
        try {
            frame.acquireRawDepthImage16Bits().use { depth ->
                if (depth.timestamp == lastTimestamp) return
                frame.acquireRawDepthConfidenceImage().use { confidence ->
                    if (depth.width != confidence.width || depth.height != confidence.height ||
                        depth.timestamp != confidence.timestamp) return
                    val intrinsics = frame.camera.textureIntrinsics
                    val dimensions = intrinsics.imageDimensions
                    if (dimensions[0] <= 0 || dimensions[1] <= 0) return
                    val sx = depth.width.toFloat()/dimensions[0]
                    val sy = depth.height.toFloat()/dimensions[1]
                    val focal = intrinsics.focalLength
                    val principal = intrinsics.principalPoint
                    val fx = focal[0]*sx; val fy = focal[1]*sy
                    val cx = principal[0]*sx; val cy = principal[1]*sy
                    if (fx <= 0 || fy <= 0) return
                    val cameraToLocal = origin.pose.inverse().compose(frame.camera.pose)
                    val dp = depth.planes[0]; val cp = confidence.planes[0]
                    val db = dp.buffer.duplicate().order(ByteOrder.LITTLE_ENDIAN)
                    val cb = cp.buffer.duplicate()
                    val step = maxOf(2, depth.width/80, depth.height/60)
                    for (y in 0 until depth.height step step) for (x in 0 until depth.width step step) {
                        val di = db.position()+y*dp.rowStride+x*dp.pixelStride
                        val ci = cb.position()+y*cp.rowStride+x*cp.pixelStride
                        if (di+1 >= db.limit() || ci >= cb.limit()) continue
                        if ((cb.get(ci).toInt() and 255) < 96) continue
                        val mm = db.getShort(di).toInt() and 65535
                        if (mm !in 250..6000) continue
                        val z = mm/1000f
                        val p = cameraToLocal.transformPoint(floatArrayOf(
                            (x-cx)*z/fx, -(y-cy)*z/fy, -z))
                        if (p.any { !it.isFinite() || kotlin.math.abs(it)>30f }) continue
                        val k = Key(floor(p[0]/0.05f).toInt(),floor(p[1]/0.05f).toInt(),
                            floor(p[2]/0.05f).toInt())
                        val cell = cells[k]
                        if (cell == null) {
                            if (cells.size < 24000) cells[k] = Cell(p[0],p[1],p[2],1)
                        } else {
                            val n = minOf(cell.count+1,32)
                            cell.x += (p[0]-cell.x)/n
                            cell.y += (p[1]-cell.y)/n
                            cell.z += (p[2]-cell.z)/n
                            cell.count = n
                        }
                    }
                    lastTimestamp = depth.timestamp
                    freshFrames++
                    lastIssue = if (cells.isEmpty()) "Нет уверенных точек" else ""
                }
            }
        } catch (_: NotYetAvailableException) {
            lastIssue = "Ожидание данных глубины"
        }
    }

    /** Small IPC payload in millimetres. Prefer repeat-observed voxels. */
    fun snapshot(): FloatArray {
        val stable = cells.values.filter { it.count >= 2 }
        val source = if (stable.size >= 300) stable else cells.values.toList()
        val stride = maxOf(1,(source.size+3999)/4000)
        val out = ArrayList<Float>()
        for (i in source.indices step stride) {
            val p = source[i]
            out.add(p.x*1000); out.add(p.y*1000); out.add(p.z*1000)
        }
        return out.toFloatArray()
    }
}
