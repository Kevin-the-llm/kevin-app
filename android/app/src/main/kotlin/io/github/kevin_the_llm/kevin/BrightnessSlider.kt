package io.github.kevin_the_llm.kevin

import kotlin.math.exp
import kotlin.math.ln
import kotlin.math.roundToInt
import kotlin.math.sqrt

/* Where Android's brightness slider stands for a value of the setting, and
 * back. The slider is not even: its middle is about 9% of the light. Without
 * this, "50%" would put the slider near its end. The numbers are those of
 * Android's own BrightnessUtils. */
object BrightnessSlider {
    private const val LOWEST = 1
    private const val HIGHEST = 255
    private const val LIGHT_AT_END = 12.0
    private const val R = 0.5
    private const val A = 0.17883277
    private const val B = 0.28466892
    private const val C = 0.55991073

    /* The setting (1 to 255) for the slider at [percent]. */
    fun settingAt(percent: Int): Int {
        val position = percent / 100.0
        val light = if (position <= R) {
            (position / R) * (position / R)
        } else {
            exp((position - C) / A) + B
        }
        val share = (light / LIGHT_AT_END).coerceIn(0.0, 1.0)
        return (LOWEST + share * (HIGHEST - LOWEST)).roundToInt()
    }

    /* Where the slider stands, in percent, for a setting of 1 to 255. */
    fun percentOf(setting: Int): Int {
        val share = (setting - LOWEST).toDouble() / (HIGHEST - LOWEST)
        val light = share.coerceIn(0.0, 1.0) * LIGHT_AT_END
        val position = if (light <= 1.0) R * sqrt(light) else A * ln(light - B) + C
        return (position * 100).roundToInt().coerceIn(0, 100)
    }
}
