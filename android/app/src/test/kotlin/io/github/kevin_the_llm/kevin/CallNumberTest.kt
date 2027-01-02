package io.github.kevin_the_llm.kevin

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class CallNumberTest {
    @Test
    fun separatorsGo() {
        assertEquals("+15155550100", CallNumber.dialable("+1 (515) 555-0100", null))
        assertEquals("5155550100,,12#", CallNumber.dialable("515.555.0100,,12#", null))
    }

    @Test
    fun anExtensionInWordsNeverBecomesPartOfTheNumber() {
        assertEquals("+15155550100", CallNumber.dialable("515-555-0100 x12", "+15155550100"))
        assertNull(CallNumber.dialable("515-555-0100 x12", null))
    }

    @Test
    fun codesForThePhoneAreNoNumber() {
        assertNull(CallNumber.dialable("*#21#", null))
        assertNull(CallNumber.dialable("", null))
        assertNull(CallNumber.dialable(null, null))
    }
}
