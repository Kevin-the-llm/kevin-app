package io.github.kevin_the_llm.kevin

import kotlin.math.abs
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class BrightnessSliderTest {
    @Test
    fun theEndsOfTheSliderAreTheEndsOfTheSetting() {
        assertEquals(1, BrightnessSlider.settingAt(0))
        assertEquals(255, BrightnessSlider.settingAt(100))
        assertEquals(0, BrightnessSlider.percentOf(1))
        assertEquals(100, BrightnessSlider.percentOf(255))
    }

    @Test
    fun theMiddleOfTheSliderIsLittleLight() {
        assertEquals(22, BrightnessSlider.settingAt(50))
    }

    @Test
    fun aPercentageComesBackAboutTheSame() {
        for (percent in 20..100) {
            val back = BrightnessSlider.percentOf(BrightnessSlider.settingAt(percent))
            assertTrue("$percent came back as $back", abs(back - percent) <= 2)
        }
    }
}
