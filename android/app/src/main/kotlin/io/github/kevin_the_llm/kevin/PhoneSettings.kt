package io.github.kevin_the_llm.kevin

import android.app.Activity
import android.app.NotificationManager
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.hardware.camera2.CameraAccessException
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings

/* The flashlight, Do Not Disturb and the brightness of the screen
 * (lib/music.dart). Each call answers null when it worked, or a short word
 * for what went wrong. "not_allowed": Android's page where the person allows
 * it is open now. */
class PhoneSettings(private val activity: Activity) {
    fun flashlight(isOn: Boolean): String? {
        val cameras = activity.getSystemService(Context.CAMERA_SERVICE) as CameraManager
        return try {
            val cameraWithLight = cameras.cameraIdList.firstOrNull { hasLight(cameras, it) }
                ?: return "missing"
            cameras.setTorchMode(cameraWithLight, isOn)
            null
        } catch (e: CameraAccessException) {
            // The camera is in use, by another app or by Kevin's live camera.
            "busy"
        }
    }

    private fun hasLight(cameras: CameraManager, cameraId: String): Boolean =
        cameras.getCameraCharacteristics(cameraId)
            .get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true

    fun doNotDisturb(isOn: Boolean, answer: (String?) -> Unit) {
        val notifications = activity.getSystemService(NotificationManager::class.java)
        if (!notifications.isNotificationPolicyAccessGranted) {
            answer(askOn(Intent(Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS)))
            return
        }
        if (isOn) {
            notifications.setInterruptionFilter(NotificationManager.INTERRUPTION_FILTER_PRIORITY)
            answer(null)
            return
        }
        notifications.setInterruptionFilter(NotificationManager.INTERRUPTION_FILTER_ALL)
        // From Android 15 an app can't end what the person or a schedule
        // turned on. Android needs a moment before it tells.
        Handler(Looper.getMainLooper()).postDelayed({
            val isOff = notifications.currentInterruptionFilter ==
                NotificationManager.INTERRUPTION_FILTER_ALL
            answer(if (isOff) null else "still_on")
        }, DO_NOT_DISTURB_WAIT_MILLIS)
    }

    /* [value] is "up", "down", or a percentage of the phone's own slider. */
    fun brightness(value: String): String? {
        if (!Settings.System.canWrite(activity)) {
            return askOn(Intent(Settings.ACTION_MANAGE_WRITE_SETTINGS,
                Uri.parse("package:" + activity.packageName)))
        }
        val resolver = activity.contentResolver
        val percent = when (value) {
            "up" -> currentPercent() + BRIGHTNESS_STEP
            "down" -> currentPercent() - BRIGHTNESS_STEP
            else -> value.toIntOrNull() ?: return "bad"
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
            // Older phones ignore the slider while the light sensor decides.
            Settings.System.putInt(resolver, Settings.System.SCREEN_BRIGHTNESS_MODE,
                Settings.System.SCREEN_BRIGHTNESS_MODE_MANUAL)
        }
        Settings.System.putInt(resolver, Settings.System.SCREEN_BRIGHTNESS,
            BrightnessSlider.settingAt(percent.coerceIn(0, 100)))
        return null
    }

    private fun currentPercent(): Int = BrightnessSlider.percentOf(
        Settings.System.getInt(activity.contentResolver, Settings.System.SCREEN_BRIGHTNESS, 128))

    /* Opens the page of Android's settings where the person allows it. */
    private fun askOn(page: Intent): String =
        try {
            activity.startActivity(page.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            "not_allowed"
        } catch (e: ActivityNotFoundException) {
            "refused"
        }

    private companion object {
        const val DO_NOT_DISTURB_WAIT_MILLIS = 500L
        const val BRIGHTNESS_STEP = 20
    }
}
