package ru.zamer.zamer_app

import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.speech.RecognizerIntent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val planWorker = java.util.concurrent.Executors.newSingleThreadExecutor()

    private var recorder: android.media.MediaRecorder? = null
    private var playback: android.media.MediaPlayer? = null
    private var clip: java.io.File? = null
    private var permission: MethodChannel.Result? = null

    private fun releaseAudio() {
        playback?.release()
        playback = null
        recorder?.release()
        recorder = null
        clip?.delete()
        clip = null
    }

    override fun onStop() {
        releaseAudio()
        super.onStop()
    }

    override fun onRequestPermissionsResult(code: Int, names: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(code, names, results)
        if (code == 9144) {
            permission?.success(results.firstOrNull() == android.content.pm.PackageManager.PERMISSION_GRANTED)
            permission = null
        }
    }

    @Suppress("DEPRECATION")
    private fun audio(call: io.flutter.plugin.common.MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "permit" -> {
                    val mic = android.Manifest.permission.RECORD_AUDIO
                    if (Build.VERSION.SDK_INT < 23 || checkSelfPermission(mic) == android.content.pm.PackageManager.PERMISSION_GRANTED) result.success(true)
                    else if (permission != null) result.success(false)
                    else {
                        permission = result
                        requestPermissions(arrayOf(mic), 9144)
                    }
                }
                "start" -> {
                    releaseAudio()
                    clip = java.io.File.createTempFile("voice", ".m4a", cacheDir)
                    val rec = android.media.MediaRecorder()
                    recorder = rec
                    rec.setAudioSource(android.media.MediaRecorder.AudioSource.MIC)
                    rec.setOutputFormat(android.media.MediaRecorder.OutputFormat.MPEG_4)
                    rec.setAudioEncoder(android.media.MediaRecorder.AudioEncoder.AAC)
                    rec.setAudioSamplingRate(44100)
                    rec.setAudioEncodingBitRate(64000)
                    rec.setOutputFile(clip!!.absolutePath)
                    rec.prepare()
                    rec.start()
                    result.success(true)
                }
                "stop" -> {
                    checkNotNull(recorder).stop()
                    val path = checkNotNull(clip).absolutePath
                    clip = null
                    releaseAudio()
                    result.success(path)
                }
                "play" -> {
                    releaseAudio()
                    val path = java.io.File(call.arguments as String).canonicalFile
                    require(path.path.startsWith(applicationInfo.dataDir + "/") && path.extension == "m4a")
                    val player = android.media.MediaPlayer()
                    playback = player
                    player.setDataSource(path.path)
                    player.setOnPreparedListener { it.start() }
                    player.setOnCompletionListener { releaseAudio() }
                    player.setOnErrorListener { _, _, _ -> releaseAudio(); true }
                    player.prepareAsync()
                    result.success(true)
                }
                else -> { releaseAudio(); result.success(true) }
            }
        } catch (_: Exception) {
            releaseAudio()
            result.error("AUDIO", "Запись недоступна", null)
        }
    }

    override fun onDestroy() {
        voiceResult?.success(null)
        voiceResult = null
        planWorker.shutdown()
        super.onDestroy()
    }

    private var projectResult: MethodChannel.Result? = null
    private var projectCounts: Map<String, Int>? = null
    private val projectRequest = 9142
    private val voiceRequest = 9143
    private var voiceResult: MethodChannel.Result? = null

    // Delegate to the system activity. The app never captures or stores audio.
    @Suppress("DEPRECATION")
    private fun dictate(result: MethodChannel.Result) {
        if (voiceResult != null) {
            result.error("BUSY", "Распознавание уже открыто", null)
            return
        }
        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE, "ru-RU")
            .putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
            .putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
            .putExtra(RecognizerIntent.EXTRA_PROMPT, "Назовите длину, например «три метра двадцать»")
        voiceResult = result
        try {
            startActivityForResult(intent, voiceRequest)
        } catch (_: android.content.ActivityNotFoundException) {
            voiceResult = null
            result.error("UNAVAILABLE", "Нет голосового ввода", null)
        } catch (_: SecurityException) {
            voiceResult = null
            result.error("DENIED", "Распознавание недоступно", null)
        }
    }

    @Deprecated("Activity result bridge for native renderer")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == voiceRequest) {
            val pending = voiceResult
            voiceResult = null
            val phrase = if (resultCode == android.app.Activity.RESULT_OK)
                data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull().orEmpty()
                else null
            pending?.success(phrase)
            return
        }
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
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ru.zamer/rangefinder")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "settings" -> try {
                        startActivity(Intent(android.provider.Settings.ACTION_BLUETOOTH_SETTINGS))
                        result.success(true)
                    } catch (_: Exception) { result.success(false) }
                    "keyboards" -> result.success(android.view.InputDevice.getDeviceIds().asList()
                        .mapNotNull { android.view.InputDevice.getDevice(it) }
                        .filter { !it.isVirtual && (Build.VERSION.SDK_INT < 29 || it.isExternal) &&
                            it.supportsSource(android.view.InputDevice.SOURCE_KEYBOARD) }
                        .map { it.name })
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ru.zamer/journal").setMethodCallHandler(::audio)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ru.zamer/measure_voice")
            .setMethodCallHandler { call, result ->
                if (call.method == "dictateLength") dictate(result) else result.notImplemented()
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ru.zamer/render_lab")
            .setMethodCallHandler { call, result ->
                if (call.method == "renderPlanProjection") {
                    val packet = call.argument<String>("scene") ?: ""
                    val width = call.argument<Int>("width") ?: 0
                    val height = call.argument<Int>("height") ?: 0
                    planWorker.execute {
                        try {
                            val pixels = ru.zamer.pathtracer.PlanProjection.render(assets, packet, width, height, cacheDir)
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
