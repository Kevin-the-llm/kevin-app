package io.github.kevin_the_llm.kevin

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs

/* Compares SoundFeatures with TensorFlow's own "micro frontend", which made
 * the features the model learned from. tool/wake_word/make_test_sound.py
 * wrote both files. */
class SoundFeaturesTest {
    private fun file(name: String): ByteBuffer {
        val bytes = javaClass.getResourceAsStream("/$name")!!.readBytes()
        return ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
    }

    @Test
    fun matchesTheMicroFrontend() {
        val sound = file("test_sound.pcm").asShortBuffer()
        val samples = ShortArray(sound.remaining()).also { sound.get(it) }
        val expected = file("test_sound_features.f32").asFloatBuffer()
        val stepCount = (samples.size - SoundFeatures.WINDOW) / SoundFeatures.STEP + 1
        assertEquals(expected.remaining(), stepCount * SoundFeatures.BANDS)

        val features = SoundFeatures()
        var differenceSum = 0.0
        for (step in 0 until stepCount) {
            val start = step * SoundFeatures.STEP
            val window = samples.copyOfRange(start, start + SoundFeatures.WINDOW)
            for (value in features.next(window)) differenceSum += abs(value - expected.get())
        }
        val averageDifference = differenceSum / (stepCount * SoundFeatures.BANDS)
        // The values go from 0 to about 26. The original rounds more.
        assertTrue("average difference $averageDifference", averageDifference < 0.2)
    }
}
