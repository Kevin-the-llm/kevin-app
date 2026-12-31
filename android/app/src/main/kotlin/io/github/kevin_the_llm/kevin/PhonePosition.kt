package io.github.kevin_the_llm.kevin

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock

/* Where the phone is, for the travel time on a place card (lib/phone_place.dart).
 * It uses Android's own location service, so it also works on phones without
 * Google's. Each answer is {"latitude", "longitude"}, or {"error"} with a
 * short word: "off" or "unknown". */
class PhonePosition(private val context: Context) {
    private val locations = context.getSystemService(Context.LOCATION_SERVICE) as LocationManager
    private val main = Handler(Looper.getMainLooper())

    /* The person may allow only the rough position. It is good enough. */
    fun isAllowed(): Boolean = PERMISSIONS.any {
        context.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED
    }

    /* Call it only when isAllowed(). It answers once, on the main thread. */
    fun find(answer: (Map<String, Any>) -> Unit) {
        val sources = SOURCES.filter { it in locations.allProviders && isUsable(it) }
        if (sources.isEmpty()) {
            answer(mapOf("error" to "off"))
            return
        }
        val known = lastKnown(sources)
        if (known != null) {
            answer(write(known))
            return
        }
        waitForNext(sources, answer)
    }

    /* The exact source needs the exact permission. */
    private fun isUsable(source: String): Boolean {
        if (!locations.isProviderEnabled(source)) return false
        val isExact = context.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED
        return isExact || source == LocationManager.NETWORK_PROVIDER
    }

    /* The newest position that another app just asked for, or null. */
    @SuppressLint("MissingPermission")
    private fun lastKnown(sources: List<String>): Location? {
        val newest = sources.mapNotNull { locations.getLastKnownLocation(it) }
            .maxByOrNull { it.elapsedRealtimeNanos } ?: return null
        val ageSeconds = (SystemClock.elapsedRealtimeNanos() - newest.elapsedRealtimeNanos) / 1_000_000_000
        return if (ageSeconds <= FRESH_SECONDS) newest else null
    }

    /* Listens to all sources until the first one answers. */
    @SuppressLint("MissingPermission")
    private fun waitForNext(sources: List<String>, answer: (Map<String, Any>) -> Unit) {
        var isDone = false
        lateinit var listener: LocationListener
        fun finish(found: Map<String, Any>) {
            if (isDone) return
            isDone = true
            locations.removeUpdates(listener)
            answer(found)
        }
        listener = object : LocationListener {
            override fun onLocationChanged(location: Location) = finish(write(location))

            // Android 10 and older call these, and crash the app without them.
            override fun onProviderEnabled(provider: String) = Unit
            override fun onProviderDisabled(provider: String) = Unit
            @Deprecated("Only older phones call it")
            override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) = Unit
        }
        for (source in sources) {
            locations.requestLocationUpdates(source, 0L, 0f, listener, Looper.getMainLooper())
        }
        main.postDelayed({ finish(mapOf("error" to "unknown")) }, WAIT_MILLISECONDS)
    }

    private fun write(location: Location): Map<String, Any> =
        mapOf("latitude" to location.latitude, "longitude" to location.longitude)

    companion object {
        val PERMISSIONS = arrayOf(
            Manifest.permission.ACCESS_COARSE_LOCATION, Manifest.permission.ACCESS_FINE_LOCATION)
        private val SOURCES = listOf(LocationManager.NETWORK_PROVIDER, LocationManager.GPS_PROVIDER)
        private const val FRESH_SECONDS = 120
        private const val WAIT_MILLISECONDS = 20_000L
    }
}
