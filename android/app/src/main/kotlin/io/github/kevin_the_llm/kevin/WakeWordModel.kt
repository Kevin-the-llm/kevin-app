package io.github.kevin_the_llm.kevin

import android.content.Context
import org.tensorflow.lite.Interpreter
import java.io.Closeable
import java.io.FileInputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.channels.FileChannel

/* The small neural network that knows "Hey Kevin" (assets/hey_kevin.tflite,
 * made by tool/wake_word/). It looks at the last second or so of sound and
 * says how sure it is, from 0 to 1. Use it from one thread. */
class WakeWordModel(context: Context) : Closeable {
    private val interpreter = Interpreter(
        load(context), Interpreter.Options().setNumThreads(1))
    // The shape is [1, steps, bands].
    private val steps = interpreter.getInputTensor(0).shape()[1]
    private val recent = ArrayDeque<FloatArray>()
    private val input = ByteBuffer
        .allocateDirect(steps * SoundFeatures.BANDS * Float.SIZE_BYTES)
        .order(ByteOrder.nativeOrder())
    private val output = Array(1) { FloatArray(1) }
    private val trigger = WakeWordTrigger()
    private var stepsSinceLook = 0

    /* How close the last looks came to "Hey Kevin", from 0 to 1. */
    var match = 0f
        private set

    /* Starts fresh, after a gap in the sound. */
    fun forget() {
        recent.clear()
        trigger.reset()
    }

    /* Takes the next 10 ms of features. True once for each "Hey Kevin". */
    fun hears(features: FloatArray): Boolean {
        recent.addLast(features)
        if (recent.size > steps) recent.removeFirst()
        stepsSinceLook++
        if (recent.size < steps || stepsSinceLook < LOOK_EVERY) return false
        stepsSinceLook = 0
        val heard = trigger.next(howSure())
        match = trigger.average
        if (heard) forget()
        return heard
    }

    private fun howSure(): Float {
        input.rewind()
        for (step in recent) {
            for (value in step) input.putFloat(value)
        }
        input.rewind()
        interpreter.run(input, output)
        return output[0][0]
    }

    override fun close() = interpreter.close()

    private companion object {
        const val MODEL = "hey_kevin.tflite"

        /* Look every 30 ms: often enough, and a third of the work. */
        const val LOOK_EVERY = 3

        fun load(context: Context): ByteBuffer =
            context.assets.openFd(MODEL).use { file ->
                FileInputStream(file.fileDescriptor).use { stream ->
                    stream.channel.map(
                        FileChannel.MapMode.READ_ONLY, file.startOffset, file.declaredLength)
                }
            }
    }
}

/* Decides from the model's answers when the words were really said: a few
 * sure answers in a row, not one lucky one. */
class WakeWordTrigger {
    private val answers = ArrayDeque<Float>()

    /* 0 until there are enough answers. */
    val average: Float
        get() = if (answers.size == ANSWERS) answers.average().toFloat() else 0f

    fun reset() = answers.clear()

    fun next(howSure: Float): Boolean {
        answers.addLast(howSure)
        if (answers.size > ANSWERS) answers.removeFirst()
        return average >= SURE_ENOUGH
    }

    companion object {
        const val ANSWERS = 5

        /* Measured by tool/wake_word/: see its README for the numbers. */
        const val SURE_ENOUGH = 0.9f
    }
}
