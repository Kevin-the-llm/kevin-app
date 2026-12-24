package io.github.kevin_the_llm.kevin

import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.ln
import kotlin.math.ln1p
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.round
import kotlin.math.sin
import kotlin.math.sqrt

/* Turns sound into the 40 numbers per 10 ms that the wake word model reads:
 * how loud each pitch band is, with steady noise taken out.
 *
 * The model learned from TensorFlow's "micro frontend" features, so this
 * follows that code step by step. SoundFeaturesTest compares the two. */
class SoundFeatures {
    private val window = FloatArray(WINDOW) { i ->
        val hann = 0.5 - 0.5 * cos(2 * PI / WINDOW * (i + 0.5))
        (floor(hann * 4096 + 0.5) / 4096).toFloat()
    }
    private val bandWeights = bandWeights()
    private val noise = DoubleArray(BANDS)
    private val real = DoubleArray(FFT)
    private val imaginary = DoubleArray(FFT)
    private val power = DoubleArray(FFT / 2 + 1)

    /* The features of [WINDOW] samples. Call it with windows that start
     * [STEP] samples apart: the noise level carries over between calls. */
    fun next(samples: ShortArray): FloatArray {
        for (i in 0 until FFT) {
            real[i] = if (i < WINDOW) (samples[i] * window[i]).toDouble() else 0.0
            imaginary[i] = 0.0
        }
        fourier(real, imaginary)
        for (bin in power.indices) {
            val re = real[bin] / FFT
            val im = imaginary[bin] / FFT
            power[bin] = re * re + im * im
        }
        return FloatArray(BANDS) { band -> feature(band, loudness(band)) }
    }

    private fun loudness(band: Int): Double {
        val weights = bandWeights[band]
        var sum = 0.0
        for (bin in power.indices) sum += weights[bin] * power[bin]
        return floor(sqrt(sum * 4096))
    }

    /* Takes out the steady noise of the band, evens out the volume, and
     * puts the result on a log scale. */
    private fun feature(band: Int, loudness: Double): Float {
        val smoothing = if (band % 2 == 0) 0.025 else 0.06
        noise[band] = loudness * smoothing + noise[band] * (1 - smoothing)
        val withoutNoise = max(loudness * 0.05, loudness - min(noise[band], loudness))

        val gain = 2.0.pow(21) * (noise[band] * 8 + 80).pow(-0.95)
        val ratio = floor(withoutNoise * gain / 64)
        val even = if (ratio < 8192) floor(ratio * ratio / 2.0.pow(20)) else floor(ratio / 64) - 64

        val scaled = even * 8
        if (scaled <= 1) return 0f
        return (round(ln(scaled) * 64) * OUTPUT_SCALE).toFloat()
    }

    companion object {
        const val RATE = 16000
        const val WINDOW = 480
        const val STEP = 160
        const val BANDS = 40
        private const val FFT = 512
        private const val LOWEST_HZ = 125.0
        private const val HIGHEST_HZ = 7500.0
        private const val OUTPUT_SCALE = 0.0390625

        private fun mel(hz: Double): Double = 1127.0 * ln1p(hz / 700.0)

        /* Overlapping bands, evenly spaced on the mel scale. Going up in
         * pitch, a bin's weight moves from one band to the next. */
        private fun bandWeights(): Array<DoubleArray> {
            val weights = Array(BANDS) { DoubleArray(FFT / 2 + 1) }
            val hzPerBin = RATE.toDouble() / FFT
            val lowest = mel(LOWEST_HZ)
            val spacing = (mel(HIGHEST_HZ) - lowest) / (BANDS + 1)
            val firstBin = (1.5 + LOWEST_HZ / hzPerBin).toInt()
            for (bin in firstBin..FFT / 2) {
                val position = (mel(bin * hzPerBin) - lowest) / spacing
                val upperBand = floor(position).toInt()
                val shareOfUpper = position - upperBand
                if (upperBand > BANDS) break
                if (upperBand > 0) weights[upperBand - 1][bin] = 1 - shareOfUpper
                if (upperBand < BANDS) weights[upperBand][bin] = shareOfUpper
            }
            return weights
        }

        /* A plain radix-2 Fourier transform, in place. */
        private fun fourier(real: DoubleArray, imaginary: DoubleArray) {
            sortByReversedBits(real, imaginary)
            var half = 1
            while (half < FFT) {
                for (offset in 0 until half) {
                    val angle = -PI * offset / half
                    val turnReal = cos(angle)
                    val turnImaginary = sin(angle)
                    for (low in offset until FFT step 2 * half) {
                        val high = low + half
                        val re = real[high] * turnReal - imaginary[high] * turnImaginary
                        val im = real[high] * turnImaginary + imaginary[high] * turnReal
                        real[high] = real[low] - re
                        imaginary[high] = imaginary[low] - im
                        real[low] += re
                        imaginary[low] += im
                    }
                }
                half *= 2
            }
        }

        private fun sortByReversedBits(real: DoubleArray, imaginary: DoubleArray) {
            val unusedBits = Integer.numberOfLeadingZeros(FFT - 1)
            for (i in 0 until FFT) {
                val j = Integer.reverse(i) ushr unusedBits
                if (j <= i) continue
                real[i] = real[j].also { real[j] = real[i] }
                imaginary[i] = imaginary[j].also { imaginary[j] = imaginary[i] }
            }
        }
    }
}
