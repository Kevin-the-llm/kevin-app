package io.github.kevin_the_llm.kevin

import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.net.Uri
import android.os.ParcelFileDescriptor
import java.io.File
import java.io.FileNotFoundException

/* Where the camera app writes the photo it takes for Kevin: ONE file in the
 * app's own cache, and nothing else. The camera app may write it only for
 * that one photo (the app grants it with the camera request). Not exported.
 * The app deletes the file as soon as it has made the small copy it sends. */
class PhotoProvider : ContentProvider() {
    override fun onCreate() = true

    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
        if (uri.lastPathSegment != FILE) throw FileNotFoundException()
        val file = File(context!!.cacheDir, FILE)
        return ParcelFileDescriptor.open(file, ParcelFileDescriptor.parseMode(mode))
    }

    override fun getType(uri: Uri) = "image/jpeg"
    override fun query(uri: Uri, p: Array<out String>?, s: String?, a: Array<out String>?, o: String?): Cursor? = null
    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun update(uri: Uri, v: ContentValues?, s: String?, a: Array<out String>?) = 0
    override fun delete(uri: Uri, s: String?, a: Array<out String>?) = 0

    companion object {
        const val FILE = "camera.jpg"
        fun uri(context: Context): Uri = Uri.parse("content://${context.packageName}.photo/$FILE")
    }
}
