package ru.zamer.zamer_app

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.opengl.GLES11Ext
import android.opengl.GLES20 as GL
import android.opengl.GLSurfaceView
import android.os.Bundle
import android.view.Gravity
import android.widget.*
import android.view.ViewGroup
import com.google.ar.core.*
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import java.util.concurrent.atomic.AtomicReference
import javax.microedition.khronos.egl.EGLConfig
import javax.microedition.khronos.opengles.GL10
import kotlin.math.abs
import kotlin.math.hypot

/** Experimental guided capture. No synthetic points or inferred dimensions. */
class ScanActivity : Activity(), GLSurfaceView.Renderer {
    private lateinit var surface: GLSurfaceView
    private var visual: ScanVisualRecorder? = null
    private var finalizing = false
    private lateinit var status: TextView
    private var session: Session? = null
    private var installRequested = false
    @Volatile private var running = false
    private var depthEnabled = false
    private val cloud = ScanDepthCloud()
    private var floorOrigin: Anchor? = null
    private var estimatedFloor = false
    private var closureAnchor: Anchor? = null
    private var lastCloudAt = 0L
    private var liveCloud = floatArrayOf()
    private var lastStatusAt = 0L
    private lateinit var floorButton: Button
    private lateinit var angleButton: Button
    private lateinit var overlay: ScanOverlay
    private var frameCount = 0L
    private var lastOverlayAt = 0L
    private val anchors = mutableListOf<Anchor>() // GL thread only while running
    private data class Opening(val kind: String, val a: Anchor, val b: Anchor)
    private val openings = mutableListOf<Opening>()
    private var pendingOpening: Pair<String,Anchor>? = null
    private fun clearOpenings() {
        pendingOpening?.second?.detach()
        pendingOpening = null
        openings.forEach { it.a.detach(); it.b.detach() }
        openings.clear()
    }
    private val action = AtomicReference<String?>(null)
    private var texture = 0
    private var program = 0
    private var width = 0
    private var height = 0
    private val vertices = buffer(floatArrayOf(-1f,-1f, 1f,-1f, -1f,1f, 1f,1f))
    private val uv = buffer(FloatArray(8))
    private var lastStatus = ""
    private var notice = ""

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        if(intent.getBooleanExtra("visual",false))visual=ScanVisualRecorder(this)
        window.addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        surface = GLSurfaceView(this).apply {
            setEGLContextClientVersion(2)
            preserveEGLContextOnPause = true
            setRenderer(this@ScanActivity)
        }
        val root = FrameLayout(this)
        root.addView(surface, FrameLayout.LayoutParams(-1,-1))
        overlay = ScanOverlay(this)
        root.addView(overlay, FrameLayout.LayoutParams(-1,-1))
        val cross = TextView(this).apply {
            text = "+"; textSize = 42f; setTextColor(Color.WHITE); gravity = Gravity.CENTER
        }
        root.addView(cross, FrameLayout.LayoutParams(100,100,Gravity.CENTER))
        status = TextView(this).apply {
            text = "Подготовка камеры…"; setTextColor(Color.WHITE); textSize = 16f
            setBackgroundColor(0xBB152125.toInt()); setPadding(20,20,20,20)
        }
        root.addView(status, FrameLayout.LayoutParams(-1,-2,Gravity.TOP))
        val controls = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL; setPadding(16,12,16,24)
            setBackgroundColor(0xDD152125.toInt())
        }
        fun button(label: String, cmd: String) = Button(this).apply {
            text = label; setOnClickListener {
                if (running) action.compareAndSet(null,cmd)
            }
        }
        floorButton=button("1. Подтвердить пол","origin")
        angleButton=button("Отметить угол","add")
        controls.addView(floorButton)
        val scanRow=LinearLayout(this)
        scanRow.addView(angleButton,LinearLayout.LayoutParams(0,-2,1f))
        scanRow.addView(button("2. Построить комнату","auto"),LinearLayout.LayoutParams(0,-2,1f))
        controls.addView(scanRow)
        val openingRow = LinearLayout(this)
        openingRow.addView(button("Дверь: угол","door"), LinearLayout.LayoutParams(0,-2,1f))
        openingRow.addView(button("Окно: угол","window"), LinearLayout.LayoutParams(0,-2,1f))
        controls.addView(openingRow)
        openingRow.addView(button("↶ Проём","undoOpening"), LinearLayout.LayoutParams(0,-2,0.75f))
        val row = LinearLayout(this)
        row.addView(button("Отменить угол","undo"), LinearLayout.LayoutParams(0,-2,1f))
        row.addView(button("По углам","finish"), LinearLayout.LayoutParams(0,-2,1f))
        row.addView(Button(this).apply { text="Выход";setOnClickListener{finish()} },LinearLayout.LayoutParams(0,-2,0.75f))
        controls.addView(row)
        controls.addView(button("Проверить первый угол","closure"))

        root.addView(controls, FrameLayout.LayoutParams(-1,-2,Gravity.BOTTOM))
        setContentView(root)
    }

    override fun onResume() {
        super.onResume()
        if (checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(Manifest.permission.CAMERA), 21); return
        }
        startSession()
    }
    override fun onRequestPermissionsResult(code: Int, perms: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(code,perms,results)
        if (code == 21) {
            if (results.firstOrNull() == PackageManager.PERMISSION_GRANTED) startSession()
            else fail("Нет разрешения на камеру")
        }
    }
    private fun startSession() {
        if (running || isFinishing) return
        try {
            if (session == null) {
                when (ArCoreApk.getInstance().requestInstall(this,!installRequested)) {
                    ArCoreApk.InstallStatus.INSTALL_REQUESTED -> { installRequested = true; return }
                    ArCoreApk.InstallStatus.INSTALLED -> Unit
                }
                val s = Session(this)
                session = s
                val config = Config(s)
                config.planeFindingMode = Config.PlaneFindingMode.HORIZONTAL_AND_VERTICAL
                depthEnabled = s.isDepthModeSupported(Config.DepthMode.AUTOMATIC)
                if (depthEnabled) config.depthMode = Config.DepthMode.AUTOMATIC
                s.configure(config)
            }
            session!!.resume()
            running = true
            surface.onResume()
        } catch (e: Exception) { fail("AR недоступен: ${e.javaClass.simpleName}") }
    }
    override fun onPause() {
        if (running) {
            surface.onPause()
            running = false
            action.set(null)
            session?.pause()
        }
        super.onPause()
    }
    override fun onDestroy() {
        visual?.cancel()
        clearOpenings()
        closureAnchor?.detach()
        floorOrigin?.detach()
        floorOrigin = null
        anchors.forEach { it.detach() }
        anchors.clear()
        session?.close()
        session = null
        super.onDestroy()
    }
    private fun fail(message: String) {
        status.text = message
        setResult(RESULT_CANCELED, Intent().putExtra("error",message))
        finish()
    }
    private fun showStatus(message: String) {
        if (lastStatus == message) return
        lastStatus = message
        runOnUiThread { status.text = message }
    }

    override fun onSurfaceCreated(gl: GL10?, config: EGLConfig?) {
        val ids = IntArray(1)
        GL.glGenTextures(1,ids,0); texture = ids[0]
        GL.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES,texture)
        GL.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES,GL.GL_TEXTURE_MIN_FILTER,GL.GL_LINEAR)
        GL.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES,GL.GL_TEXTURE_MAG_FILTER,GL.GL_LINEAR)
        GL.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES,GL.GL_TEXTURE_WRAP_S,GL.GL_CLAMP_TO_EDGE)
        GL.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES,GL.GL_TEXTURE_WRAP_T,GL.GL_CLAMP_TO_EDGE)
        val vs = shader(GL.GL_VERTEX_SHADER,"attribute vec2 p; attribute vec2 t; varying vec2 uv; void main(){gl_Position=vec4(p,0.,1.);uv=t;}")
        val fs = shader(GL.GL_FRAGMENT_SHADER,"#extension GL_OES_EGL_image_external : require\nprecision mediump float; varying vec2 uv; uniform samplerExternalOES image; void main(){gl_FragColor=texture2D(image,uv);}")
        program = GL.glCreateProgram()
        GL.glAttachShader(program,vs); GL.glAttachShader(program,fs); GL.glLinkProgram(program)
        GL.glDeleteShader(vs); GL.glDeleteShader(fs)
        val linked = IntArray(1)
        GL.glGetProgramiv(program,GL.GL_LINK_STATUS,linked,0)
        if (linked[0] == 0) showStatus("Ошибка видео: "+GL.glGetProgramInfoLog(program))
    }
    override fun onSurfaceChanged(gl: GL10?, w: Int, h: Int) {
        width=w; height=h; GL.glViewport(0,0,w,h)
    }
    override fun onDrawFrame(gl: GL10?) {
        GL.glClear(GL.GL_COLOR_BUFFER_BIT or GL.GL_DEPTH_BUFFER_BIT)
        val s = session ?: return
        if (!running || finalizing || width <= 0 || height <= 0 || texture == 0) return
        try {
            @Suppress("DEPRECATION")
            s.setDisplayGeometry(windowManager.defaultDisplay.rotation,width,height)
            s.setCameraTextureName(texture)
            val frame = s.update()
            if (frame.timestamp != 0L) drawBackground(frame)
            frameCount++
            val tracked = frame.camera.trackingState == TrackingState.TRACKING
            val planes = if (tracked) s.getAllTrackables(Plane::class.java).filter {
                it.trackingState == TrackingState.TRACKING && it.subsumedBy == null
            } else emptyList()
            val floors = planes.filter { it.type == Plane.Type.HORIZONTAL_UPWARD_FACING }
            val vertical = planes.filter { it.type == Plane.Type.VERTICAL }
            val originAnchor = floorOrigin
            if (tracked && depthEnabled && originAnchor != null) {
                try { cloud.addFrame(frame,originAnchor) }
                catch (e: Exception) { cloud.lastIssue = e.javaClass.simpleName }
            }
            if(tracked && originAnchor!=null)visual?.capture(frame,originAnchor,depthEnabled)
            val cmd = action.getAndSet(null)
            val target = if(tracked) ScanFloorTarget.find(frame,width/2f,height/2f,floors,floorOrigin) else null
            if(frame.timestamp-lastCloudAt>500_000_000L){
                lastCloudAt=frame.timestamp;liveCloud=cloud.snapshot()
            }
            if (frame.timestamp-lastOverlayAt > 100_000_000L) {
                lastOverlayAt = frame.timestamp
                val scene = if(tracked) ScanOverlay.project(frame,planes,floorOrigin,anchors,liveCloud,target)
                    else ScanOverlay.Scene(emptyList(),floatArrayOf(),floatArrayOf(),emptyList(),false,false)
                runOnUiThread { overlay.update(scene) }
            }
            if (cmd == "undo") {
                if (anchors.isNotEmpty()) anchors.removeAt(anchors.lastIndex).detach()
                if(anchors.isEmpty()){closureAnchor?.detach();closureAnchor=null}
                // Undoing a corner must not discard the independently confirmed floor.
                notice = ""
            } else if (cmd == "undoOpening") {
                val pending = pendingOpening
                if (pending != null) { pending.second.detach(); pendingOpening = null }
                else if (openings.isNotEmpty()) {
                    val o = openings.removeAt(openings.lastIndex)
                    o.a.detach(); o.b.detach()
                }
                notice = ""
            } else if (cmd != null && !tracked) notice = "Потеряно отслеживание. Повторите."
            else if(cmd=="closure"){
                val first=anchors.firstOrNull()
                if(first==null||first.trackingState!=TrackingState.TRACKING||target==null)
                    notice="Отметьте первый угол и вернитесь к нему для проверки."
                else{
                    val distance=hypot((first.pose.tx()-target.pose.tx()).toDouble(),
                        (first.pose.tz()-target.pose.tz()).toDouble())*1000
                    if(distance>500)notice="Наведите на тот же первый угол."
                    else{
                        closureAnchor?.detach();closureAnchor=s.createAnchor(target.pose)
                        notice="Повтор первого угла: ${distance.toInt()} мм. Это расхождение, не точность."
                    }
                }
            } else if (cmd == "origin") {
                if (floorOrigin != null) notice = "Пол уже записан. Осмотрите стены."
                else if(target==null) notice = "Нет точки пола. Наведите вниз на фактурный участок, медленно перемещайте телефон."
                else {
                    floorOrigin=s.createAnchor(target.pose)
                    estimatedFloor=target.estimated
                    cloud.clear();liveCloud=floatArrayOf()
                    runOnUiThread {
                        floorButton.text=if(estimatedFloor)"✓ Пол отмечен (оценка)" else "✓ Пол отмечен"
                        floorButton.setTextColor(0xFF65E6AF.toInt())
                    }
                    notice = "Пол отмечен. Осмотрите стены и потолок."
                }
            } else if (cmd == "door" || cmd == "window") {
                val pending = pendingOpening
                if (floorOrigin == null) notice = "Сначала подтвердите пол."
                else if (pending != null && pending.first != cmd) notice = "Завершите или отмените текущий проём."
                else if (openings.size >= 24) notice = "Лимит 24 проёма."
                else {
                    val hit = frame.hitTest(width/2f,height/2f).firstOrNull {
                        val p = it.trackable as? Plane
                        p != null && p.trackingState == TrackingState.TRACKING &&
                            p.type == Plane.Type.VERTICAL && p.isPoseInPolygon(it.hitPose)
                    }
                    if (hit == null) notice = "Наведите на край проёма на плоскости стены, не на стекло."
                    else if (pending == null) {
                        pendingOpening = Pair(cmd,hit.createAnchor())
                        notice = "Наведите на противоположный угол и нажмите ту же кнопку."
                    } else if (pending.second.trackingState != TrackingState.TRACKING) {
                        notice = "Первый угол потерян. Отмените проём."
                    } else {
                        openings.add(Opening(cmd,pending.second,hit.createAnchor()))
                        pendingOpening = null
                        notice = "Проём записан. Привязка будет проверена после сканирования."
                    }
                }
            } else if (cmd == "add") {
                if(target==null) notice="Наведите на угол у пола. Сначала подтвердите уровень."
                else if(anchors.any{it.trackingState!=TrackingState.TRACKING}) notice="Восстановите отслеживание углов."
                else if(anchors.size>=64) notice="Лимит 64 угла."
                else if(anchors.any{hypot((it.pose.tx()-target.pose.tx()).toDouble(),
                    (it.pose.tz()-target.pose.tz()).toDouble())<0.08})notice="Угол уже отмечен."
                else {
                    if(floorOrigin==null){
                        floorOrigin=s.createAnchor(target.pose)
                        estimatedFloor=target.estimated
                        cloud.clear();liveCloud=floatArrayOf()
                        runOnUiThread {
                            floorButton.text=if(estimatedFloor)"✓ Пол отмечен (оценка)" else "✓ Пол отмечен"
                            floorButton.setTextColor(0xFF65E6AF.toInt())
                        }
                    }
                    anchors.add(s.createAnchor(target.pose))
                    notice="Угол ${anchors.size} записан"+if(target.estimated)" (по уровню пола)." else "."
                }
            } else if (cmd == "finish" || cmd == "auto") {
                val automatic = cmd == "auto"
                if (floorOrigin?.trackingState != TrackingState.TRACKING || (!automatic && anchors.size < 3) || anchors.any { it.trackingState != TrackingState.TRACKING }) {
                    notice = if (automatic) "Зафиксируйте точку пола." else "Нужно минимум 3 отслеживаемых угла."
                } else if (pendingOpening != null) {
                    notice = "Завершите или отмените незаконченный проём."
                } else if (openings.any { it.a.trackingState != TrackingState.TRACKING || it.b.trackingState != TrackingState.TRACKING }) {
                    notice = "Потеряно отслеживание проёма. Восстановите его или отмените."
                } else if (automatic && cloud.size < 300 && vertical.size < 3) {
                    notice = "Мало глубины и стен. Осмотрите помещение ещё раз."
                } else {
                    val origin = floorOrigin!!.pose.inverse()
                    val result = DoubleArray(maxOf(1,anchors.size)*2)
                    anchors.forEachIndexed { i,a ->
                        val local = origin.transformPoint(a.pose.translation)
                        result[i*2] = local[0].toDouble()*1000
                        result[i*2+1] = local[2].toDouble()*1000
                    }
                    val openingData = DoubleArray(openings.size*7)
                    openings.forEachIndexed { i,o ->
                        openingData[i*7] = if (o.kind == "door") 0.0 else 1.0
                        listOf(o.a,o.b).forEachIndexed { j,anchor ->
                            val local = origin.transformPoint(anchor.pose.translation)
                            for (k in 0..2) openingData[i*7+1+j*3+k] = local[k].toDouble()*1000
                        }
                    }
                    val closure=closureAnchor
                    val first=anchors.firstOrNull()
                    val closureMm=if(closure!=null&&first!=null&&closure.trackingState==TrackingState.TRACKING)
                        hypot((closure.pose.tx()-first.pose.tx()).toDouble(),(closure.pose.tz()-first.pose.tz()).toDouble())*1000 else -1.0
                    val snapshot = cloud.snapshot()
                    val wallData = ScanOverlay.wallSegments(vertical,origin)
                    val ceilings = s.getAllTrackables(Plane::class.java).filter {
                        it.trackingState == TrackingState.TRACKING && it.subsumedBy == null &&
                        it.type == Plane.Type.HORIZONTAL_DOWNWARD_FACING && it.extentX >= 0.8f && it.extentZ >= 0.8f
                    }.map { origin.transformPoint(it.centerPose.translation)[1]*1000f }
                        .filter { it in 1800f..5000f }.sorted()
                    val ceiling = if (ceilings.isEmpty() || ceilings.last()-ceilings.first()>200f) -1f
                        else ceilings[ceilings.size/2]
                    finalizing=true
                    val payload=Intent().putExtra("corners",result).putExtra("estimatedFloor",estimatedFloor).putExtra("closureMm",closureMm)
                            .putExtra("cloud",snapshot).putExtra("ceilingMm",ceiling)
                            .putExtra("automatic",automatic).putExtra("openings",openingData)
                            .putExtra("wallPlanes",wallData)
                            .putExtra("depthEnabled",depthEnabled)
                    val recorder=visual
                    fun deliver(){
                        runOnUiThread{
                            if(!isFinishing&&!isDestroyed){setResult(RESULT_OK,payload);finish()}
                        }
                    }
                    if(recorder==null)deliver()
                    else{
                        showStatus("Сохранение визуального скана…")
                        val geometry=org.json.JSONObject()
                            .put("units","mm").put("cornersXZ",org.json.JSONArray(result.toList()))
                            .put("cloudXYZ",org.json.JSONArray(snapshot.toList()))
                            .put("ceilingMm",ceiling).put("estimatedFloor",estimatedFloor)
                            .put("automatic",automatic)
                        recorder.finish(geometry){v->
                            payload.putExtra("visualPath",v.path).putExtra("visualFrames",v.count)
                                .putExtra("visualDepthFrames",v.depthCount).putExtra("visualError",v.error)
                            deliver()
                        }
                    }
                    return
                }
            }
            if(frame.timestamp-lastStatusAt>250_000_000L || cmd!=null){
                lastStatusAt=frame.timestamp
                val floorState=if(floorOrigin==null)"Не отмечен" else if(estimatedFloor)"✓ Оценка" else "✓ Отмечен"
                val tracking=if(tracked)"Камера отслеживает" else "AR: ${frame.camera.trackingFailureReason.name}"
                val instruction=if(!tracked)"Медленно двигайте камерой при хорошем освещении."
                    else if(notice.isNotEmpty())notice
                    else if(floorOrigin==null)target?.label?.let{"$it. Нажмите «Подтвердить пол»."}
                        ?: "Наведите вниз на пол. Медленно двигайтесь."
                    else "Осмотрите стены и потолок. ${target?.label ?: ""}"
                showStatus("$tracking · Пол: $floorState\n"+
                    "Стены: ${vertical.size} · Углы: ${anchors.size} · Точки: ${cloud.size}\n"+
                    "Жёлтые точки — трекинг, мятные — глубина\n"+
                    instruction+(visual?.let{"\nФото: ${it.count}/160 · RGB-D: ${it.depthCount} ${it.issue}"}?:"")+"\nDepth: ${if(depthEnabled)"ON" else "OFF"} · ${cloud.freshFrames} кадров"+
                    if(cloud.lastIssue.isNotEmpty())" · ${cloud.lastIssue}" else "")
                val count=anchors.size
                runOnUiThread{ angleButton.text="Угол + ($count)" }
            }
        } catch (e: Exception) { showStatus("Ошибка AR: ${e.javaClass.simpleName}: ${e.message}") }
    }
    private fun drawBackground(frame: Frame) {
        vertices.position(0); uv.position(0)
        frame.transformCoordinates2d(Coordinates2d.OPENGL_NORMALIZED_DEVICE_COORDINATES,
            vertices,Coordinates2d.TEXTURE_NORMALIZED,uv)
        vertices.position(0); uv.position(0)
        GL.glDisable(GL.GL_DEPTH_TEST); GL.glUseProgram(program)
        GL.glActiveTexture(GL.GL_TEXTURE0)
        GL.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES,texture)
        GL.glUniform1i(GL.glGetUniformLocation(program,"image"),0)
        val p = GL.glGetAttribLocation(program,"p"); val t = GL.glGetAttribLocation(program,"t")
        GL.glEnableVertexAttribArray(p); GL.glEnableVertexAttribArray(t)
        GL.glVertexAttribPointer(p,2,GL.GL_FLOAT,false,0,vertices)
        GL.glVertexAttribPointer(t,2,GL.GL_FLOAT,false,0,uv)
        GL.glDrawArrays(GL.GL_TRIANGLE_STRIP,0,4)
        GL.glDisableVertexAttribArray(p); GL.glDisableVertexAttribArray(t)
    }
    private fun shader(type: Int, source: String): Int =
        GL.glCreateShader(type).also { GL.glShaderSource(it,source); GL.glCompileShader(it) }
    private fun buffer(values: FloatArray): FloatBuffer =
        ByteBuffer.allocateDirect(values.size*4).order(ByteOrder.nativeOrder()).asFloatBuffer().apply {
            put(values); position(0)
        }
}
