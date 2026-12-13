package io.github.kevin_the_llm.kevin

import android.util.Base64
import java.security.KeyStore
import java.security.cert.X509Certificate

/* The certificate authorities a person added in Android's settings, for a
 * household server with its own CA (lib/home_ca.dart). The app's Dart TLS
 * cannot see them, so setup asks for them here and picks the one that
 * signed the server's certificate. */
object PhoneCertificates {
    /* Each added CA as {"name": its common name, "pem": its certificate}. */
    fun added(): List<Map<String, String>> {
        val store = KeyStore.getInstance("AndroidCAStore")
        store.load(null)
        val found = mutableListOf<Map<String, String>>()
        for (alias in store.aliases()) {
            // "user:" is a CA the person added; "system:" is built into Android.
            if (!alias.startsWith("user:")) continue
            val certificate = store.getCertificate(alias) as? X509Certificate ?: continue
            found.add(mapOf("name" to commonName(certificate), "pem" to pem(certificate)))
        }
        return found
    }

    /* The CN part of the subject, like "homeserver-internal-ca", or the
     * whole subject when it has none. */
    private fun commonName(certificate: X509Certificate): String {
        val subject = certificate.subjectX500Principal.name
        for (part in subject.split(",")) {
            val trimmed = part.trim()
            if (trimmed.startsWith("CN=")) return trimmed.removePrefix("CN=")
        }
        return subject
    }

    private fun pem(certificate: X509Certificate): String {
        val body = Base64.encodeToString(certificate.encoded, Base64.DEFAULT)
        return "-----BEGIN CERTIFICATE-----\n" + body + "-----END CERTIFICATE-----\n"
    }
}
