package io.github.kevin_the_llm.kevin

import android.app.ActivityManager
import android.app.DownloadManager
import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Environment
import java.io.File
import java.io.IOException
import java.security.MessageDigest

/* The language model that lets Kevin answer without a connection
 * (lib/offline_model.dart). It is on the phone only after the person turned
 * it on.
 *
 * Android's DownloadManager gets the file: it waits for Wi-Fi, goes on after a
 * lost connection or a restart, and shows a notification. The file counts as
 * ready only after its SHA-256 matched. */
object OfflineModel {
    /* To use another model, change these four together. */
    private const val FILE_NAME = "gemma-4-E4B-it.litertlm"
    private const val ADDRESS =
        "https://huggingface.co/litert-community/gemma-4-E4B-it-litert-lm/resolve/" +
            "b36a48015f01c40eb6f973fc4dd3b7e67d1f734e/" + FILE_NAME
    private const val SIZE_BYTES = 3_486_040_064L
    private const val SHA256 = "5fe10535721076d52470ace26f54952b1648fbbaf5e56f707e5432a74dc5bd1d"

    /* The model takes over 3 GB of memory while it answers. A phone sold with
     * 12 GB reports a bit less than that. */
    private const val LEAST_MEMORY_BYTES = 10_000_000_000L

    /* The file that the model makes at its first start, to start faster later.
     * Measured with this model: 2.2 GB. */
    private const val CACHE_BYTES = 2_300_000_000L

    /* Left free after the download, so the phone itself keeps working. */
    private const val SPARE_BYTES = 1_000_000_000L

    private const val PREFERENCES = "offline_model"
    private const val DOWNLOAD_ID = "download_id"
    private const val CHECKED_SHA256 = "checked_sha256"
    private const val MAY_USE_MOBILE_DATA = "may_use_mobile_data"
    private const val NO_DOWNLOAD = -1L

    private var isChecking = false

    /* From Android 11 no other app can change the file. */
    fun isSupported(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return false
        if ("arm64-v8a" !in Build.SUPPORTED_ABIS) return false
        val memory = ActivityManager.MemoryInfo()
        val activityManager = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        activityManager.getMemoryInfo(memory)
        return memory.totalMem >= LEAST_MEMORY_BYTES
    }

