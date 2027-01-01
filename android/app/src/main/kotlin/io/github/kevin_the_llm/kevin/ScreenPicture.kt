package io.github.kevin_the_llm.kevin

import android.graphics.Bitmap

/* The picture Android makes of the open app when the person opens Kevin over
 * it. KevinSession puts it here, and the panel takes it (AssistActivity.kt).
 * It stays in memory only, and leaves the phone only with a question about
 * the screen (lib/screen_look.dart). Use it on the main thread. */
object ScreenPicture {
    private var isOnItsWay = false
    private var picture: Bitmap? = null
    private var waiting: ((Bitmap?) -> Unit)? = null

    /* A new picture comes soon. An older one is of no use now. */
    fun expect() {
        answer(null)
        picture = null
        isOnItsWay = true
    }

    /* The panel closed, so nobody needs the picture any more. */
    fun forget() {
        answer(null)
        picture = null
        isOnItsWay = false
    }

    /* Null when Android made no picture: the person or the app said no. */
    fun arrived(newPicture: Bitmap?) {
        if (!isOnItsWay) return
        isOnItsWay = false
        if (waiting == null) {
            picture = newPicture
        } else {
            answer(newPicture)
        }
    }

    /* Gives the picture one time, as soon as it is there. */
    fun take(onPicture: (Bitmap?) -> Unit) {
        answer(null)
        if (isOnItsWay) {
            waiting = onPicture
            return
        }
        val ready = picture
        picture = null
        onPicture(ready)
    }

    private fun answer(newPicture: Bitmap?) {
        val onPicture = waiting ?: return
        waiting = null
        onPicture(newPicture)
    }
}
