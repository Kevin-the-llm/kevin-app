// Tests for home_ca.dart against a real https server on this computer whose
// certificate comes from a test household CA.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/home_ca.dart';

// Made with openssl for these tests only, valid for 100 years. The server's
// certificate is for localhost and 127.0.0.1, signed by householdCa.
const householdCa = '''
-----BEGIN CERTIFICATE-----
MIIBjzCCATWgAwIBAgIUL8Ynu0CcqyFtYKtXFaXg3sK8rNcwCgYIKoZIzj0EAwIw
HDEaMBgGA1UEAwwRdGVzdC1ob3VzZWhvbGQtY2EwIBcNMjYxMjEzMDQwMzA0WhgP
MjEyNjExMTkwNDAzMDRaMBwxGjAYBgNVBAMMEXRlc3QtaG91c2Vob2xkLWNhMFkw
EwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAERrgXUq8GF1tUWPwPesaQtHtloMhPGp2h
OT+0W2XDVKJGpLv7Szfor4sI5ToQhAGh4UlKXLhvY5cdKHiY0QwS7qNTMFEwHQYD
VR0OBBYEFH09bTP0UmiVNhZhXifn8hirYkR1MB8GA1UdIwQYMBaAFH09bTP0UmiV
NhZhXifn8hirYkR1MA8GA1UdEwEB/wQFMAMBAf8wCgYIKoZIzj0EAwIDSAAwRQIh
AOdwG7DDwOnf63M6AlMWTfb4DVC8/F54nvB0vcVTRGRIAiBq3qqFk58tMCzo4Al9
d07v1TOaGjulbmwJRt8w+erHXg==
-----END CERTIFICATE-----
''';

const otherCa = '''
-----BEGIN CERTIFICATE-----
MIIBhzCCAS2gAwIBAgIUemEt8P1CpFMSGXCcH+Aug8LDEFQwCgYIKoZIzj0EAwIw
GDEWMBQGA1UEAwwNc29tZS1vdGhlci1jYTAgFw0yNjEyMTMwNDAzMDRaGA8yMTI2
MTExOTA0MDMwNFowGDEWMBQGA1UEAwwNc29tZS1vdGhlci1jYTBZMBMGByqGSM49
AgEGCCqGSM49AwEHA0IABNQ2Ygs5UfxWNBkhrCHRrsgLSPdSwoAOTON5E4WTv3cq
ePO/jFSyrbWnx0ZywSEW0XT/WV1LeczA9wPnBosdfROjUzBRMB0GA1UdDgQWBBRJ
mXis8hQGVJrdiQePCgWKVmEtHzAfBgNVHSMEGDAWgBRJmXis8hQGVJrdiQePCgWK
VmEtHzAPBgNVHRMBAf8EBTADAQH/MAoGCCqGSM49BAMCA0gAMEUCIQCz3Bv8dqsy
B0At5E3QWU3uNltSJeFg75nVmmkx7pZCSAIgfEMqDxdwvPipGtYNWSJlJRBLuxXP
i7+CcsPl+SFLuFU=
-----END CERTIFICATE-----
''';

const serverCertificate = '''
-----BEGIN CERTIFICATE-----
MIIBsjCCAVigAwIBAgIUQkMEJr1w0RTcf+X80QJeMEjNpyswCgYIKoZIzj0EAwIw
HDEaMBgGA1UEAwwRdGVzdC1ob3VzZWhvbGQtY2EwIBcNMjYxMjEzMDQwMzA0WhgP
MjEyNjExMTkwNDAzMDRaMBQxEjAQBgNVBAMMCWxvY2FsaG9zdDBZMBMGByqGSM49
AgEGCCqGSM49AwEHA0IABKXk0XAbKyhKNYIFfaZYLdwvGjDfh80lG25alkpiyl7c
JocLehAVPDnMWfV9WEq9TVhAiTfw2F6m/oP/p+E3WjajfjB8MBoGA1UdEQQTMBGC
CWxvY2FsaG9zdIcEfwAAATAJBgNVHRMEAjAAMBMGA1UdJQQMMAoGCCsGAQUFBwMB
MB0GA1UdDgQWBBRnu9dUETElT2efq+3aDva8o+WtETAfBgNVHSMEGDAWgBR9PW0z
9FJolTYWYV4n5/IYq2JEdTAKBggqhkjOPQQDAgNIADBFAiBr0hlG7kM6Xso2e27N
O1C7cy21taqZjuKO13SEFAXPxwIhAMickE6fS8k5PO7nb/RewKFdLCKrG3UrgNm+
ChXUWB8P
-----END CERTIFICATE-----
''';

