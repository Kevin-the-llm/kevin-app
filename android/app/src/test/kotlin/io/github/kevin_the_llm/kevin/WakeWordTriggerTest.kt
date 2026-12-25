package io.github.kevin_the_llm.kevin

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class WakeWordTriggerTest {
    private fun answers(vararg howSure: Float): Boolean {
        val trigger = WakeWordTrigger()
        var heard = false
        for (answer in howSure) heard = trigger.next(answer) || heard
        return heard
    }

    @Test
    fun severalSureAnswersAreTheWakeWord() = assertTrue(answers(1f, 1f, 1f, 1f, 1f))

    @Test
    fun oneSureAnswerIsNot() = assertFalse(answers(0f, 0f, 1f, 0f, 0f, 0f))

    @Test
    fun fewAnswersAreNot() = assertFalse(answers(1f, 1f, 1f, 1f))

    @Test
    fun theAverageSaysHowCloseItCame() {
        val trigger = WakeWordTrigger()
        for (answer in listOf(0f, 0.5f, 1f, 0.5f, 0.5f)) trigger.next(answer)
        assertEquals(0.5f, trigger.average, 0.001f)
    }
}
