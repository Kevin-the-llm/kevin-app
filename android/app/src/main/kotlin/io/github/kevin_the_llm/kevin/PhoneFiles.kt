package io.github.kevin_the_llm.kevin

import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.Build
import android.os.ParcelFileDescriptor
import android.provider.OpenableColumns
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.InputStream

/* Files for Kevin: picked in the phone's file picker, or sent from another app
 * with the Share menu. lib/document.dart reads the answers, and decides which
 * kinds of files Kevin can read.
 *
 * [shrinkPhoto] makes the small copy of a picture that goes to the server. */
class PhoneFiles(private val context: Context, private val shrinkPhoto: (Uri) -> Map<String, Any>) {

    /* What another app shared: its words or link, and its files. */
    fun readShared(intent: Intent): Map<String, Any> {
        val answer = HashMap<String, Any>()
        answer["files"] = readAll(sharedUris(intent))
        val words = intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
        if (words != null) answer["text"] = words.take(MAX_SHARED_TEXT)
        return answer
    }

    /* Each file as a map with its name, and its photo, its bytes, or an error. */
    fun readAll(uris: List<Uri>): List<Map<String, Any>> {
        var room = MAX_TOTAL_BYTES
        val files = mutableListOf<Map<String, Any>>()
        for (uri in uris.take(MAX_FILES)) {
            val file = read(uri, minOf(room, MAX_BYTES))
            room -= (file["bytes"] as? ByteArray)?.size ?: 0
            files.add(file)
        }
        return files
    }

    private fun read(uri: Uri, mostBytes: Int): Map<String, Any> {
        if (!isFromAnotherApp(uri)) return mapOf("name" to "", "error" to "unreadable")
        var name = ""
        return try {
            name = nameOf(uri)
            val type = context.contentResolver.getType(uri) ?: ""
            if (type.startsWith("image/")) {
                mapOf("name" to name, "photo" to shrinkPhoto(uri))
            } else {
                readDocument(uri, name, type, mostBytes)
            }
        } catch (e: Exception) {
            // The other app decides what goes wrong here, so any error can come.
            mapOf("name" to name, "error" to "unreadable")
        }
    }

    private fun readDocument(uri: Uri, name: String, type: String, mostBytes: Int): Map<String, Any> {
        val bytes = context.contentResolver.openInputStream(uri)!!.use { readUpTo(it, mostBytes) }
            ?: return mapOf("name" to name, "error" to "too_big")
        return mapOf("name" to name, "type" to type, "bytes" to bytes)
    }

    /* Another app can name any address here, also of Kevin's own files. Only
     * what another app really gave is read, so none of those are sent. */
    private fun isFromAnotherApp(uri: Uri): Boolean {
        if (uri.scheme != ContentResolver.SCHEME_CONTENT) return false
        // The address can hold a user id, as in "0@io.github...".
        val authority = uri.authority?.substringAfterLast('@') ?: return false
        return authority != context.packageName && !authority.startsWith(context.packageName + ".")
    }

    private fun nameOf(uri: Uri): String {
        val columns = arrayOf(OpenableColumns.DISPLAY_NAME)
        context.contentResolver.query(uri, columns, null, null, null)?.use { row ->
            if (row.moveToFirst()) row.getString(0)?.let { return it }
        }
        return uri.lastPathSegment ?: ""
    }

    private fun sharedUris(intent: Intent): List<Uri> {
        if (intent.action == Intent.ACTION_SEND_MULTIPLE) {
            return sharedList(intent)?.filterNotNull() ?: emptyList()
        }
        return listOfNotNull(sharedOne(intent))
    }

    private fun sharedOne(intent: Intent): Uri? {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            return intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        }
        @Suppress("DEPRECATION")
        return intent.getParcelableExtra(Intent.EXTRA_STREAM) as? Uri
    }

    private fun sharedList(intent: Intent): List<Uri?>? {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            return intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
        }
        @Suppress("DEPRECATION")
        return intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM)
    }

    /* The first [most] pages of a PDF as photos, for one that holds only
     * pictures of its pages, like a scan. */
    fun pdfPages(pdf: ByteArray, most: Int): Map<String, Any> {
        // Android reads a PDF only from a file.
        val file = File.createTempFile("pages", ".pdf", context.cacheDir)
        try {
            file.writeBytes(pdf)
            val descriptor = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
            PdfRenderer(descriptor).use { document ->
                val photos = (0 until minOf(most, document.pageCount)).map { drawPage(document, it) }
                return mapOf("photos" to photos, "pages" to document.pageCount)
            }
        } finally {
            file.delete()
        }
    }

    private fun drawPage(document: PdfRenderer, number: Int): Map<String, Any> {
        document.openPage(number).use { page ->
            val scale = PAGE_SIDE.toDouble() / maxOf(page.width, page.height)
            val width = maxOf(1, (page.width * scale).toInt())
            val height = maxOf(1, (page.height * scale).toInt())
            val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            // A page has no background of its own, and a JPEG shows none as black.
            bitmap.eraseColor(Color.WHITE)
            page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
            val bytes = ByteArrayOutputStream()
            bitmap.compress(Bitmap.CompressFormat.JPEG, 88, bytes)
            bitmap.recycle()
            return mapOf("bytes" to bytes.toByteArray(), "width" to width, "height" to height)
        }
    }

    companion object {
        const val MAX_FILES = 10
        /* The chat server reads no document over 15 MB. */
        const val MAX_BYTES = 15 * 1024 * 1024
        /* All files of one message are in the phone's memory at once. */
        const val MAX_TOTAL_BYTES = 30 * 1024 * 1024
        const val MAX_SHARED_TEXT = 20_000
        const val PAGE_SIDE = 2048

        /* All of [input], or null when it holds more than [most] bytes. */
        fun readUpTo(input: InputStream, most: Int): ByteArray? {
            val bytes = ByteArrayOutputStream()
            val piece = ByteArray(64 * 1024)
            while (true) {
                val count = input.read(piece)
                if (count < 0) return bytes.toByteArray()
                if (bytes.size() + count > most) return null
                bytes.write(piece, 0, count)
            }
        }
    }
}
