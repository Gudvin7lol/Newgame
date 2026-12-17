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
    private lateinit var status: TextView
    private var session: Session? = null
    private var installRequested = false
    @Volatile private var running = false
    private var depthEnabled = false
    private val cloud = ScanDepthCloud()
    private var floorOrigin: Anchor? = null
    private var selectedFloor: Plane? = null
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
        controls.addView(button("Начать / подтвердить пол","origin"))
        controls.addView(button("Отметить угол пола","add"))
        controls.addView(button("Автоматический контур","auto"))
        val openingRow = LinearLayout(this)
        openingRow.addView(button("Дверь: угол","door"), LinearLayout.LayoutParams(0,-2,1f))
        openingRow.addView(button("Окно: угол","window"), LinearLayout.LayoutParams(0,-2,1f))
        controls.addView(openingRow)
        controls.addView(button("Отменить проём","undoOpening"))
        val row = LinearLayout(this)
        row.addView(button("Отменить угол","undo"), LinearLayout.LayoutParams(0,-2,1f))
        row.addView(button("Завершить","finish"), LinearLayout.LayoutParams(0,-2,1f))
        controls.addView(row)
        controls.addView(Button(this).apply { text = "Выход"; setOnClickListener { finish() } })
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
        clearOpenings()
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
        if (!running || width <= 0 || height <= 0 || texture == 0) return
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
            if (frame.timestamp-lastOverlayAt > 150_000_000L) {
                lastOverlayAt = frame.timestamp
                val shapes = if (tracked) ScanOverlay.project(frame.camera,planes,width,height) else emptyList()
                runOnUiThread { overlay.update(shapes) }
            }
            val cmd = action.getAndSet(null)
            if (cmd == "undo") {
                if (anchors.isNotEmpty()) anchors.removeAt(anchors.lastIndex).detach()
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
            else if (cmd == "origin") {
                val hit = frame.hitTest(width/2f,height/2f).firstOrNull {
                    val plane = it.trackable as? Plane
                    plane != null && plane.type == Plane.Type.HORIZONTAL_UPWARD_FACING &&
                        plane.trackingState == TrackingState.TRACKING && plane.isPoseInPolygon(it.hitPose)
                }
                if (floorOrigin != null) notice = "Пол уже подтверждён. Осмотрите стены."
                else if (hit == null) notice = "Наведите крест на зелёную плоскость пола. Медленно двигайте камерой."
                else {
                    floorOrigin = hit.createAnchor()
                    selectedFloor = hit.trackable as Plane
                    cloud.clear()
                    notice = "Пол записан. Медленно осмотрите стены и потолок."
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
                notice = ""
                val hit = frame.hitTest(width/2f,height/2f).firstOrNull {
                    val p = it.trackable as? Plane
                    p != null && p.trackingState == TrackingState.TRACKING &&
                        p.type == Plane.Type.HORIZONTAL_UPWARD_FACING && p.isPoseInPolygon(it.hitPose)
                }
                if (hit == null) notice = "Пол не найден. Наведите на видимый угол пола."
                else {
                    val pose = hit.hitPose
                    val first = floorOrigin?.pose
                    if (anchors.any { it.trackingState != TrackingState.TRACKING })
                        notice = "Сначала восстановите отслеживание углов."
                    else if (first != null && abs(pose.ty()-first.ty()) > 0.08f)
                        notice = "Точка на другой высоте. Выберите пол."
                    else if (anchors.any { hypot((it.pose.tx()-pose.tx()).toDouble(),
                            (it.pose.tz()-pose.tz()).toDouble()) < 0.04 })
                        notice = "Угол уже записан."
                    else if (anchors.size >= 64) notice = "Лимит 64 угла."
                    else {
                        if (floorOrigin == null) {
                            floorOrigin = hit.createAnchor()
                            selectedFloor = hit.trackable as Plane
                        }
                        anchors.add(hit.createAnchor())
                        notice = "Угол записан."
                    }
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
                    val snapshot = cloud.snapshot()
                    val wallData = ScanOverlay.wallSegments(vertical,origin)
                    val ceilings = s.getAllTrackables(Plane::class.java).filter {
                        it.trackingState == TrackingState.TRACKING && it.subsumedBy == null &&
                        it.type == Plane.Type.HORIZONTAL_DOWNWARD_FACING && it.extentX >= 0.8f && it.extentZ >= 0.8f
                    }.map { origin.transformPoint(it.centerPose.translation)[1]*1000f }
                        .filter { it in 1800f..5000f }.sorted()
                    val ceiling = if (ceilings.isEmpty() || ceilings.last()-ceilings.first()>200f) -1f
                        else ceilings[ceilings.size/2]
                    runOnUiThread {
                        setResult(RESULT_OK,Intent().putExtra("corners",result)
                            .putExtra("cloud",snapshot).putExtra("ceilingMm",ceiling)
                            .putExtra("automatic",automatic).putExtra("openings",openingData)
                            .putExtra("wallPlanes",wallData)
                            .putExtra("depthEnabled",depthEnabled))
                        finish()
                    }
                }
            }
            val tracking = if (tracked) "TRACKING" else frame.camera.trackingFailureReason.name
            showStatus("Кадры: $frameCount · AR: $tracking\n" +
                "Пол: ${if (floorOrigin != null) "есть" else "нет"} · Плоскости: ${floors.size}/${vertical.size} · Углы: ${anchors.size}\n" +
                "Depth: ${if (depthEnabled) "ON" else "OFF"} · Кадры глубины: ${cloud.freshFrames} · Точки: ${cloud.size}\n" +
                (if (cloud.lastIssue.isNotEmpty()) "Depth: ${cloud.lastIssue}\n" else "") +
                (if (!tracked) "Медленно двигайте камерой при хорошем освещении."
                else if (notice.isNotEmpty()) notice
                else if (floorOrigin == null) "Наведите крест на пол и подтвердите."
                else "Осмотрите стены и потолок."))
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
