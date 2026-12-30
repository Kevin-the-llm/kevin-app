// One sign-in for all the Kevin apps on this phone (kevin-shared-login).
//
// The app where the person signed in keeps the login and lends short tokens to
// the others. This file borrows a login for Kevin, and lends Kevin's own.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:kevin_shared_login/kevin_shared_login.dart';

import 'api.dart';
import 'borrowed_login.dart';
import 'day_copy.dart';
import 'home_ca.dart';
import 'nudges.dart';
import 'offline_chats.dart';
import 'store.dart';

/// The line to the other Kevin apps. main() sets it; a test has none, or its own.
SharedLogin? sharedLogin;

/// True while this app signs out. Another app can still have a login then,
/// which must not come back.
bool isSigningOut = false;

/// The saved server with the login, if there is one. Null before setup.
Future<Api?> savedApi() async {
  final server = await Store.server();
  if (server == null) return null;
  final cookie = await Store.cookie();
  final otherApps = sharedLogin;
  final borrowedId = await Store.borrowedLoginId();
  BorrowedLogin? borrowedLogin;
  if (cookie == null && otherApps != null && borrowedId != null) {
    borrowedLogin = BorrowedLogin(otherApps, borrowedId);
  }
  return apiWithStore(server, cookie: cookie, borrowedLogin: borrowedLogin);
}

/// True when the phone holds a login, this app's own or a borrowed one.
Future<bool> isSignedIn() async => (await savedApi())?.hasLogin ?? false;

/// An [Api] that saves its login on the phone.
Api apiWithStore(
  String server, {
  String? cookie,
  BorrowedLogin? borrowedLogin,
}) => Api(
  server,
  refreshCookie: cookie,
  onRefreshCookie: Store.setCookie,
  savedCookie: Store.cookie,
  runAlone: Store.alone,
  borrowedLogin: borrowedLogin,
);

/// What came of asking the other Kevin apps for a login.
enum BorrowResult {
  borrowed,

  /// No other app has a login that this app can use.
  nothing,

  /// Another app has one, but the server can't be reached to use it.
  notHome,
}

/// Asks the other Kevin apps for their login, and saves which one it is.
/// [savedApi] then uses it.
Future<BorrowResult> borrowLogin(SharedLogin otherApps) async {
  final answer = await otherApps.borrow();
  if (answer.status == BorrowStatus.notHome) return BorrowResult.notHome;
  final lent = answer.login;
  if (lent == null) return BorrowResult.nothing;
  final server = cleanServerAddress(lent.kevinAddress);
  if (server == null) return BorrowResult.nothing;
  try {
    // The person said yes to the certificates on the phone in the other app.
    final homeCa = await homeCaFor(
      server,
      confirm: (_) async => lent.trustsPhoneCas,
    );
    await saveHomeCa(homeCa?.pem);
  } on NoTrustedCa {
    return BorrowResult.nothing;
  } on Exception {
    return BorrowResult.notHome;
  }
  // The person may have signed in here meanwhile.
  if (await Store.cookie() != null) return BorrowResult.nothing;
  await Store.setServer(server);
  await Store.setBorrowedLoginId(lent.loginId);
  return BorrowResult.borrowed;
}

/// Answers the other Kevin apps. It reads the saved login at each question, so
/// it works the same with and without a screen.
class KevinLender {
  Api? _api;
  String? _loginId;

  LoginLender answering({required Future<void> Function() signOut}) =>
      LoginLender(
        lend: lend,
        // Nothing here waits to be sent.
        countWaitingChanges: () async => 0,
        signOut: signOut,
      );

  /// Lends this app's own login. A borrowed one is not lent on: the app that
  /// it comes from answers for itself.
  Future<BorrowAnswer> lend(String? refusedToken) async {
    final server = await Store.server();
    final cookie = await Store.cookie();
    if (server == null || cookie == null) return const BorrowAnswer.signedOut();
    final loginId = await Store.loginId();
    final api = await _apiFor(server, cookie, loginId);
    try {
      return BorrowAnswer.lent(
        LentLogin(
          accessToken: await api.tokenToLend(refusedToken),
          kevinAddress: server,
          trustsPhoneCas: await Store.homeCa() != null,
          loginId: loginId,
        ),
      );
    } on SignedOut {
      return const BorrowAnswer.signedOut();
    } on Exception {
      return const BorrowAnswer.notHome();
    }
  }

  /// Keeps one [Api] for each login, because it holds the token.
  Future<Api> _apiFor(String server, String cookie, String loginId) async {
    final kept = _api;
    if (kept != null && _loginId == loginId) return kept;
    // Without a screen, setup could have chosen another CA since the start.
    await loadHomeCa();
    _loginId = loginId;
    return _api = apiWithStore(server, cookie: cookie);
  }
}

/// Where Dart starts when another Kevin app asks and this app is not running
/// (KevinLoginProvider.kt). There is no screen.
@pragma('vm:entry-point')
Future<void> lendLogin() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Store.prepare();
  sharedLogin = SharedLogin();
  final lender = KevinLender().answering(signOut: _signOutWithoutScreen);
  await sharedLogin!.startLending(lender);
}

Future<void> _signOutWithoutScreen() async {
  // An Api trusts the CA that was loaded when it was made.
  await loadHomeCa();
  final api = await savedApi();
  if (api == null || !api.hasLogin) return;
  await api.logout();
  await forgetOfflineChats();
  await forgetDayCopy();
  await stopNudges();
}
