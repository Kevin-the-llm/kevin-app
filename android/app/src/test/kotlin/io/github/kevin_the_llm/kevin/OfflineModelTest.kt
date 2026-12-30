package io.github.kevin_the_llm.kevin

import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class OfflineModelTest {
    @get:Rule
    val folder = TemporaryFolder()

    @Test
    fun `the sum of a file is its SHA-256 in small letters`() {
        val file = folder.newFile()
        file.writeText("abc")

        assertEquals(
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
            OfflineModel.sha256(file),
        )
    }
}
