package io.github.kevin_the_llm.kevin

import android.Manifest
import android.app.Activity
import android.app.AlertDialog
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.database.Cursor
import android.net.Uri
import android.provider.ContactsContract.CommonDataKinds.Nickname
import android.provider.ContactsContract.CommonDataKinds.Phone
import android.provider.ContactsContract.Data

/* The phone's contacts and calls (lib/phone_numbers.dart). Dart decides who is
 * meant. The contacts go to no server. */
class PhoneContacts(private val activity: Activity) {
    fun isAllowed(): Boolean = has(Manifest.permission.READ_CONTACTS)

    /* A tablet without a phone in it can't call. */
    fun hasPhone(): Boolean =
        activity.packageManager.hasSystemFeature(PackageManager.FEATURE_TELEPHONY)

    /* All numbers. It can take a moment, so call it on a background thread. */
    fun read(): Map<String, Any> {
        val nicknames = readNicknames()
        val numbers = mutableListOf<Map<String, Any>>()
        activity.contentResolver.query(Phone.CONTENT_URI, arrayOf(
            Phone.CONTACT_ID, Phone.DISPLAY_NAME_PRIMARY, Phone.NUMBER, Phone.NORMALIZED_NUMBER,
            Phone.TYPE, Phone.LABEL, Phone.IS_SUPER_PRIMARY,
        ), null, null, Phone.DISPLAY_NAME_PRIMARY)?.use { row ->
            while (row.moveToNext()) {
                val number = CallNumber.dialable(row.getString(2), row.getString(3)) ?: continue
                numbers.add(describe(row, number, nicknames))
            }
        }
        return mapOf("numbers" to numbers, "canCall" to has(Manifest.permission.CALL_PHONE))
    }

    private fun describe(
        row: Cursor, number: String, nicknames: Map<Long, List<String>>
    ): Map<String, Any> {
        val type = row.getInt(4)
        return mapOf(
            "contactId" to row.getLong(0).toString(),
            "name" to (row.getString(1) ?: ""),
            "nicknames" to (nicknames[row.getLong(0)] ?: emptyList<String>()),
            "number" to number,
            "kind" to kindOf(type),
            "label" to Phone.getTypeLabel(activity.resources, type, row.getString(5)).toString(),
            "isMain" to (row.getInt(6) != 0),
        )
    }

    private fun kindOf(type: Int): String = when (type) {
        Phone.TYPE_MOBILE -> "mobile"
        Phone.TYPE_HOME -> "home"
        Phone.TYPE_WORK, Phone.TYPE_WORK_MOBILE -> "work"
        else -> ""
    }

    /* The nicknames of each contact, by its id. */
    private fun readNicknames(): Map<Long, List<String>> {
        val nicknames = mutableMapOf<Long, MutableList<String>>()
        activity.contentResolver.query(
            Data.CONTENT_URI, arrayOf(Data.CONTACT_ID, Nickname.NAME),
            Data.MIMETYPE + " = ?", arrayOf(Nickname.CONTENT_ITEM_TYPE), null
        )?.use { row ->
            while (row.moveToNext()) {
                val nickname = row.getString(1) ?: continue
                nicknames.getOrPut(row.getLong(0)) { mutableListOf() }.add(nickname)
            }
        }
        return nicknames
    }

    /* A list to pick from. Answers the place of the picked line, or null. */
    fun pick(title: String, lines: List<String>, answer: (Int?) -> Unit) {
        val night = activity.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK
        val theme = if (night == Configuration.UI_MODE_NIGHT_YES) {
            android.R.style.Theme_DeviceDefault_Dialog_Alert
        } else {
            android.R.style.Theme_DeviceDefault_Light_Dialog_Alert
        }
        var picked: Int? = null
        AlertDialog.Builder(activity, theme)
            .setTitle(title)
            .setItems(lines.toTypedArray()) { _, place -> picked = place }
            .setNegativeButton(android.R.string.cancel, null)
            // Also after "back" and a tap next to the list.
            .setOnDismissListener { answer(picked) }
            .show()
    }

    /* Starts the call itself. */
    fun call(number: String): String? = open(Intent.ACTION_CALL, number)

    /* The phone app with the number in it. The person starts the call. */
    fun dial(number: String): String? = open(Intent.ACTION_DIAL, number)

    private fun open(action: String, number: String): String? =
        try {
            activity.startActivity(Intent(action, Uri.fromParts("tel", number, null))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            null
        } catch (e: ActivityNotFoundException) {
            "missing"
        } catch (e: SecurityException) {
            "refused"
        }

    private fun has(permission: String): Boolean =
        activity.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    companion object {
        /* One ask for both: without the second, the phone app opens instead. */
        val PERMISSIONS = arrayOf(
            Manifest.permission.READ_CONTACTS, Manifest.permission.CALL_PHONE)
    }
}
