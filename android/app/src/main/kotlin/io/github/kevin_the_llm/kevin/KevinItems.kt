package io.github.kevin_the_llm.kevin

import android.content.ComponentName
import android.content.Intent
import android.net.Uri

/**
 * Opens what Kevin read in the app it is from: an email, an event, a to-do or
 * a chat. The server writes the addresses (inbox/link.py and activity.py in
 * kevin-server). Each app opens only what its signed-in person has, so an
 * address from somebody else opens nothing.
 */
object KevinItems {
    private const val APPS = "io.github.kevin_the_llm"
    private val EMAIL = Regex("/email/(m_\\w+)")
    private val EVENT = Regex("/event/([\\w-]+)/(\\d{1,15})")
    private val TASK = Regex("/task/([\\w-]+)")

    /** The start of the app that [address] belongs to, or null for any other address. */
    fun intentFor(address: Uri): Intent? {
        if (address.scheme == "kevintexts") return chat(address)
        if (address.scheme != "https") return null
        val place = address.fragment ?: return null
        if (EMAIL.matches(place)) return email(address)
        EVENT.matchEntire(place)?.let { return event(it.groupValues[1], it.groupValues[2].toLong()) }
        TASK.matchEntire(place)?.let { return task(it.groupValues[1]) }
        return null
    }

    private fun email(address: Uri): Intent =
        start("kevinmail").setAction("$APPS.kevinmail.OPEN_EMAIL").setData(address)

    private fun event(eventId: String, startMilliseconds: Long): Intent =
        start("kevincalendar").putExtra("event_id", eventId).putExtra("start", startMilliseconds)

    private fun task(taskId: String): Intent = start("kevintasks").putExtra("task_id", taskId)

    private fun chat(address: Uri): Intent? {
        if (address.host != "thread") return null
        val thread = address.lastPathSegment?.toLongOrNull() ?: return null
        return start("kevintexts").setAction("$APPS.kevintexts.OPEN_THREAD").putExtra("thread", thread)
    }

    private fun start(app: String): Intent = Intent()
        .setComponent(ComponentName("$APPS.$app", "$APPS.$app.MainActivity"))
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
}
