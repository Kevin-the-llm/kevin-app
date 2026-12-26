// One login for all the Kevin apps on the phone (lib/shared_login.dart).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/api.dart';
import 'package:kevin/kevin_avatar.dart';
import 'package:kevin/main.dart';
import 'package:kevin/settings.dart';
import 'package:kevin/shared_login.dart';
import 'package:kevin/store.dart';
import 'package:kevin_shared_login/kevin_shared_login.dart';

import 'other_apps.dart';
import 'screens_test.dart' show FakeApi, app;
import 'store_upgrade_test.dart' show useSecureBox;

/// A chat server that takes each renewal key once, like the real one.
class FakeServer {
  late final HttpServer _server;
  final requests = <String>[];
  final cookies = <String?>[];
  int renewals = 0;

  /// The only token that the server takes.
  String goodToken = 'token-1';

  /// Holds back the answer to a renewal, when set.
  Completer<void>? renewalGate;

  String get address => 'http://127.0.0.1:${_server.port}';

  static Future<FakeServer> start() async {
    final fake = FakeServer();
    fake._server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    fake._server.listen(fake._answer);
    addTearDown(() => fake._server.close(force: true));
    return fake;
  }

  Future<void> _answer(HttpRequest request) async {
    requests.add(request.uri.path);
    final cookie = request.headers.value(HttpHeaders.cookieHeader);
    cookies.add(cookie);
    final response = request.response;
    response.headers.contentType = ContentType.json;
    if (request.uri.path == '/api/auth/refresh') {
      await renewalGate?.future;
      _renew(cookie, response);
    } else if (request.headers.value('authorization') != 'Bearer $goodToken') {
      response.statusCode = 401;
    } else {
      response.write('{"conversations": []}');
    }
    await response.close();
  }

  void _renew(String? cookie, HttpResponse response) {
    if (cookie != 'refreshToken=key-$renewals') {
      response.statusCode = 401;
      return;
    }
    renewals++;
    goodToken = 'token-$renewals';
    response.cookies.add(Cookie('refreshToken', 'key-$renewals'));
    response.write(jsonEncode({'token': goodToken}));
  }
}

/// A server that is there, but answers nothing useful: for the screens.
class _EmptyClient extends Fake implements HttpClient {
  @override
  set connectionTimeout(Duration? value) {}

  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _EmptyRequest();

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      throw const SocketException('No network in this test');

  @override
  void close({bool force = false}) {}
}

class _EmptyRequest extends Fake implements HttpClientRequest {
  @override
  Future<HttpClientResponse> close() async => _EmptyResponse();
}

