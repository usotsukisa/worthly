package com.worthly.worthly

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

/**
 * Thread-safe local SharedPreferences queue for payment notifications captured
 * while the Flutter engine is closed or backgrounded. Zero network access.
 */
object AutoRecordStore {
    private const val PREFS_NAME = "worthly_auto_record"
    private const val KEY_ENABLED = "enabled"
    private const val KEY_MODE = "mode"
    private const val KEY_QUEUE = "pending_queue"
    private const val MAX_QUEUE_SIZE = 100
    private const val RAPID_DEDUP_WINDOW_MS = 15_000L

    private var lastSignature: String = ""
    private var lastSignatureAtMs: Long = 0L

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    @Synchronized
    fun isEnabled(context: Context): Boolean =
        prefs(context).getBoolean(KEY_ENABLED, false)

    @Synchronized
    fun getMode(context: Context): String =
        prefs(context).getString(KEY_MODE, "auto") ?: "auto"

    @Synchronized
    fun setConfig(context: Context, enabled: Boolean, mode: String) {
        val safeMode = if (mode == "confirm") "confirm" else "auto"
        prefs(context).edit()
            .putBoolean(KEY_ENABLED, enabled)
            .putString(KEY_MODE, safeMode)
            .apply()
    }

    @Synchronized
    fun enqueue(
        context: Context,
        packageName: String,
        title: String,
        text: String,
        postedAt: Long,
    ): Boolean {
        val sig = "$packageName|$title|$text"
        if (sig == lastSignature && kotlin.math.abs(postedAt - lastSignatureAtMs) < RAPID_DEDUP_WINDOW_MS) {
            return false
        }
        lastSignature = sig
        lastSignatureAtMs = postedAt

        val raw = prefs(context).getString(KEY_QUEUE, "[]") ?: "[]"
        val array = try {
            JSONArray(raw)
        } catch (_: Exception) {
            JSONArray()
        }

        val item = JSONObject().apply {
            put("id", UUID.randomUUID().toString())
            put("packageName", packageName)
            put("title", title)
            put("text", text)
            put("postedAt", postedAt)
        }
        array.put(item)

        val trimmed = JSONArray()
        val start = if (array.length() > MAX_QUEUE_SIZE) array.length() - MAX_QUEUE_SIZE else 0
        for (i in start until array.length()) {
            trimmed.put(array.get(i))
        }

        prefs(context).edit().putString(KEY_QUEUE, trimmed.toString()).apply()
        return true
    }

    @Synchronized
    fun drainPending(context: Context): List<Map<String, Any>> {
        val raw = prefs(context).getString(KEY_QUEUE, "[]") ?: "[]"
        prefs(context).edit().putString(KEY_QUEUE, "[]").apply()

        val result = mutableListOf<Map<String, Any>>()
        val array = try {
            JSONArray(raw)
        } catch (_: Exception) {
            return result
        }

        for (i in 0 until array.length()) {
            val obj = array.optJSONObject(i) ?: continue
            result.add(
                mapOf(
                    "id" to obj.optString("id", ""),
                    "packageName" to obj.optString("packageName", ""),
                    "title" to obj.optString("title", ""),
                    "text" to obj.optString("text", ""),
                    "postedAt" to obj.optLong("postedAt", System.currentTimeMillis()),
                ),
            )
        }
        return result
    }
}
