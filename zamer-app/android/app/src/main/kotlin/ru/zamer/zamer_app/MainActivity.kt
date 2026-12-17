package ru.zamer.zamer_app

import android.app.Activity
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var scanResult: MethodChannel.Result? = null
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger,"zamer/scan").setMethodCallHandler { call,result ->
            if (call.method != "captureRoom") { result.notImplemented(); return@setMethodCallHandler }
            if (scanResult != null) { result.error("busy","Scanner already open",null); return@setMethodCallHandler }
            scanResult = result
            try {
                startActivityForResult(Intent(this,ScanActivity::class.java).putExtra("visual",call.argument<Boolean>("visual") == true),731)
            } catch (e: Exception) {
                scanResult = null
                result.error("launch",e.message,null)
            }
        }
    }
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode,resultCode,data)
        if (requestCode != 731) return
        val result = scanResult ?: return
        scanResult = null
        val corners = data?.getDoubleArrayExtra("corners")
        val error = data?.getStringExtra("error")
        if (resultCode == Activity.RESULT_OK && corners != null) {
            result.success(mapOf("corners" to corners.toList(),
                "visualPath" to data?.getStringExtra("visualPath"),
                "visualFrames" to (data?.getIntExtra("visualFrames",0) ?: 0),
                "visualDepthFrames" to (data?.getIntExtra("visualDepthFrames",0) ?: 0),
                "visualError" to data?.getStringExtra("visualError"),
                "closureMm" to (data?.getDoubleExtra("closureMm",-1.0) ?: -1.0),
                "estimatedFloor" to (data?.getBooleanExtra("estimatedFloor",false) ?: false),
                "wallPlanes" to (data?.getDoubleArrayExtra("wallPlanes")?.toList() ?: emptyList<Double>()),
                "openings" to (data?.getDoubleArrayExtra("openings")?.toList() ?: emptyList<Double>()),
                "automatic" to (data?.getBooleanExtra("automatic",false) ?: false),
                "cloud" to (data?.getFloatArrayExtra("cloud")?.map { it.toDouble() } ?: emptyList<Double>()),
                "ceilingMm" to (data?.getFloatExtra("ceilingMm",-1f)?.toDouble() ?: -1.0),
                "depthEnabled" to (data?.getBooleanExtra("depthEnabled",false) ?: false)))
        } else if (error != null) result.error("ar",error,null)
        else result.success(null)
    }
}
