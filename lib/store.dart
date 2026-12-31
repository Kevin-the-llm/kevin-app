// What the app remembers between starts: the server address, the login and
// the choices on the settings page. All live in SecureBox: AES-256-GCM with
// a key in Android's Keystore, so no part of it relies on RSA.
// The password is never stored; only the server's own refresh cookie is.
import 'dart:convert';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:secure_box/secure_box.dart';

class Store {
  static const _s = SecureBox();

  /// Where 3.6.158 and older kept everything. Read once, to move it over.
  static const _oldStorage = FlutterSecureStorage();
  static const _moved = 'moved-to-secure-box';
  static const _server = 'server', _cookie = 'refresh';
  static const _loginId = 'login-id', _borrowedId = 'borrowed-login-id';
  static const _push = 'push', _seen = 'push-seen', _aloud = 'aloud';
  static const _quietWhenTyped = 'quiet-when-typed';
  static const _ntfy = 'ntfy';
  static const _homeCa = 'home-ca';
  static const _look = 'look', _textSize = 'text-size';
  static const _nudgesOff = 'nudges-off';
  static const _reminders = 'reminders-seen';
  static const _notUseful = 'reminders-not-useful';
  static const _askedMemories = 'memories-asked', _askedTasks = 'tasks-asked';
  static const _seenErrands = 'errands-seen';
  static const _offlineChats = 'offline-chats', _dayCopy = 'day-copy';
  static const _micOff = 'mic-off', _cameraOff = 'camera-off';

  static Future<String?> server() => _s.read(key: _server);
  static Future<void> setServer(String v) => _s.write(key: _server, value: v);
  static Future<String?> cookie() => _s.read(key: _cookie);
  static Future<void> setCookie(String? v) async {
    if (v != null) return _s.write(key: _cookie, value: v);
    await _s.delete(key: _cookie);
    await _s.delete(key: _loginId);
  }

  /// A random name for this sign-in. The Kevin apps that borrow it see from a
  /// new one that somebody signed in again.
  static Future<String> loginId() => alone(() async {
    final keptId = await _s.read(key: _loginId);
    if (keptId != null) return keptId;
    final random = Random.secure();
    final bytes = [for (var i = 0; i < 16; i++) random.nextInt(256)];
    final newId = base64Url.encode(bytes);
    await _s.write(key: _loginId, value: newId);
    return newId;
  });

  /// The [loginId] of the other Kevin app whose login this app uses.
  static Future<String?> borrowedLoginId() => _s.read(key: _borrowedId);
  static Future<void> setBorrowedLoginId(String? v) => v == null
      ? _s.delete(key: _borrowedId)
      : _s.write(key: _borrowedId, value: v);

  /// The chats with offline Kevin, as offline_chats.dart writes them.
  static Future<String?> offlineChats() => _s.read(key: _offlineChats);
  static Future<void> setOfflineChats(String? v) => v == null
      ? _s.delete(key: _offlineChats)
      : _s.write(key: _offlineChats, value: v);

  /// The coming days for offline Kevin, as day_copy.dart writes them.
  static Future<String?> dayCopy() => _s.read(key: _dayCopy);
  static Future<void> setDayCopy(String? v) =>
      v == null ? _s.delete(key: _dayCopy) : _s.write(key: _dayCopy, value: v);

  /// Runs [work] while no other part of the app does (SecureBox.alone).
  static Future<T> alone<T>(Future<T> Function() work) => _s.alone(work);

  /// The ntfy server the chat server listed at the last start (nudges.dart).
  static Future<String?> ntfy() => _s.read(key: _ntfy);
  static Future<void> setNtfy(String v) => _s.write(key: _ntfy, value: v);

  /// The household's own CA, PEM text, when the server needs one
  /// (home_ca.dart).
  static Future<String?> homeCa() => _s.read(key: _homeCa);
  static Future<void> setHomeCa(String? v) =>
      v == null ? _s.delete(key: _homeCa) : _s.write(key: _homeCa, value: v);

  /// This person's own phone topic and its login (nudges.dart).
  static Future<Map<String, dynamic>?> pushLogin() async {
    final v = await _s.read(key: _push);
    if (v == null) return null;
    try {
      final m = jsonDecode(v);
      return m is Map<String, dynamic> ? m : null;
    } on FormatException {
      return null;
    }
  }

