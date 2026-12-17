package ru.zamer.zamer_app

import android.util.AtomicFile
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/** Validates the cross-engine snapshot before publishing it to native cache.
 *  No demo assets or baked lighting are substituted for project geometry. */
internal object NativeProjectScene {
    private const val MAX_BYTES = 2 * 1024 * 1024
    private const val MAX_ITEMS = 20000

    private fun number(value: Any): Double {
        require(value is Number && value.toDouble().isFinite()) { "Invalid coordinate" }
        return value.toDouble()
    }

    private fun vector(a: JSONArray, count: Int) {
        require(a.length() == count) { "Invalid vector" }
        for (i in 0 until count) number(a.get(i))
    }

    private fun positive(o: JSONObject, field: String) {
        require(number(o.get(field)) > 0) { "Invalid dimension: $field" }
    }

    fun prepare(cacheDir: File, source: String): Map<String, Int> {
        val bytes = source.toByteArray(Charsets.UTF_8)
        require(bytes.size <= MAX_BYTES) { "Scene exceeds 2 MiB" }
        val root = JSONObject(source)
        require(root.getInt("version") == 1 && root.getString("units") == "mm" &&
            root.getString("axes") == "planXZ_heightY") { "Unsupported scene format" }
        val bounds = root.getJSONArray("bounds")
        vector(bounds, 4)
        require(bounds.getDouble(2) >= bounds.getDouble(0) &&
            bounds.getDouble(3) >= bounds.getDouble(1)) { "Invalid bounds" }
        if (root.has("topPlanView")) {
            require(!root.has("elevationView")) { "Conflicting camera modes" }
            val camera = root.getJSONObject("topPlanView")
            vector(camera.getJSONArray("center"), 2)
            positive(camera, "width")
            positive(camera, "height")
            require(camera.getBoolean("northUp") && camera.getBoolean("hideCeiling")) {
                "Invalid top plan orientation"
            }
        }
        val counts = linkedMapOf<String, Int>()
        var total = 0
        for (key in listOf("floors", "walls", "objects", "openings", "electrical")) {
            val items = root.getJSONArray(key)
            total += items.length()
            require(total <= MAX_ITEMS) { "Too many scene elements" }
            counts[key] = items.length()
            for (i in 0 until items.length()) {
                val item = items.getJSONObject(i)
                if (key == "floors") {
                    val polygon = item.getJSONArray("polygon")
                    require(polygon.length() in 3..MAX_ITEMS) { "Invalid polygon" }
                    for (j in 0 until polygon.length()) vector(polygon.getJSONArray(j), 2)
                    positive(item, "ceilingHeight")
                } else {
                    vector(item.getJSONArray("center"), 2)
                    number(item.get("angleRad"))
                    when (key) {
                        "walls" -> {
                            positive(item, "length"); positive(item, "height")
                            positive(item, "thickness"); number(item.get("bottom"))
                        }
                        "objects" -> {
                            val size = item.getJSONArray("size")
                            vector(size, 3)
                            for (j in 0 until 3) require(number(size.get(j)) > 0)
                            number(item.get("elevation"))
                        }
                        "openings" -> {
                            positive(item, "width"); positive(item, "height")
                            number(item.get("sillHeight"))
                        }
                        "electrical" -> number(item.get("height"))
                    }
                }
            }
        }
        require((counts["walls"] ?: 0) > 0) { "Project has no renderable walls" }
        val file = AtomicFile(File(cacheDir, "zamer-project-scene-v1.json"))
        val stream = file.startWrite()
        try {
            stream.write(bytes)
            file.finishWrite(stream)
        } catch (e: Exception) {
            file.failWrite(stream)
            throw e
        }
        return counts
    }
}