const serverKey = '''
-----BEGIN PRIVATE KEY-----
MIGHAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBG0wawIBAQQg21Z548NhhafRXBvG
j9DBa6HEShafc0ZVlGvYCkb3NV2hRANCAASl5NFwGysoSjWCBX2mWC3cLxow34fN
JRtuWpZKYspe3CaHC3oQFTw5zFn1fVhKvU1YQIk38Nhepv6D/6fhN1o2
-----END PRIVATE KEY-----
''';

/// An https server on localhost that answers 200 to everything.
Future<HttpServer> startServer() async {
  final context = SecurityContext()
    ..useCertificateChainBytes(utf8.encode(serverCertificate))
    ..usePrivateKeyBytes(utf8.encode(serverKey));
  final server = await HttpServer.bindSecure('localhost', 0, context);
  server.listen((request) {
    request.response.statusCode = 200;
    request.response.close();
  });
  return server;
}

/// A GET to [address] with a new default HttpClient.
Future<int> statusWithDefaultClient(String address) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(Uri.parse(address));
    final response = await request.close();
    await response.drain<void>();
    return response.statusCode;
  } finally {
    client.close(force: true);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late HttpServer server;
  late String address;

  setUp(() async {
    // The test binding fakes every HttpClient; these tests need real ones.
    HttpOverrides.global = null;
    server = await startServer();
    address = 'https://localhost:${server.port}';
  });

  tearDown(() async {
    HttpOverrides.global = null;
    await server.close(force: true);
  });

  test('the public authorities alone do not trust the household CA', () {
    expect(
      answersWith(address, SecurityContext(withTrustedRoots: true)),
      throwsA(isA<HandshakeException>()),
    );
  });

  test('caThatSigned picks the CA that signed the certificate', () async {
    final candidates = [
      const PhoneCa('some-other-ca', otherCa),
      const PhoneCa('test-household-ca', householdCa),
    ];
    final signer = await caThatSigned(address, candidates);
    expect(signer?.name, 'test-household-ca');
  });

  test('homeCaFor asks once and returns the CA the person trusts', () async {
    final asked = <String>[];
    final ca = await homeCaFor(
      address,
      confirm: (ca) async {
        asked.add(ca.name);
        return true;
      },
      phoneCas: () async => [const PhoneCa('test-household-ca', householdCa)],
    );
    expect(ca?.name, 'test-household-ca');
    expect(asked, ['test-household-ca']);
  });

  test('homeCaFor refuses when the person says no', () {
    expect(
      homeCaFor(
        address,
        confirm: (_) async => false,
        phoneCas: () async => [const PhoneCa('test-household-ca', householdCa)],
      ),
      throwsA(isA<NoTrustedCa>()),
    );
  });

  test('homeCaFor refuses when no CA on the phone signed it', () async {
    var asked = false;
    await expectLater(
      homeCaFor(
        address,
        confirm: (_) async => asked = true,
        phoneCas: () async => [const PhoneCa('some-other-ca', otherCa)],
      ),
      throwsA(isA<NoTrustedCa>()),
    );
    expect(asked, isFalse);
  });

  test('a trusted CA reaches every default client', () async {
    trustHomeCa(householdCa);
    expect(await statusWithDefaultClient(address), 200);
    trustHomeCa(null);
    expect(
      statusWithDefaultClient(address),
      throwsA(isA<HandshakeException>()),
    );
  });

  test('a client with its own context keeps it, like store icons', () {
    trustHomeCa(householdCa);
    expect(
      answersWith(address, SecurityContext(withTrustedRoots: true)),
      throwsA(isA<HandshakeException>()),
    );
  });

  test('phoneAddedCas reads what Android lists and skips the rest', () async {
    const channel = MethodChannel('io.github.kevin_the_llm.kevin/certificates');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      return [
        {'name': 'test-household-ca', 'pem': householdCa},
        {'name': 'no certificate'},
        'not a map',
      ];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final cas = await phoneAddedCas();
    expect(cas.length, 1);
    expect(cas.single.name, 'test-household-ca');
  });

  test('phoneAddedCas is empty when the phone cannot list them', () async {
    expect(await phoneAddedCas(), isEmpty);
  });
}
