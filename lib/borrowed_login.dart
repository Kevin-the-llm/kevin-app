// A login that belongs to another Kevin app on this phone. That app lends short
// tokens and is the only one that renews, so all that is kept here is which
// login it was.
import 'package:kevin_shared_login/kevin_shared_login.dart';

import 'api.dart' show ApiError, SignedOut;
import 'store.dart';

class BorrowedLogin {
  BorrowedLogin(this._sharedLogin, this._loginId);

  final SharedLogin _sharedLogin;
  final String _loginId;

  /// Asks the lender for a token that works. [refusedToken] is the one that a
  /// server refused. Throws [SignedOut] when the login has ended.
  Future<LentLogin> renew(String? refusedToken) async {
    final answer = await _sharedLogin.borrow(refusedToken: refusedToken);
    if (answer.status == BorrowStatus.notHome ||
        answer.status == BorrowStatus.tryAgain) {
      throw ApiError(503, 'The app cannot reach the server.');
    }
    final lent = answer.login;
    // Another login can be another person, who must not see these chats.
    if (lent == null || lent.loginId != _loginId) {
      await forget();
      throw SignedOut();
    }
    return lent;
  }

  Future<void> forget() => Store.setBorrowedLoginId(null);
}
