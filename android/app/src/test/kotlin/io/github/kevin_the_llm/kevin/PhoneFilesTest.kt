package io.github.kevin_the_llm.kevin

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertNull
import org.junit.Test

class PhoneFilesTest {
    private val file = ByteArray(200_000) { it.toByte() }

    @Test
    fun aFileThatFitsIsReadWhole() {
        assertArrayEquals(file, PhoneFiles.readUpTo(file.inputStream(), file.size))
    }

    @Test
    fun aBiggerFileIsNotRead() {
        assertNull(PhoneFiles.readUpTo(file.inputStream(), file.size - 1))
    }
}