  static Future<void> setPushLogin(Map<String, String>? v) => v == null
      ? _s.delete(key: _push)
      : _s.write(key: _push, value: jsonEncode(v));

  /// Kevin reads his answers out loud, also to a typed message.
  static Future<bool> aloud() async {
    try {
      return await _s.read(key: _aloud) == '1';
    } catch (_) {
      return false;
    }
  }

  static Future<void> setAloud(bool v) async {
    try {
      await _s.write(key: _aloud, value: v ? '1' : '0');
    } catch (_) {
      // Not saved: the switch still works until the app closes.
    }
  }

  /// Kevin speaks only when the person talked to him: a typed question gets
  /// a silent answer everywhere, also when [aloud] is on.
  static Future<bool> quietWhenTyped() async =>
      await _readOrNull(_quietWhenTyped) == '1';
  static Future<void> setQuietWhenTyped(bool v) =>
      _writeOrSkip(_quietWhenTyped, v ? '1' : '0');

  /// True when a chat reads its answers to typed messages out loud.
  static Future<bool> chatReadsAloud() async {
    if (await quietWhenTyped()) return false;
    return aloud();
  }

  /// "light", "dark" or "phone" (the phone's own choice).
  static Future<String?> look() => _readOrNull(_look);
  static Future<void> setLook(String v) => _writeOrSkip(_look, v);

  /// "small", "normal" or "large".
  static Future<String?> textSize() => _readOrNull(_textSize);
  static Future<void> setTextSize(String v) => _writeOrSkip(_textSize, v);

  /// True when the person stopped nudges on this phone.
  static Future<bool> nudgesOff() async => await _readOrNull(_nudgesOff) == '1';
  static Future<void> setNudgesOff(bool v) =>
      _writeOrSkip(_nudgesOff, v ? '1' : '0');

  /// True when the person turned the microphone off for Kevin. A storage
  /// that cannot be read counts as off: Kevin must not listen by mistake.
  static Future<bool> micOff() => _offOrBroken(_micOff);

  /// False when the phone could not save the choice.
  static Future<bool> setMicOff(bool v) => _save(_micOff, v ? '1' : '0');

  /// True when the person turned the camera off for Kevin, or when the
  /// storage cannot be read.
  static Future<bool> cameraOff() => _offOrBroken(_cameraOff);
  static Future<bool> setCameraOff(bool v) => _save(_cameraOff, v ? '1' : '0');

  /// Run at every start (app, assistant panel, background check) before any
  /// other read: it moves what an older app saved into SecureBox.
  static Future<void> prepare() async {
    if (await _readOrNull(_moved) == '1') return;
    await guardLostChoices();
    await _moveOldValues();
  }

  /// When the storage upgrade lost the data an older app saved, the
  /// microphone and camera start off: a lost "off" must not turn into "on".
  static Future<void> guardLostChoices() async {
    try {
      final status = await _oldStorage.checkUpgradeStatus();
      if (!_oldDataLost(status.state)) return;
      await _oldStorage.deleteAll();
      await _oldStorage.write(key: _micOff, value: '1');
      await _oldStorage.write(key: _cameraOff, value: '1');
    } catch (_) {
      // If the old storage is unreadable, _moveOldValues keeps both off.
    }
  }

  /// Copies every old value into SecureBox, then empties the old storage.
  /// The login moves too, so nobody has to sign in again.
  static Future<void> _moveOldValues() async {
    try {
      final oldValues = await _oldStorage.readAll();
      for (final entry in oldValues.entries) {
        await _s.write(key: entry.key, value: entry.value);
      }
      await _s.write(key: _moved, value: '1');
      await _oldStorage.deleteAll();
    } catch (_) {
      // Tried again at the next start; nothing old is deleted until all moved.
      // Until then the box may be empty, and an empty mic-off reads as "on".
      await _keepOffUnlessChosen(_micOff);
      await _keepOffUnlessChosen(_cameraOff);
    }
  }

  /// Saves "off" for [key] when SecureBox holds no choice for it yet.
  static Future<void> _keepOffUnlessChosen(String key) async {
    try {
      if (await _s.read(key: key) == null) {
        await _s.write(key: key, value: '1');
      }
    } catch (_) {
      // A box that cannot be read already counts as off (_offOrBroken).
    }
  }