    /* What the settings page shows. */
    @Synchronized
    fun status(context: Context): Map<String, Any> {
        val downloadId = preferences(context).getLong(DOWNLOAD_ID, NO_DOWNLOAD)
        if (downloadId == NO_DOWNLOAD) return state("off")
        if (isReady(context)) return state("ready")
        if (isChecking) return state("checking")

        val query = DownloadManager.Query().setFilterById(downloadId)
        downloads(context).query(query)?.use { row ->
            if (!row.moveToFirst()) return state("failed", "stopped")
            val status = row.getInt(row.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS))
            val reason = row.getInt(row.getColumnIndexOrThrow(DownloadManager.COLUMN_REASON))
            val doneColumn = row.getColumnIndexOrThrow(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR)
            val doneBytes = maxOf(0L, row.getLong(doneColumn))
            return when (status) {
                DownloadManager.STATUS_RUNNING -> state("downloading", doneBytes = doneBytes)
                DownloadManager.STATUS_SUCCESSFUL -> {
                    startCheck(context.applicationContext, downloadId)
                    state("checking")
                }
                DownloadManager.STATUS_FAILED -> state("failed", failure(reason))
                else -> waiting(context, doneBytes)
            }
        }
        return state("failed", "stopped")
    }

    /* Starts the download from the beginning. Null when it started, or a short
     * word for what went wrong. */
    @Synchronized
    fun start(context: Context, mayUseMobileData: Boolean): String? {
        turnOff(context)
        val folder = folder(context) ?: return "stopped"
        if (folder.usableSpace < SIZE_BYTES + CACHE_BYTES + SPARE_BYTES) return "space"
        val request = DownloadManager.Request(Uri.parse(ADDRESS))
            .setTitle("Offline Kevin")
            .setAllowedOverMetered(mayUseMobileData)
            .setAllowedOverRoaming(false)
            .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE)
            .setDestinationInExternalFilesDir(context, Environment.DIRECTORY_DOWNLOADS, FILE_NAME)
        val downloadId = try {
            downloads(context).enqueue(request)
        } catch (e: IllegalArgumentException) {
            // The person turned off Android's own download app.
            return "stopped"
        }
        preferences(context).edit()
            .putLong(DOWNLOAD_ID, downloadId)
            .putBoolean(MAY_USE_MOBILE_DATA, mayUseMobileData)
            .apply()
        return null
    }

    /* Stops the download and deletes the file, also one of an older model. */
    @Synchronized
    fun turnOff(context: Context) {
        OfflineKevin.close()
        cacheFolder(context).deleteRecursively()
        val downloadId = preferences(context).getLong(DOWNLOAD_ID, NO_DOWNLOAD)
        if (downloadId != NO_DOWNLOAD) downloads(context).remove(downloadId)
        val files = folder(context)?.listFiles() ?: emptyArray()
        for (file in files) {
            if (file.name.endsWith(".litertlm")) file.delete()
        }
        preferences(context).edit().clear().apply()
        isChecking = false
    }

    /* The checked model, or null while there is none. */
    @Synchronized
    fun readyFile(context: Context): File? = if (isReady(context)) modelFile(context) else null

    /* Android may empty it when the phone is full. The model then makes its
     * file again, at a slower start. */
    fun cacheFolder(context: Context): File = File(context.cacheDir, "offline_model")

    private fun isReady(context: Context): Boolean {
        if (preferences(context).getString(CHECKED_SHA256, null) != SHA256) return false
        return modelFile(context)?.length() == SIZE_BYTES
    }

    /* Reads the whole file once, which takes a while: not on the main thread. */
    private fun startCheck(context: Context, downloadId: Long) {
        isChecking = true
        Thread {
            val file = modelFile(context)
            val sha256 = try {
                file?.let { sha256(it) }
            } catch (e: IOException) {
                null
            }
            finishCheck(context, downloadId, sha256)
        }.start()
    }

    @Synchronized
    private fun finishCheck(context: Context, downloadId: Long, sha256: String?) {
        // The person turned it off, or started again, during the check.
        if (preferences(context).getLong(DOWNLOAD_ID, NO_DOWNLOAD) != downloadId) return
        isChecking = false
        if (sha256 == SHA256) {
            preferences(context).edit().putString(CHECKED_SHA256, sha256).apply()
        } else {
            // Without its file the download counts as failed (status).
            downloads(context).remove(downloadId)
        }
    }

    internal fun sha256(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        val buffer = ByteArray(1024 * 1024)
        file.inputStream().use { input ->
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                digest.update(buffer, 0, count)
            }
        }
        return digest.digest().joinToString("") { byte -> "%02x".format(byte) }
    }

    private fun failure(reason: Int): String =
        if (reason == DownloadManager.ERROR_INSUFFICIENT_SPACE) "space" else "stopped"

    private fun waiting(context: Context, doneBytes: Long): Map<String, Any> {
        val mayUseMobileData = preferences(context).getBoolean(MAY_USE_MOBILE_DATA, false)
        val waitsFor = if (mayUseMobileData) "connection" else "wifi"
        return state("waiting", waitsFor, doneBytes)
    }

    private fun state(name: String, reason: String = "", doneBytes: Long = 0): Map<String, Any> =
        mapOf(
            "state" to name,
            "reason" to reason,
            "doneBytes" to doneBytes,
            "sizeBytes" to SIZE_BYTES,
            "spaceBytes" to SIZE_BYTES + CACHE_BYTES,
        )

    private fun modelFile(context: Context): File? = folder(context)?.let { File(it, FILE_NAME) }

    private fun folder(context: Context): File? =
        context.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS)

    private fun downloads(context: Context) =
        context.getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager

    private fun preferences(context: Context) =
        context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)
}
