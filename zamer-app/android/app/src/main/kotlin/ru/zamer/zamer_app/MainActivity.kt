package ru.zamer.zamer_app

import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val planWorker = java.util.concurrent.Executors.newSingleThreadExecutor()

    override fun onDestroy() {
        planWorker.shutdown()
        super.onDestroy()
    }

    private var projectResult: MethodChannel.Result? = null
    private var projectCounts: Map<String, Int>? = null
    private val projectRequest = 9142

    @Deprecated("Activity result bridge for native renderer")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == projectRequest) {
            val pending = projectResult
            val counts = projectCounts
            projectResult = null
            projectCounts = null
            pending?.success(counts)
        }
    }
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ru.zamer/render_lab")
            .setMethodCallHandler { call, result ->
                if (call.method == "renderPlanProjection") {
                    val packet = call.argument<String>("scene") ?: ""
                    val width = call.argument<Int>("width") ?: 0
                    val height = call.argument<Int>("height") ?: 0
                    planWorker.execute {
                        try {
                            val pixels = ru.zamer.pathtracer.PlanProjection.render(assets, packet, width, height)
                            android.util.Log.i("ZamerPlan", "P91 frame ${width}x$height")
                            runOnUiThread { result.success(pixels) }
                        } catch (e: Exception) {
                            android.util.Log.w("ZamerPlan", "P91 unavailable", e)
                            runOnUiThread { result.error("PLAN_RENDER", e.message, null) }
                        }
                    }
                    return@setMethodCallHandler
                }
                if (call.method == "openProjectPreview" || call.method == "openProjectElevation" || call.method == "prepareProjectScene") {
                    val open = call.method != "prepareProjectScene"
                    try {
                        val scene = call.arguments as? String
                            ?: throw IllegalArgumentException("Scene must be JSON")
                        if (open) {
                            val am = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
                            require(Build.VERSION.SDK_INT >= 26 && am.deviceConfigurationInfo.reqGlEsVersion >= 0x30000) {
                                "Нужны Android 8 и OpenGL ES 3.0"
                            }
                        }
                        val counts = NativeProjectScene.prepare(cacheDir, scene)
                        if (open) {
                            check(projectResult == null) { "3D уже открыт" }
                            projectResult = result
                            projectCounts = counts
                            try {
                                startActivityForResult(Intent(this, ru.zamer.pathtracer.MainActivity::class.java)
                                    .putExtra("zamer.project.scene", true)
                                    .putExtra("zamer.project.elevation", call.method == "openProjectElevation"), projectRequest)
                            } catch (e: Exception) {
                                projectResult = null
                                projectCounts = null
                                throw e
                            }
                        } else result.success(counts)
                    } catch (e: Exception) {
                        result.error("PROJECT_SCENE_INVALID", e.message ?: "Не удалось подготовить сцену", null)
                    }
                    return@setMethodCallHandler
                }
                if (call.method != "openP51") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                // The slim apartment APK intentionally excludes the demo assets.
                if (packageName.endsWith(".preview.cashmere")) {
                    result.error("RENDER_UNAVAILABLE", "Тестовая комната исключена из сборки. Откройте 3D своего проекта.", null)
                    return@setMethodCallHandler
                }
                val am = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
                if (Build.VERSION.SDK_INT < 26 || am.deviceConfigurationInfo.reqGlEsVersion < 0x30000) {
                    result.error("UNSUPPORTED", "Для P51 требуется Android 8 и OpenGL ES 3.0", null)
                    return@setMethodCallHandler
                }
                try {
                    assets.open("scene.mesh").use { }
                    assets.open("reference.mesh").use { }
                    assets.open("photo_gi_probes.rgba16f").use { }
                    startActivity(Intent(this, ru.zamer.pathtracer.MainActivity::class.java))
                    result.success(null)
                } catch (e: Exception) {
                    result.error("RENDER_UNAVAILABLE", "Пакет тестовой сцены P51 недоступен", null)
                }
            }
    }
}