  static bool _oldDataLost(SecureStorageUpgradeState state) {
    if (state == SecureStorageUpgradeState.legacyDataUnreadable) return true;
    if (state == SecureStorageUpgradeState.legacyDataDiscarded) return true;
    return false;
  }

  static Future<bool> _offOrBroken(String key) async {
    try {
      return await _s.read(key: key) == '1';
    } catch (_) {
      return true;
    }
  }

  static Future<bool> _save(String key, String value) async {
    try {
      await _s.write(key: key, value: value);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// A settings choice. A storage that does not answer means "not chosen".
  static Future<String?> _readOrNull(String key) async {
    try {
      return await _s.read(key: key);
    } catch (_) {
      return null;
    }
  }

  static Future<void> _writeOrSkip(String key, String value) async {
    try {
      await _s.write(key: key, value: value);
    } catch (_) {
      // Not saved: the choice still works until the app closes.
    }
  }

  /// For each phone topic, the last nudges already shown (ntfy's message
  /// ids), newest last. Kept after a sign-out, so a new sign-in does not show
  /// the same nudges again.
  static Future<Map<String, List<String>>> pushSeen() async {
    final saved = await _s.read(key: _seen);
    if (saved == null) return {};
    final Object? json;
    try {
      json = jsonDecode(saved);
    } on FormatException {
      return {};
    }
    if (json is! Map) return {};
    final seen = <String, List<String>>{};
    json.forEach((topic, shown) {
      // 0.21.0 and older saved only the last id, not a list.
      final ids = shown is List ? shown : [shown];
      seen['$topic'] = [for (final id in ids) '$id'];
    });
    return seen;
  }

  /// Each reminder this phone has seen, with its time (reminders.dart). Null
  /// when it never got a list for this sign-in.
  static Future<Map<String, DateTime>?> seenReminders() async {
    final saved = await _s.read(key: _reminders);
    if (saved == null) return null;
    final json = jsonDecode(saved);
    if (json is! Map) return null;
    final seen = <String, DateTime>{};
    json.forEach((id, time) {
      final at = DateTime.tryParse('$time');
      if (at != null) seen['$id'] = at;
    });
    return seen;
  }

  static Future<void> setSeenReminders(Map<String, DateTime>? seen) async {
    if (seen == null) return _s.delete(key: _reminders);
    final times = <String, String>{};
    seen.forEach((id, at) => times[id] = at.toUtc().toIso8601String());
    await _s.write(key: _reminders, value: jsonEncode(times));
  }

  /// The reminders this person marked as not useful, while the server still
  /// lists them (memory.dart).
  static Future<Set<String>> notUseful() async {
    final ids = await _readOrNull(_notUseful) ?? '';
    return ids.split(',').where((id) => id.isNotEmpty).toSet();
  }

  static Future<void> setNotUseful(Set<String> ids) =>
      _writeOrSkip(_notUseful, ids.join(','));

  /// The memories this phone has asked about, by name (memory_questions.dart).
  static Future<Set<String>> askedMemories() async {
    final names = await _s.read(key: _askedMemories) ?? '';
    return names.split(',').where((name) => name.isNotEmpty).toSet();
  }

  static Future<void> setAskedMemories(Set<String> names) =>
      _s.write(key: _askedMemories, value: names.join(','));

  /// The found tasks this phone has asked about, by id (task_questions.dart).
  static Future<Set<String>> askedTasks() async {
    final ids = await _s.read(key: _askedTasks) ?? '';
    return ids.split(',').where((id) => id.isNotEmpty).toSet();
  }

  static Future<void> setAskedTasks(Set<String> ids) =>
      _s.write(key: _askedTasks, value: ids.join(','));

  /// The errands this person has seen on "Kevin watches", by id
  /// (errands.dart).
  static Future<Set<String>> seenErrands() async {
    final ids = await _readOrNull(_seenErrands) ?? '';
    return ids.split(',').where((id) => id.isNotEmpty).toSet();
  }

  static Future<void> setSeenErrands(Set<String> ids) =>
      _writeOrSkip(_seenErrands, ids.join(','));

  static Future<void> setPushSeen(Map<String, List<String>> v) =>
      _s.write(key: _seen, value: jsonEncode(v));
}
