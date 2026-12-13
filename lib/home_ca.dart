// A household's own certificate authority (CA), for a Kevin server whose
// certificate is not from a public authority, like https://kevin.home.
//
// The app's connections use Dart's own TLS, which trusts only the phone's
// built-in authorities and never a CA a person added in Android's settings.
// So when setup finds a certificate it does not trust, it asks Android for
// the CAs the person added, finds the one that signed the server's
// certificate, and asks the person once. The chosen CA is saved, and every
// connection to Kevin's servers trusts it from then on, also in the
// background check for nudges. Store icons keep the public authorities only
// (app_card_view.dart), because they come from other servers.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'store.dart';

const _certificates = MethodChannel(
  'io.github.kevin_the_llm.kevin/certificates',
);

/// A CA that the person added to the phone in Android's settings.
class PhoneCa {
  const PhoneCa(this.name, this.pem);

  /// The name the CA gives itself, like "homeserver-internal-ca".
  final String name;

  /// The CA's certificate, PEM text.
  final String pem;
}

/// Thrown when the server's certificate is not from a public authority and
/// not from any CA the person added to the phone.
class NoTrustedCa implements Exception {}

/// The CAs the person added to the phone. None when Android has none or the
/// phone cannot list them.
Future<List<PhoneCa>> phoneAddedCas() async {
  final List<dynamic>? listed;
  try {
    listed = await _certificates.invokeListMethod<dynamic>('added');
  } on PlatformException {
    return [];
  } on MissingPluginException {
    return [];
  }
  final found = <PhoneCa>[];
  for (final entry in listed ?? const []) {
    if (entry is! Map) continue;
    final name = entry['name'];
    final pem = entry['pem'];
    if (name is String && pem is String) found.add(PhoneCa(name, pem));
  }
  return found;
}

/// The phone's built-in authorities and [pem] as well.
SecurityContext contextTrusting(String pem) =>
    SecurityContext(withTrustedRoots: true)
      ..setTrustedCertificatesBytes(utf8.encode(pem));

/// Makes each new HttpClient that names no SecurityContext of its own trust
/// the household's CA. A client that names one (store icons) keeps it.
class HomeCaOverrides extends HttpOverrides {
  HomeCaOverrides(this.pem);
  final String pem;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    if (context != null) return super.createHttpClient(context);
    return super.createHttpClient(contextTrusting(pem));
  }
}

/// Trusts [pem] in every new connection from here on; null trusts the
/// public authorities only.
void trustHomeCa(String? pem) {
  if (pem == null) {
    HttpOverrides.global = null;
  } else {
    HttpOverrides.global = HomeCaOverrides(pem);
  }
}

/// Run at every start, before the first connection: trusts the CA that
/// setup saved, if there is one.
Future<void> loadHomeCa() async {
  try {
    trustHomeCa(await Store.homeCa());
  } catch (_) {
    // Storage that cannot be read: public authorities only, as before.
  }
}

/// Saves [pem] as the household's CA and trusts it at once; null forgets it.
Future<void> saveHomeCa(String? pem) async {
  await Store.setHomeCa(pem);
  trustHomeCa(pem);
}

/// True when [server] answers over a connection that trusts [context].
/// Any answer counts: this only checks the certificate. A certificate that
/// is not trusted throws HandshakeException.
Future<bool> answersWith(String server, SecurityContext context) async {
  final client = HttpClient(context: context)
    ..connectionTimeout = const Duration(seconds: 10);
  try {
    final request = await client.getUrl(Uri.parse('$server/health'));
    final response = await request.close().timeout(const Duration(seconds: 20));
    await response.drain<void>();
    return true;
  } finally {
    client.close(force: true);
  }
}

/// The CA in [candidates] that signed [server]'s certificate, or null.
Future<PhoneCa?> caThatSigned(String server, List<PhoneCa> candidates) async {
  for (final candidate in candidates) {
    try {
      if (await answersWith(server, contextTrusting(candidate.pem))) {
        return candidate;
      }
    } on HandshakeException {
      // Signed by another CA: try the next one.
    } on TlsException {
      // A certificate Dart cannot read: skip it.
    }
  }
  return null;
}

/// The CA that [server] needs, or null when the public authorities are
/// enough. [confirm] asks the person before a CA is used. Throws NoTrustedCa
/// when no CA on the phone signed the certificate, or the person said no.
Future<PhoneCa?> homeCaFor(
  String server, {
  required Future<bool> Function(PhoneCa ca) confirm,
  Future<List<PhoneCa>> Function() phoneCas = phoneAddedCas,
}) async {
  try {
    await answersWith(server, SecurityContext(withTrustedRoots: true));
    return null;
  } on HandshakeException {
    // Not a public certificate: look for the household's CA below.
  }
  final signer = await caThatSigned(server, await phoneCas());
  if (signer == null) throw NoTrustedCa();
  if (!await confirm(signer)) throw NoTrustedCa();
  return signer;
}
