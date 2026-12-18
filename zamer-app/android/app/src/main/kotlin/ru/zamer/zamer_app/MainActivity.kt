package ru.zamer.zamer_app

import android.app.Activity
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var fusionRunning=false
    private var scanResult: MethodChannel.Result? = null
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger,"zamer/scan").setMethodCallHandler { call,result ->
            if(call.method=="viewTexture"){
                try {
                    val path=call.argument<String>("path") ?: throw IllegalArgumentException("Нет фотоскана")
                    val root=java.io.File(filesDir,"visual_scans").canonicalFile
                    val file=java.io.File(path).canonicalFile
                    require(file.parentFile==root && file.name.endsWith("_textured.zip") && file.isFile){"Фотоскан не найден"}
                    startActivity(Intent(this,ScanTextureActivity::class.java).putExtra("path",file.absolutePath))
                    result.success(null)
                } catch(e:Exception){result.error("viewer",e.message,null)}
                return@setMethodCallHandler
            }
            if(call.method=="fuseVisual"||call.method=="meshVisual"||call.method=="textureVisual"){
                val textured=call.method=="textureVisual"
                val mesh=call.method!="fuseVisual"
                val path=call.argument<String>("path")
                if(path==null){result.error("input","Нет RGB-D архива",null);return@setMethodCallHandler}
                if(fusionRunning){result.error("busy","Обработка уже запущена",null);return@setMethodCallHandler}
                fusionRunning=true
                Thread{
                    try{
                        val data=ScanColorFusion.build(java.io.File(filesDir,"visual_scans"),path,mesh,textured)
                        runOnUiThread{fusionRunning=false;result.success(data)}
                    }catch(e:Exception){runOnUiThread{fusionRunning=false;result.error("fusion",e.message,null)}}
                }.start()
                return@setMethodCallHandler
            }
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