class _EmptyResponse extends Fake implements HttpClientResponse {
  @override
  Future<E> drain<E>([E? futureValue]) async => futureValue as E;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => KevinAvatar.live = false);

  late FakeOtherApps otherApps;

  setUp(() {
    otherApps = FakeOtherApps();
    sharedLogin = otherApps;
    addTearDown(() => sharedLogin = null);
  });

  group('lending', () {
    late FakeServer server;
    late Map<String, String> saved;

    setUp(() async {
      // The test binding answers every request itself; this server is real.
      HttpOverrides.global = null;
      server = await FakeServer.start();
      saved = useSecureBox();
      saved['server'] = server.address;
    });

    test('lends nothing when signed out', () async {
      final answer = await KevinLender().lend(null);
      expect(answer.status, BorrowStatus.signedOut);
    });

    test('lends nothing that is borrowed', () async {
      saved['borrowed-login-id'] = 'login-1';
      final answer = await KevinLender().lend(null);
      expect(answer.status, BorrowStatus.signedOut);
    });

    test('lends the same token until it is refused', () async {
      saved['refresh'] = 'refreshToken=key-0';
      final lender = KevinLender();

      final lent = (await lender.lend(null)).login!;
      final lentAgain = (await lender.lend(null)).login!;
      final renewed = (await lender.lend('token-1')).login!;

      expect(lent.accessToken, 'token-1');
      expect(lent.kevinAddress, server.address);
      expect(lentAgain.accessToken, 'token-1');
      expect(renewed.accessToken, 'token-2');
      expect(renewed.loginId, lent.loginId);
      expect(saved['refresh'], 'refreshToken=key-2');
    });

    test('says so when the server can not be reached', () async {
      saved['server'] = 'http://127.0.0.1:1';
      saved['refresh'] = 'refreshToken=key-0';
      final answer = await KevinLender().lend(null);
      expect(answer.status, BorrowStatus.notHome);
    });

    test('a new sign-in has a new id', () async {
      final firstId = await Store.loginId();
      expect(await Store.loginId(), firstId);
      await Store.setCookie(null);
      expect(await Store.loginId(), isNot(firstId));
    });

    test('a renewal that ends after a sign-out saves no login', () async {
      saved['refresh'] = 'refreshToken=key-0';
      server.renewalGate = Completer();
      final lent = KevinLender().lend(null);
      while (server.requests.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      await Store.setCookie(null);
      server.renewalGate!.complete();

      expect((await lent).status, BorrowStatus.signedOut);
      expect(saved, isNot(contains('refresh')));
    });

    test(
      'a sign-out renews first, so that the server ends the login',
      () async {
        saved['refresh'] = 'refreshToken=key-0';
        final api = (await savedApi())!;
        await api.logout();

        expect(server.requests, ['/api/auth/refresh', '/api/auth/logout']);
        expect(saved, isNot(contains('refresh')));
      },
    );
  });

  group('a borrowed login', () {
    late FakeServer server;
    late Map<String, String> saved;
    late Api api;

    setUp(() async {
      HttpOverrides.global = null;
      server = await FakeServer.start();
      saved = useSecureBox();
      saved['server'] = server.address;
      saved['borrowed-login-id'] = 'login-1';
      otherApps.answer = BorrowAnswer.lent(lentLogin(token: 'token-1'));
      api = (await savedApi())!;
    });

    test('works without renewing at the server', () async {
      expect(api.hasLogin, isTrue);
      expect(await api.conversations(), isEmpty);
      expect(server.requests, isNot(contains('/api/auth/refresh')));
    });

    test('asks the lender for a new token when one is refused', () async {
      await api.conversations();
      server.goodToken = 'token-2';
      otherApps.answer = BorrowAnswer.lent(lentLogin(token: 'token-2'));

      expect(await api.conversations(), isEmpty);
      expect(otherApps.refusedTokens, [null, 'token-1']);
    });

    test('sends the key of the lender for pictures', () async {
      otherApps.answer = const BorrowAnswer.lent(
        LentLogin(
          accessToken: 'token-1',
          kevinAddress: 'https://kevin.example.com',
          trustsPhoneCas: false,
          loginId: 'login-1',
          pictureKey: 'lender-key',
        ),
      );
      await api.conversations();
      final headers = api.pictureHeaders;
      expect(headers[HttpHeaders.cookieHeader], 'refreshToken=lender-key');
    });

    test('ends when somebody else signed in there', () async {
      otherApps.answer = BorrowAnswer.lent(lentLogin(loginId: 'login-2'));

      await expectLater(api.conversations(), throwsA(isA<SignedOut>()));
      expect(api.hasLogin, isFalse);
      expect(saved, isNot(contains('borrowed-login-id')));
    });

    test('stays when the lender can not reach the server', () async {
      otherApps.answer = const BorrowAnswer.notHome();

      await expectLater(api.conversations(), throwsA(isA<ApiError>()));
      expect(api.hasLogin, isTrue);
    });

    test('signing out leaves the server to the lender', () async {
      await api.logout();
      expect(api.hasLogin, isFalse);
      expect(server.requests, isEmpty);
      expect(saved, isNot(contains('borrowed-login-id')));
    });
  });

  group('the app', () {
    late Map<String, String> saved;

    setUp(() => saved = useSecureBox());

    /// As on a phone, where the app is on the screen a moment after it started.
    Future<void> openApp(WidgetTester t) async {
      await t.pumpWidget(app(const Gate()));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
    }

    void testApp(String what, Future<void> Function(WidgetTester t) body) {
      testWidgets(what, (t) async {
        await HttpOverrides.runZoned(
          () => body(t),
          createHttpClient: (_) => _EmptyClient(),
        );
      });
    }

    testApp('opens signed in when another Kevin app is', (t) async {
      otherApps.answer = BorrowAnswer.lent(lentLogin());
      await openApp(t);

      expect(find.byType(HomeScreen), findsOneWidget);
      expect(saved['server'], 'https://kevin.example.com');
      expect(saved['borrowed-login-id'], 'login-1');
    });

    testApp('shows setup when no other app is signed in', (t) async {
      await openApp(t);
      expect(find.text('Server address'), findsOneWidget);
    });

    testApp('says why it can not use the login of another app', (t) async {
      otherApps.answer = const BorrowAnswer.notHome();
      await openApp(t);
      expect(find.textContaining('to another Kevin app'), findsOneWidget);
    });

    testApp('signs out when another app does, and stays so', (t) async {
      otherApps.answer = BorrowAnswer.lent(lentLogin());
      await openApp(t);

      await otherApps.lender.signOut();
      await t.pumpAndSettle();

      expect(find.byType(LoginScreen), findsOneWidget);
      expect(saved, isNot(contains('borrowed-login-id')));
    });

    testApp('an app with its own login shows sign-in after a sign-out', (
      t,
    ) async {
      saved['server'] = 'https://kevin.example.com';
      saved['refresh'] = 'refreshToken=key-0';
      await openApp(t);
      expect(find.byType(HomeScreen), findsOneWidget);

      await otherApps.lender.signOut();
      await t.pumpAndSettle();

      expect(find.byType(LoginScreen), findsOneWidget);
      expect(saved, isNot(contains('refresh')));
    });

    /// Taps Sign out in Settings. True when that ended the login.
    Future<bool> signOutInSettings(WidgetTester t) async {
      var isOut = false;
      await t.pumpWidget(
        app(SettingsScreen(api: FakeApi(), onSignedOut: () => isOut = true)),
      );
      await t.pumpAndSettle();
      final button = find.widgetWithText(OutlinedButton, 'Sign out');
      await t.scrollUntilVisible(
        button,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.ensureVisible(button);
      await t.pumpAndSettle();
      await t.tap(button);
      await t.pumpAndSettle();
      return isOut;
    }

    testApp('Sign out signs out the other apps too', (t) async {
      expect(await signOutInSettings(t), isTrue);
      expect(otherApps.areSignedOut, isTrue);
    });

    testApp('Sign out asks first when the others would lose changes', (
      t,
    ) async {
      otherApps.waitingChanges = 2;
      expect(await signOutInSettings(t), isFalse);
      expect(find.textContaining('2 changes in them'), findsOneWidget);

      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(otherApps.areSignedOut, isFalse);
    });
  });
}
