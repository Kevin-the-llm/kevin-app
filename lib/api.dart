// Talks to the chat backend (LibreChat) the way its own web page does.
//
// Two things here are not obvious:
//  * The backend refuses clients whose User-Agent is not a browser's.
//  * A reply is not streamed here. The app posts the message, asks every two
//    seconds whether the reply is finished, then reads the conversation.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'app_card.dart';
import 'borrowed_login.dart';
import 'document.dart';
import 'found_task.dart';
import 'music.dart';
import 'photo.dart';
import 'proposal.dart';
import 'map_window.dart';
import 'place_card.dart';
import 'place_trip.dart';
import 'weather_card.dart';

import 'dart:math';
import 'dart:typed_data';

const _userAgent =
    'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) '
    'Chrome/130.0.0.0 Mobile Safari/537.36';

/// The model's room when the chat server does not tell it.
const _usualContextTokens = 16000;
const _noParent = '00000000-0000-0000-0000-000000000000';

/// The tools whose output may start music, maps or the clock.
const deviceServers = {'music', 'maps', 'clock', 'phone'};

/// The errand server's tools for the clock app.
const _clockTools = {
  'set_timer',
  'set_alarm',
  'cancel_alarm',
  'change_alarm',
  'cancel_timer',
};

/// The errand server's tools for the phone itself.
const _phoneTools = {'control_phone', 'call_contact'};

class ApiError implements Exception {
  ApiError(this.status, this.message, {this.hasReason = true});
  final int status;
  final String message;

  /// False when the answer was no JSON. Then it came from something in front of
  /// the service, and nobody knows what the service did.
  final bool hasReason;
  @override
  String toString() => message;
}

/// Thrown when the saved login no longer works.
class SignedOut extends ApiError {
  SignedOut() : super(401, 'Please sign in again.');
}

/// The errand server's owner-only doors refuse this account: it is not in
/// the server's owner list. The login itself is fine: it was just renewed.
class NotForThisAccount extends ApiError {
  NotForThisAccount() : super(401, 'Errands are for the owners\' accounts.');
}

/// The chat server found no words in a file, like a PDF that is a scan.
class NoWordsInDocument extends ApiError {
  NoWordsInDocument(String name) : super(500, 'Kevin found no words in $name.');
}

/// A file that is on the chat server.
class SentDocument {
  SentDocument(this.file, this.textLength);

  /// What [Api.send] needs in `files`.
  final Map<String, dynamic> file;

  /// How many letters the server found in it.
  final int textLength;
}

class Conversation {
  // The title is made from the chat's words: no marks that turn it around.
  Conversation(this.id, String title, this.updatedAt, {this.archived = false})
    : title = withoutDirectionMarks(title);
  final String id;
  final String title;
  final DateTime? updatedAt;

  /// In the "Home" list (home_chats.dart), not the normal one.
  final bool archived;
}

/// What the errand server's quick door did (Api.quick): Kevin's answer, and
/// "weather" or "home" (Home Assistant; "lights" from an older server).
class QuickAnswer {
  const QuickAnswer(this.text, this.kind, {this.form = '', this.step});
  final String text;
  final String kind;

  /// The same JSON line a chat tool writes. For a timer or an alarm
  /// ("clock"): the clock app's step (music.dart reads it). For the weather:
  /// the card (weather_card.dart reads it).
  final String form;

  /// A step that the app made itself, and that no form from a server can ask
  /// for: a call (call_ask.dart).
  final MusicStep? step;

  /// Something Home Assistant did or answered ("home"; "lights" from an
  /// older server).
  bool get house => kind == 'home' || kind == 'lights';

  /// The tools a chat model answer would have used for the same ask.
  List<String> get tools {
    if (house) return const ['home'];
    if (kind == 'clock' || kind == 'phone') return [kind];
    return const [];
  }

  /// The weather card, or null when this answer has none.
  WeatherCard? get weather => kind == 'weather' ? weatherCard(form) : null;

  /// What the clock app or a setting of this phone should do: one step, or
  /// none.
  List<MusicStep> get steps {
    if (kind != 'clock' && kind != 'phone') return const [];
    final onlyStep = step ?? musicStep(form);
    if (onlyStep == null) return const [];
    return [onlyStep];
  }
}

/// The sender of a saved quick answer from the house (Home Assistant).
const quickHomeSender = 'Kevin (home)';

class Message {
  Message({
    required this.id,
    required this.fromUser,
    required this.text,
    required this.tools,
    required this.pictures,
    required this.failed,
    this.documents = const [],
    this.videos = const [],
    this.music = const [],
    this.apps = const [],
    this.weather,
    this.place,
    this.proposals = const [],
    this.isOffline = false,
  });
  final String id;
  final bool fromUser;
  final String text;
  final List<String> tools;
  final List<String> pictures; // paths on the server, e.g. /images/...
  final bool failed;

  /// The names of the files the person sent with the message.
  final List<String> documents;

  /// Clips Kevin made: paths on the server, `/videos/<signature>/<file>`.
  /// The picture with the same number in [pictures] is the clip's first frame.
  final List<String> videos;

  /// What Kevin asked the music app on this device to do (music.dart).
  final List<MusicStep> music;

  /// Store cards for apps Kevin found (app_card.dart), from the tool output.
  final List<AppCard> apps;

  /// The weather card, from the tool output (weather_card.dart).
  final WeatherCard? weather;

  /// The place card, from the tool output (place_card.dart).
  final PlaceCard? place;

  /// The ids of what Kevin wants to do (proposal.dart).
  final List<String> proposals;

  /// The model on the phone was asked, or answered. The server knows nothing
  /// of this message.
  final bool isOffline;

  // The exact form of a clip's address, and any text that looks like a link
  // to one (the model sometimes changes a letter when it copies the link).
  static final _clip = RegExp(r'/videos/[0-9a-f]{32}/kevin_\d{5}_\.mp4');
  static final _clipLink = RegExp(
    r'(\[[^\]]*\]\()?(https?://[^\s)]+)?/videos/[^\s)]*\.mp4\)?',
  );

  static Message fromJson(Map<String, dynamic> m) {
    final text = StringBuffer();
    final tools = <String>[];
    final videos = <String>[];
    final music = <MusicStep>[];
    final apps = <AppCard>[];
    WeatherCard? weather;
    PlaceCard? place;
    final proposals = <String>[];
    for (final part in (m['content'] as List? ?? const [])) {
      if (part is! Map) continue;
      if (part['type'] == 'text') {
        final t = part['text'];
        final s = t is String ? t : (t is Map ? '${t['value'] ?? ''}' : '');
        if (s.isNotEmpty) {
          if (text.isNotEmpty) text.write('\n\n');
          text.write(s);
        }
      } else if (part['type'] == 'tool_call') {
        final name = '${(part['tool_call'] as Map?)?['name'] ?? ''}';
        // "search_wikipedia_mcp_wikipedia" -> "wikipedia". The music tools
        // live on the errand server, but what they do is music.
        final tool = name.split('_mcp_').first;
        final server = tool == 'play_music' || tool == 'control_music'
            ? 'music'
            : tool == 'navigate'
            ? 'maps'
            : _clockTools.contains(tool)
            ? 'clock'
            : _phoneTools.contains(tool)
            ? 'phone'
            : tool == 'find_app'
            ? 'apps'
            : tool == weatherTool
            ? 'weather'
            : tool == placeTool
            ? 'map'
            : name.contains('_mcp_')
            ? name.split('_mcp_').last
            : name;
        if (server.isNotEmpty && !tools.contains(server)) tools.add(server);
        // The tool's own words hold the true address of a clip.
        final raw = (part['tool_call'] as Map?)?['output'];
        if (raw is String) {
          // Chips and cards show names from emails and stores: no marks.
          final out = withoutDirectionMarks(raw);
          for (final m in _clip.allMatches(out)) {
            if (!videos.contains(m[0])) videos.add(m[0]!);
          }
          // Device steps only from the errand server's device tools: a web
          // page or an email in another tool's output could fake one.
          if (deviceServers.contains(server)) {
            final step = musicStep(out);
            if (step != null) music.add(step);
          }
          // Cards only from find_app: another tool's output can hold text
          // other people wrote (a web page, an email), which could fake one.
          if (tool == 'find_app') {
            for (final c in appCards(out)) {
              if (!apps.contains(c)) apps.add(c);
            }
          }
          // As above: a card only from the weather tool. The last one wins,
          // because a first look can be for the wrong day.
          if (tool == weatherTool) weather = weatherCard(out) ?? weather;
          if (tool == placeTool) place = placeCard(out) ?? place;
          if (name.endsWith('_mcp_errands') && proposalTools.contains(tool)) {
            final id = proposalId(out);
            if (id != null) proposals.add(id);
          }
        }
      }
    }
    if (text.isEmpty && m['text'] is String) text.write(m['text']);
    // A quick answer from the house (Api.saveQuick) has no tool call; its
    // sender says where it came from. This only sorts the chat lists.
    if (m['isCreatedByUser'] != true &&
        m['sender'] == quickHomeSender &&
        tools.isEmpty) {
      tools.add('home');
    }
    var shown = text.toString().replaceAll(spokenHint, '');
    if (m['isCreatedByUser'] != true) {
      if (videos.isEmpty) {
        videos.addAll({for (final m in _clip.allMatches(shown)) m[0]!});
      }
      // The app shows a player; the bare link in the text is only noise.
      if (videos.isNotEmpty) {
        shown = shown
            .replaceAll(_clipLink, '')
            .replaceAll(RegExp(r'\n{3,}'), '\n\n');
      }
    }
    final pictures = <String>[
      for (final a in (m['attachments'] as List? ?? const []))
        if (a is Map && isPicturePath(a['filepath']) && a['width'] != null)
          a['filepath'] as String,
      // A photo the person sent with the message.
      for (final f in (m['files'] as List? ?? const []))
        if (f is Map &&
            isPicturePath(f['filepath']) &&
            '${f['type']}'.startsWith('image/'))
          f['filepath'] as String,
    ];
    return Message(
      id: '${m['messageId']}',
      fromUser: m['isCreatedByUser'] == true,
      text: withoutDirectionMarks(shown).trim(),
      tools: tools,
      pictures: pictures,
      documents: _documentNames(m),
      failed: m['error'] == true || _hasErrorPart(m['content']),
      videos: videos,
      music: m['isCreatedByUser'] == true ? const [] : music,
      apps: m['isCreatedByUser'] == true ? const [] : apps,
      weather: m['isCreatedByUser'] == true ? null : weather,
      place: m['isCreatedByUser'] == true ? null : place,
      proposals: m['isCreatedByUser'] == true ? const [] : proposals,
    );
  }
}

/// The names of the files in a message from the server. Photos don't count.
List<String> _documentNames(Map<dynamic, dynamic> message) {
  final names = <String>[];
  for (final file in message['files'] as List? ?? const []) {
    if (file is! Map || '${file['type']}'.startsWith('image/')) continue;
    final name = file['filename'];
    if (name is String) names.add(withoutDirectionMarks(name));
  }
  return names;
}

class Errand {
  Errand(this.id, this.text, this.state, this.lastResult);
  final String id;
  final String text; // what it does, in plain words (written by the server)
  final String state; // "live" or "waiting" (for a person's yes)
  final String? lastResult;
}

/// Something Kevin says at a set time ("remind me at 5").
class Reminder {
  Reminder(this.id, this.at, this.text, {this.source, this.link});
  final String id;
  final DateTime at;
  final String text;

  /// The app Kevin read it in, like "email". Null when the person asked.
  final String? source;

  /// Opens the item Kevin read it in, or null.
  final String? link;

  /// Null when a part is missing or the time is not a time.
  static Reminder? from(dynamic json) {
    if (json is! Map) return null;
    final id = json['id'], text = json['text'];
    final at = DateTime.tryParse('${json['at']}');
    if (id is! String || text is! String || at == null) return null;
    final source = json['source'];
    return Reminder(
      id,
      at.toLocal(),
      withoutDirectionMarks(text),
      source: source is String ? source : null,
      link: linkIn(json),
    );
  }
}

/// One thing Kevin remembers, or wants to.
class SavedMemory {
  SavedMemory(
    this.name,
    this.content, {
    this.source = '',
    this.waits = false,
    this.isFromOthers = false,
    this.canChange = true,
    this.isShared = false,
    this.link,
  });
  final String name;
  final String content;

  /// The app it came from, like "text". Empty for one saved in a chat.
  final String source;

  /// True until the person says yes: Kevin found it on his own.
  final bool waits;

  /// True when it is in somebody else's words.
  final bool isFromOthers;

  /// May this person change and delete it?
  final bool canChange;

  /// True for a fact of the whole household.
  final bool isShared;

  /// Opens the item Kevin read it in, or null.
  final String? link;

  /// Null when a part is missing.
  static SavedMemory? from(dynamic json) {
    if (json is! Map) return null;
    final name = json['name'], content = json['content'];
    if (name is! String || content is! String) return null;
    final waits = json['state'] == 'waiting';
    // With no writer named, a question warns that the words can be a stranger's.
    final writer = json['written_by'] ?? (waits ? 'others' : 'person');
    return SavedMemory(
      name,
      withoutDirectionMarks(content),
      source: '${json['source'] ?? ''}',
      waits: waits,
      isFromOthers: writer == 'others',
      canChange: json['can_delete'] == true,
      isShared: json['shared'] == true,
      link: linkIn(json),
    );
  }
}

/// Something the server kept from Kevin, without its words.
class HeldItem {
  HeldItem(this.at, this.source, this.reason);
  final DateTime? at;
  final String source;
  final String reason;
}

class Approval {
  Approval(this.id, this.question, this.host);
  final String id;
  final String question;
  final String host;
}

/// The name of the server's model entry for a locked phone. It has no tools.
const lockedSpecName = 'locked-phone';

/// Added to the name of a model entry for its copy that answers without
/// thinking first ("assistant" and "assistant-quick").
const quickSpecSuffix = '-quick';

/// The server has no entry for a locked phone (an older setup).
class NoLockedChat implements Exception {}

/// True when Kevin, asked on a locked phone, says the ask needs an unlock:
/// the locked entry's prompt tells him to answer with that one word.
bool asksForUnlock(String answer) =>
    answer.replaceAll(RegExp(r'[^A-Za-z]'), '').toLowerCase() == 'unlock';

/// Added to what a person SAYS to Kevin, so that his answer is good to hear:
/// short, and with nothing a voice cannot say. The chat does not show it.
const spokenHint =
    '(Spoken conversation: answer in one to three short '
    'sentences that sound natural out loud. No lists, no markdown, no emoji.)';

enum WeatherSky { clear, cloudy, rain, snow, storm, fog, wind }

/// What the sky does now at home. The server picks the word.
class Weather {
  const Weather(this.sky, {this.temp, this.unit = 'F', this.text = ''});
  final WeatherSky sky;
  final num? temp;
  final String unit, text;

  /// Water comes down: Kevin takes his umbrella.
  bool get wet => sky == WeatherSky.rain || sky == WeatherSky.storm;

  /// A few words for the top of the home screen: "41°F · Light Rain".
  String get label => [
    if (temp != null) '${temp!.round()}°$unit',
    if (text.isNotEmpty) text,
  ].join(' · ');

  static Weather? from(dynamic json) {
    if (json is! Map) return null;
    for (final sky in WeatherSky.values) {
      if (sky.name == json['sky']) {
        final temp = json['temp'];
        return Weather(
          sky,
          temp: temp is num ? temp : null,
          unit: '${json['unit'] ?? 'F'}',
          text: '${json['text'] ?? ''}',
        );
      }
    }
    return null;
  }
}

class ActivityItem {
  ActivityItem(
    this.at,
    this.what,
    this.detail, {
    this.n,
    this.source,
    this.link,
  });
  final DateTime? at;

  /// The row number on the server; needed to undo the row.
  final int? n;
  final String what;
  final String detail;

  /// For a reminder Kevin set on his own: the app he read it in.
  final String? source;

  /// Opens that item, or the to-do he added. Null when there is none.
  final String? link;
}

/// The link the server sends with what Kevin found, or null.
String? linkIn(Map<dynamic, dynamic> json) {
  final link = json['link'];
  return link is String ? link : null;
}

/// True when LibreChat saved the reply as an error: newer versions keep
/// `error: false` and put the error in a content part of type "error".
bool _hasErrorPart(dynamic content) {
  if (content is! List) return false;
  for (final part in content) {
    if (part is Map && part['type'] == 'error') return true;
  }
  return false;
}

/// [text] without the marks that turn text around (U+202A to U+202E,
/// U+2066 to U+2069): a reply could use them to hide words or fake a link.
String withoutDirectionMarks(String text) =>
    text.replaceAll(RegExp('[\u202A-\u202E\u2066-\u2069]'), '');

/// True when the newest message is Kevin's reply and it failed: then there
/// is nothing more to wait for.
bool replyFailed(List<Message> all) =>
    all.isNotEmpty && !all.last.fromUser && all.last.failed;

/// True for a picture's path on the chat server, like "/images/a/b.png".
/// The app puts it right after the server's address and sends the login
/// with it, so "@other.example/x" or "//other.example" must never pass.
bool isPicturePath(Object? path) {
  if (path is! String) return false;
  if (!path.startsWith('/')) return false;
  if (path.startsWith('//') || path.startsWith(r'/\')) return false;
  return !path.contains(RegExp(r'[\s\\]'));
}

/// The Kevin server's address as a person typed it, cleaned up: the first
/// scheme kept (the box starts with https://) and any one typed after it
/// dropped, no path or slash after the host. Null when it is not an
/// address: no host, a scheme other than https (http would send the password
/// in the clear), or a host with a space, a % or a broken scheme in it.
String? cleanServerAddress(String typed) {
  var s = typed.trim();
  // A scheme with one or more slashes, also a broken one like "https:/".
  final scheme = RegExp(r'^([a-z][a-z0-9+.-]*):/+', caseSensitive: false);
  final first = scheme.firstMatch(s);
  final kind = (first?.group(1) ?? 'https').toLowerCase();
  if (kind != 'https') return null;
  while (scheme.hasMatch(s)) {
    s = s.replaceFirst(scheme, '');
  }
  final u = Uri.tryParse('$kind://$s');
  if (u == null || u.host.isEmpty) return null;
  var host = u.host.toLowerCase();
  if (host.contains('%') || host == 'http' || host == 'https') return null;
  // Uri.host drops the brackets of an IPv6 address; an address needs them.
  if (host.contains(':')) host = '[$host]';
  final port = u.hasPort ? ':${u.port}' : '';
  return '$kind://$host$port';
}

/// Where the chat server lists Kevin's other servers. No login is needed.
const serverListPath = '/.well-known/kevin';

/// One address from the chat server's list ("errands", "ntfy"), or null if
/// the list has none. Only a clean https address counts, because the login
/// is sent there. The app never guesses a host name: on a shared domain a
/// guessed name can be somebody else's server.
String? listedAddress(dynamic serverList, String name) {
  if (serverList is! Map) return null;
  final address = serverList[name];
  if (address is! String) return null;
  return cleanServerAddress(address);
}

class Api {
  Api(
    String base, {
    this.refreshCookie,
    this.onRefreshCookie,
    this.savedCookie,
    this.runAlone,
    this.borrowedLogin,
    String? errands,
    String? calendar,
    String? mail,
    String? maps,
  }) : base = base.replaceAll(RegExp(r'/+$'), ''),
       _errandsBase = errands,
       _calendarBase = calendar,
       _mailBase = mail,
       _mapsBase = maps;

  final String base;
  String? refreshCookie;
  final FutureOr<void> Function(String?)? onRefreshCookie;

  /// Reads the renewal key that is saved on the phone. The app and the
  /// assistant panel run side by side, and each renewal replaces the key: so
  /// before a renewal, each takes the newest key the other one may have saved.
  final Future<String?> Function()? savedCookie;

  /// Runs a renewal while no other part of the app does. Two at the same time
  /// would use the same key, and the server takes each key only once.
  final Future<void> Function(Future<void> Function() renewal)? runAlone;

  /// The login of another Kevin app, when this app has none of its own.
  BorrowedLogin? borrowedLogin;

  /// The lender's renewal key. The server's pictures need it. Never renew with
  /// it: that would sign out the lender.
  String? _pictureKey;
  String? _token;

  /// When [_token] came. It lasts 15 minutes by default.
  DateTime _tokenTime = DateTime.fromMillisecondsSinceEpoch(0);
  Map<String, dynamic>? _spec;
  Map<String, dynamic>? _locked;

  /// All the model entries, as the server last gave them.
  List _allSpecs = const [];

  /// The errand server. The app starts without one and reads it from the
  /// chat server's list; a test names its own test server.
  String? _errandsBase;
  final _http = HttpClient()..connectionTimeout = const Duration(seconds: 10);

  bool get hasLogin => refreshCookie != null || borrowedLogin != null;

  Future<(int, dynamic, List<Cookie>)> _raw(
    String method,
    String path, {
    Object? body,
    bool auth = true,
    String? cookie,
    String? at,
    String? idempotencyKey,
  }) async {
    final req = await _http.openUrl(method, Uri.parse('${at ?? base}$path'));
    req.headers.set(HttpHeaders.userAgentHeader, _userAgent);
    req.headers.set(HttpHeaders.acceptHeader, 'application/json');
    if (auth && _token != null) {
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $_token');
    }
    if (cookie != null) req.headers.set(HttpHeaders.cookieHeader, cookie);
    if (idempotencyKey != null) {
      req.headers.set('Idempotency-Key', idempotencyKey);
    }
    if (body != null) {
      final bytes = utf8.encode(jsonEncode(body));
      req.headers.contentType = ContentType.json;
      // Without a length Dart sends the body in chunks, and the errand
      // server then reads an empty body.
      req.contentLength = bytes.length;
      req.add(bytes);
    }
    final res = await req.close().timeout(const Duration(seconds: 60));
    final text = await utf8
        .decodeStream(res)
        .timeout(const Duration(seconds: 60));
    dynamic json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      json = text;
    }
    return (res.statusCode, json, res.cookies);
  }

  /// [_raw], and for a GET one more try when the connection broke. After
  /// the app was in the background, the phone has often closed the saved
  /// connection, and only the first request finds out. A GET changes
  /// nothing on the server, so asking twice is safe; a POST is never sent
  /// twice.
  Future<(int, dynamic, List<Cookie>)> _again(
    String method,
    String path, {
    Object? body,
    String? at,
    String? idempotencyKey,
    bool mayRepeat = false,
  }) async {
    try {
      return await _raw(
        method,
        path,
        body: body,
        at: at,
        idempotencyKey: idempotencyKey,
      );
    } on IOException {
      if (method != 'GET' && !mayRepeat) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 300));
      return _raw(
        method,
        path,
        body: body,
        at: at,
        idempotencyKey: idempotencyKey,
      );
    }
  }

  void _keepToken(String token) {
    _token = token;
    _tokenTime = DateTime.now();
  }

  Future<void> _keepRefresh(List<Cookie> cookies) async {
    for (final c in cookies) {
      if (c.name == 'refreshToken' && c.value.isNotEmpty) {
        refreshCookie = 'refreshToken=${c.value}';
        await onRefreshCookie?.call(refreshCookie);
      }
    }
  }

  /// True when the address answers like the chat backend.
  Future<bool> reachable() async {
    final (status, _, _) = await _raw('GET', '/health', auth: false);
    return status == 200;
  }

  Future<void> login(String email, String password) async {
    final (status, json, cookies) = await _raw(
      'POST',
      '/api/auth/login',
      auth: false,
      body: {'email': email.trim(), 'password': password},
    );
    if (status == 429) {
      throw ApiError(status, 'Too many tries. Wait five minutes.');
    }
    if (status != 200 || json is! Map || json['token'] is! String) {
      throw ApiError(status, 'Wrong email or password.');
    }
    _keepToken(json['token'] as String);
    await _keepRefresh(cookies);
  }

  /// A token for another Kevin app. [refusedToken] is one that it got earlier
  /// and that a server refused. This app's token can have expired since then
  /// too, so only a new one is kept.
  Future<String> tokenToLend(String? refusedToken) async {
    if (refusedToken != null) {
      final age = DateTime.now().difference(_tokenTime);
      final isOld = age > const Duration(minutes: 1);
      if (_token == refusedToken || isOld) _token = null;
    }
    if (_token == null) await _refresh();
    return _token!;
  }

  /// A renewal that is on its way. Calls that need a login at the same
  /// time wait for this one: the server replaces the renewal key each time,
  /// so a second renewal with the old key fails, and that signed people out.
  Future<void>? _renewing;

  Future<void> _refresh() =>
      _renewing ??= _renew().whenComplete(() => _renewing = null);

  Future<String?> _saved() async {
    try {
      return await savedCookie?.call();
    } catch (_) {
      return null;
    }
  }

  Future<void> _renew() {
    final borrowed = borrowedLogin;
    if (borrowed != null) return _renewBorrowed(borrowed);
    final alone = runAlone;
    return alone == null ? _renewOwn() : alone(_renewOwn);
  }

  Future<void> _renewBorrowed(BorrowedLogin borrowed) async {
    try {
      final lent = await borrowed.renew(_token);
      _keepToken(lent.accessToken);
      _pictureKey = lent.pictureKey;
    } on SignedOut {
      _forgetBorrowed();
      rethrow;
    }
  }

  void _forgetBorrowed() {
    borrowedLogin = null;
    _pictureKey = null;
    _token = null;
  }

  Future<void> _renewOwn() async {
    var savedBefore = await _saved();
    refreshCookie = savedBefore ?? refreshCookie;
    if (refreshCookie == null) throw SignedOut();
    var (status, json, cookies) = await _raw(
      'POST',
      '/api/auth/refresh',
      auth: false,
      cookie: refreshCookie,
    );
    if (status == 401 || status == 403) {
      // The other side renewed in this same moment: its key is the new one.
      final newer = await _saved();
      if (newer != null && newer != refreshCookie) {
        refreshCookie = newer;
        savedBefore = newer;
        (status, json, cookies) = await _raw(
          'POST',
          '/api/auth/refresh',
          auth: false,
          cookie: refreshCookie,
        );
      }
    }
    // The person signed out meanwhile. Saving the new key would undo that.
    if (await _saved() != savedBefore) {
      refreshCookie = null;
      throw SignedOut();
    }
    if (status == 200 && json is Map && json['token'] is String) {
      _keepToken(json['token'] as String);
      await _keepRefresh(cookies);
      return;
    }
    // Only a clear "no" ends the login. A server that is starting up or busy
    // (502, 503) is not a reason to sign the person out.
    if (status == 200 || status == 401 || status == 403) {
      refreshCookie = null;
      await onRefreshCookie?.call(null);
      throw SignedOut();
    }
    throw ApiError(status, 'The server is busy. Try again in a minute.');
  }

  /// Another Kevin app that signs out this one waits 20 seconds at most.
  static const _longestGoodbye = Duration(seconds: 10);

  /// Signs out this app. The lender ends a borrowed login at the server.
  Future<void> logout() async {
    final borrowed = borrowedLogin;
    if (borrowed != null) {
      _forgetBorrowed();
      return borrowed.forget();
    }
    try {
      await _logoutAtServer().timeout(_longestGoodbye);
    } catch (_) {
      // Signing out must work with no network too.
    }
    _token = null;
    refreshCookie = null;
    await onRefreshCookie?.call(null);
  }

  /// The server ends the login only for a token that still works.
  Future<void> _logoutAtServer() async {
    if (_token == null) await _refresh();
    final (status, _, _) = await _raw(
      'POST',
      '/api/auth/logout',
      cookie: refreshCookie,
    );
    if (status != 401) return;
    await _refresh();
    await _raw('POST', '/api/auth/logout', cookie: refreshCookie);
  }

  /// One call with the login kept fresh: a missing or expired token is renewed
  /// once, then the call is repeated.
  Future<dynamic> _call(
    String method,
    String path, {
    Object? body,
    String? at,
    String? idempotencyKey,
    ApiError? notAllowed,
    bool mayRepeat = false,
  }) async {
    if (_token == null) await _refresh();
    var (status, json, _) = await _again(
      method,
      path,
      body: body,
      at: at,
      idempotencyKey: idempotencyKey,
      mayRepeat: mayRepeat,
    );
    if (status == 401) {
      await _refresh();
      (status, json, _) = await _again(
        method,
        path,
        body: body,
        at: at,
        idempotencyKey: idempotencyKey,
        mayRepeat: mayRepeat,
      );
    }
    // The renewal worked, so a second 401 from the errand server is not
    // "signed out": the door is not this account's, or the server could
    // not check the login right now.
    if (status == 401 && notAllowed != null) throw notAllowed;
    if (status == 401 && at != null) throw await _errandRefusal(path);
    if (status == 401) throw SignedOut();
    if (status >= 400) {
      final why = json is Map
          ? '${json['message'] ?? json['error'] ?? json}'
          : '$json';
      throw ApiError(
        status,
        why.length > 200 ? why.substring(0, 200) : why,
        hasReason: json is Map,
      );
    }
    return json;
  }

  /// Why the errand server said 401 after a good renewal. Only a plain "not an
  /// owner" from its role door (open to every account) means this account
  /// may not use errands; anything else means it could not check the login just now.
  Future<ApiError> _errandRefusal(String path) async {
    final notNow = ApiError(
      503,
      'The errand server cannot check your login now.',
    );
    if (path == '/api/voice/role') return notNow;
    try {
      final role = await _errand('GET', '/api/voice/role');
      if (role is Map && role['parent'] == false) return NotForThisAccount();
    } on SignedOut {
      rethrow; // the login ended during the check
    } catch (_) {
      // Not answered: below.
    }
    return notNow;
  }

  /// The model entries the server offers.
  Future<List> _specList() async {
    List models(dynamic cfg) =>
        ((cfg as Map)['modelSpecs'] as Map?)?['list'] as List? ?? [];
    var list = models(await _call('GET', '/api/config'));
    if (list.isEmpty) {
      // The server gives this page to everybody, so an old login is not
      // refused here: the answer only has no models in it. Get a new login
      // and ask one more time before the app says that there is no model.
      await _refresh();
      list = models(await _call('GET', '/api/config'));
    }
    if (list.isEmpty) throw ApiError(500, 'The server offers no model.');
    return _allSpecs = list;
  }

  /// The one model entry this account may use, as the server defines it.
  Future<Map<String, dynamic>> _defaultSpec() async {
    if (_spec != null) return _spec!;
    final list = await _specList();
    final pick = list.firstWhere(
      (s) => s is Map && s['default'] == true,
      orElse: () => list.first,
    );
    return _spec = Map<String, dynamic>.from(pick as Map);
  }

  /// The server's entry for a locked phone: Kevin with no tools at all.
  /// The server fixes that, so nothing in the request can add a tool.
  Future<Map<String, dynamic>> _lockedSpec() async {
    if (_locked != null) return _locked!;
    for (final spec in await _specList()) {
      if (spec is Map && spec['name'] == lockedSpecName) {
        if (_hasTools(spec)) throw NoLockedChat();
        return _locked = Map<String, dynamic>.from(spec);
      }
    }
    throw NoLockedChat();
  }

  /// The entry that answers without thinking, for the same Kevin as [spec].
  /// Null when the server has none (an older setup).
  Map<String, dynamic>? _quickSpec(Map<String, dynamic> spec) {
    for (final other in _allSpecs) {
      if (other is! Map) continue;
      if (other['name'] != '${spec['name']}$quickSpecSuffix') continue;
      // A quick copy with tools must never answer for an entry without them.
      if (_hasTools(other) && !_hasTools(spec)) return null;
      return Map<String, dynamic>.from(other);
    }
    return null;
  }

  /// The quick copy of [spec] when the server says that [text] is an easy
  /// ask, else [spec] itself. Any trouble means that Kevin thinks.
  Future<Map<String, dynamic>> _specFor(
    String text,
    Map<String, dynamic> spec,
  ) async {
    final quickSpec = _quickSpec(spec);
    if (quickSpec == null) return spec;
    try {
      final json = await _errand(
        'POST',
        '/api/effort',
        body: {'text': text},
      ).timeout(effortPatience);
      if (json is Map && json['think'] == false) return quickSpec;
    } catch (_) {
      // Not sorted: he thinks, as before.
    }
    return spec;
  }

  /// How long the easy or hard check may take. The server gives up after 3
  /// seconds itself, and normally needs far less than one.
  static const effortPatience = Duration(seconds: 4);

  /// True when the server's entry [spec] lists tool servers. A locked-phone
  /// entry that does is a server mistake, and is not used.
  bool _hasTools(Map spec) {
    final servers = spec['mcpServers'];
    return servers is List && servers.isNotEmpty;
  }

  /// The chats, newest first. [archived]: the "Home" list instead.
  Future<List<Conversation>> conversations({bool archived = false}) async {
    final json = await _call(
      'GET',
      '/api/convos?sortBy=updatedAt&sortDirection=desc&limit=50'
          '${archived ? '&isArchived=true' : ''}',
    );
    final list = json is Map ? (json['conversations'] as List? ?? []) : [];
    return [
      for (final c in list)
        if (c is Map)
          Conversation(
            '${c['conversationId']}',
            '${c['title'] ?? 'New chat'}',
            DateTime.tryParse('${c['updatedAt'] ?? ''}')?.toLocal(),
            archived: archived,
          ),
    ];
  }

  /// Puts a chat in the "Home" list ([on]) or back in the normal one.
  Future<void> archive(String conversationId, bool on) => _call(
    'POST',
    '/api/convos/archive',
    body: {
      'arg': {'conversationId': conversationId, 'isArchived': on},
    },
  );

  Future<List<Message>> messages(String conversationId) async {
    final json = await _call('GET', '/api/messages/$conversationId');
    final list = json is List ? json : const [];
    final messages = [
      for (final m in list)
        if (m is Map) Message.fromJson(Map<String, dynamic>.from(m)),
    ];
    var documentCount = 0;
    for (final message in messages) {
      documentCount += message.documents.length;
    }
    _documentsInChat[conversationId] = documentCount;
    return messages;
  }

  /// How many files each chat holds, as last read from the server.
  final _documentsInChat = <String, int>{};

  /// How much of each file Kevin reads, in the model's word pieces (about 4
  /// letters). The server reads every file of a chat again for each answer, and
  /// does not answer at all when they don't fit, so all share a third of its room.
  Future<int> documentTokens(
    String? conversationId, {
    required int newDocuments,
  }) async {
    final preset = (await _defaultSpec())['preset'] as Map? ?? const {};
    final room = preset['maxContextTokens'];
    final roomForDocuments = (room is int ? room : _usualContextTokens) ~/ 3;
    final count = (_documentsInChat[conversationId] ?? 0) + newDocuments;
    return roomForDocuments ~/ max(1, count);
  }

  /// Sends [text]. Returns the conversation id (new for a first message).
  /// [spoken]: the person said it, and Kevin's answer will be read out loud.
  /// [files]: photos and files sent with the message, as [sendPhoto] and
  /// [sendDocument] gave them.
  /// [locked]: the phone is locked, so Kevin answers with no tools. Throws
  /// [NoLockedChat] when the server has no entry for that.
  Future<String> send(
    String text, {
    String? conversationId,
    String? parentMessageId,
    bool spoken = false,
    bool locked = false,
    List<Map<String, dynamic>>? files,
  }) async {
    var spec = locked ? await _lockedSpec() : await _defaultSpec();
    // The check only sees the words, so an ask about a photo always thinks.
    final hasFiles = files != null && files.isNotEmpty;
    if (!hasFiles) spec = await _specFor(text, spec);
    if (spoken) text = '$text\n\n$spokenHint';
    final preset = Map<String, dynamic>.from(spec['preset'] as Map? ?? {});
    final endpoint = '${preset['endpoint']}';
    var newDocuments = 0;
    for (final file in files ?? const <Map<String, dynamic>>[]) {
      if (!'${file['type']}'.startsWith('image/')) newDocuments++;
    }
    final body = <String, dynamic>{
      'text': text,
      'sender': 'User',
      'isCreatedByUser': true,
      'parentMessageId': parentMessageId ?? _noParent,
      'conversationId': conversationId,
      'messageId': _uuid(),
      'error': false,
      'endpoint': endpoint,
      'endpointType': 'custom',
      'model': preset['model'],
      'modelLabel': preset['modelLabel'],
      'spec': spec['name'],
      'maxContextTokens': preset['maxContextTokens'],
      'fileTokenLimit': await documentTokens(
        conversationId,
        newDocuments: newDocuments,
      ),
      'key': 'never',
      'isTemporary': false,
      'isRegenerate': false,
      'isContinued': false,
      'ephemeralAgent': {
        'mcp': locked ? const [] : spec['mcpServers'] ?? const [],
      },
      'timezone': DateTime.now().timeZoneName,
      'clientRequestId': _uuid(),
      'generationProtocolVersion': 2,
      if (hasFiles) 'files': files,
    }..removeWhere((_, v) => v == null);
    final json = await _call('POST', '/api/agents/chat/$endpoint', body: body);
    final id = json is Map
        ? (json['conversationId'] ?? json['streamId'])
        : null;
    if (id is! String) throw ApiError(500, 'The server did not start a reply.');
    return id;
  }

  /// The errand server's quick door: the weather now, a timer or an alarm
  /// on this phone, or one sentence for Home Assistant's own matcher ("turn on the TV"), done in about a second
  /// without the chat model. Returns Kevin's
  /// answer, or null when the ask is not one of those (then ask [send]).
  /// It never throws and never signs out: on any trouble the chat model
  /// gets the ask, as before.
  Future<QuickAnswer?> quick(String text) async {
    try {
      final json = await _errand(
        'POST',
        '/api/quick',
        // "clock": this app runs a timer or an alarm from the answer.
        // "phone": it also cancels those, and changes settings of the phone.
        body: {'text': text, 'clock': true, 'phone': true},
      ).timeout(quickPatience);
      return _quickAnswer(json);
    } catch (_) {
      // Not handled. The chat model gets the ask.
    }
    return null;
  }

  /// What a quick door answered, or null when it did not handle the ask.
  QuickAnswer? _quickAnswer(dynamic json) {
    if (json is! Map || json['handled'] != true) return null;
    if (json['text'] is! String) return null;
    final said = withoutDirectionMarks(json['text'] as String).trim();
    if (said.isEmpty) return null;
    final kind = '${json['kind'] ?? ''}';
    final form = json['form'] is String ? json['form'] as String : '';
    // An answer for the phone without a step it can run would only say "done".
    final needsStep = kind == 'clock' || kind == 'phone';
    if (needsStep && musicStep(form) == null) return null;
    return QuickAnswer(said, kind, form: form);
  }

  /// [quick] for a locked phone. The server does only what is safe for
  /// anyone who holds the phone, and null means that the ask needs the
  /// unlock or the chat. An older server has only the weather here.
  Future<QuickAnswer?> quickLocked(String text) async {
    try {
      final json = await _errand(
        'POST',
        '/api/quick/locked',
        body: {'text': text, 'clock': true, 'phone': true},
      ).timeout(quickPatience);
      return _quickAnswer(json);
    } on ApiError catch (error) {
      if (error.status == 404) return quickWeather(text);
      return null;
    } catch (_) {
      return null;
    }
  }

  /// The weather now, for a locked phone. Unlike [quick] this door never
  /// reaches the house. Null when the ask is not about the weather, or the
  /// server is older and has no such door.
  Future<QuickAnswer?> quickWeather(String text) async {
    try {
      final json = await _errand(
        'POST',
        '/api/quick/weather',
        body: {'text': text},
      ).timeout(quickPatience);
      if (json is! Map || json['handled'] != true) return null;
      if (json['kind'] != 'weather' || json['text'] is! String) return null;
      final said = withoutDirectionMarks(json['text'] as String).trim();
      final form = json['form'] is String ? json['form'] as String : '';
      return said.isEmpty ? null : QuickAnswer(said, 'weather', form: form);
    } catch (_) {
      return null;
    }
  }

  /// How long [quick] may take before the ask goes to the chat model. The
  /// server gives Home Assistant 5 seconds to connect and 5 to answer, and
  /// says "it was slow" itself after that, so it always answers before this.
  /// Giving up first could make the model do the same thing a second time.
  static Duration quickPatience = const Duration(seconds: 15);

  /// Saves a quick ask and its answer into the chat [conversationId], so
  /// they are there like any other message. The chat server can only save
  /// into a chat that already exists, so a new chat keeps them on the
  /// screen only. Returns the id of the saved answer, or null when the
  /// answer is not saved (then the ask may be, alone, as a side branch).
  Future<String?> saveQuick(
    String conversationId, {
    required String? parentMessageId,
    required String ask,
    required QuickAnswer answer,
  }) async {
    try {
      final spec = await _defaultSpec();
      final preset = Map<String, dynamic>.from(spec['preset'] as Map? ?? {});
      final askId = _uuid(), answerId = _uuid();
      final common = {
        'conversationId': conversationId,
        'endpoint': '${preset['endpoint']}',
        'model': preset['model'],
      };
      await _call(
        'POST',
        '/api/messages/$conversationId',
        body: {
          ...common,
          'messageId': askId,
          'parentMessageId': parentMessageId ?? _noParent,
          'text': ask,
          'sender': 'User',
          'isCreatedByUser': true,
        },
      );
      await _call(
        'POST',
        '/api/messages/$conversationId',
        body: {
          ...common,
          'messageId': answerId,
          'parentMessageId': askId,
          'text': answer.text,
          if (answer.weather != null) 'content': _weatherContent(answer),
          // Marks an answer from the house, so the chat still sorts into the
          // Home list (home_chats.dart). The text alone holds no tool.
          'sender': answer.house
              ? quickHomeSender
              : '${preset['modelLabel'] ?? 'Kevin'}',
          'isCreatedByUser': false,
        },
      );
      return answerId;
    } catch (_) {
      return null;
    }
  }

  /// A quick weather answer in the parts the chat model's own answer has, so
  /// the card is still there when the chat is opened again.
  static List<Map<String, dynamic>> _weatherContent(QuickAnswer answer) => [
    {
      'type': 'tool_call',
      'tool_call': {
        'id': 'call_${_uuid()}',
        'name': '${weatherTool}_mcp_errands',
        'args': '{}',
        'type': 'tool_call',
        'progress': 1,
        'output': answer.form,
      },
    },
    {'type': 'text', 'text': answer.text},
  ];

  /// Puts a photo on the chat server, for the next message. Kevin sees it
  /// with the message; the picture tool can change it. Returns what [send]
  /// needs in `files`.
  Future<Map<String, dynamic>> sendPhoto(Photo photo) async {
    if (_token == null) await _refresh();
    var (status, json) = await _postPhoto(photo);
    if (status == 401) {
      await _refresh();
      (status, json) = await _postPhoto(photo);
    }
    if (status == 401) throw SignedOut();
    if (status >= 400 || json is! Map || json['filepath'] is! String) {
      throw ApiError(status, 'The photo could not be sent.');
    }
    return {
      for (final k in const ['file_id', 'filepath', 'type', 'width', 'height'])
        k: json[k],
    };
  }

  Future<(int, dynamic)> _postPhoto(Photo photo) => _postFile(
    '/api/files/images',
    name: 'photo.jpg',
    type: 'image/jpeg',
    bytes: photo.bytes,
    extraFields: {'width': '${photo.width}', 'height': '${photo.height}'},
  );

  /// Puts a file on the chat server, for the next message. The server takes
  /// the words out of it, and Kevin reads those with the message. Throws
  /// [NoWordsInDocument] for a PDF that is a scan.
  Future<SentDocument> sendDocument(Document document) async {
    if (_token == null) await _refresh();
    var (status, json) = await _postDocument(document);
    if (status == 401) {
      await _refresh();
      (status, json) = await _postDocument(document);
    }
    if (status == 401) throw SignedOut();
    if (json is Map && json['message'] == 'No text found in document') {
      throw NoWordsInDocument(document.name);
    }
    if (status >= 400 || json is! Map || json['filepath'] is! String) {
      throw ApiError(status, 'Kevin could not read ${document.name}.');
    }
    final text = json['text'];
    final textLength = text is String ? text.length : 0;
    if (textLength > _mostLetters) {
      throw ApiError(413, '${document.name} is too long for Kevin to read.');
    }
    return SentDocument({
      for (final key in const ['file_id', 'filepath', 'type', 'filename'])
        key: json[key],
    }, textLength);
  }

  /// The chat server refuses a message with more letters than this in its files.
  static const _mostLetters = 1000000;

  Future<(int, dynamic)> _postDocument(Document document) => _postFile(
    '/api/files',
    name: document.name,
    type: document.type,
    bytes: document.bytes,
    // "context": take the words out, and give them to the model.
    extraFields: {'tool_resource': 'context'},
  );

  /// Sends one file to the chat server, as its own web page does.
  Future<(int, dynamic)> _postFile(
    String path, {
    required String name,
    required String type,
    required Uint8List bytes,
    required Map<String, String> extraFields,
  }) async {
    final spec = await _defaultSpec();
    final preset = spec['preset'] as Map? ?? const {};
    final boundary = 'kevin-${_uuid()}';
    final fields = {
      'file_id': _uuid(),
      'endpoint': '${preset['endpoint']}',
      'endpointType': 'custom',
      'message_file': 'true',
      ...extraFields,
    };
    final body = BytesBuilder(copy: false);
    fields.forEach(
      (k, v) => body.add(
        utf8.encode(
          '--$boundary\r\n'
          'Content-Disposition: form-data; name="$k"\r\n\r\n$v\r\n',
        ),
      ),
    );
    // The server decodes the name. Encoded, it can't break out of the header.
    final safeName = Uri.encodeComponent(name);
    body.add(
      utf8.encode(
        '--$boundary\r\n'
        'Content-Disposition: form-data; name="file"; filename="$safeName"\r\n'
        'Content-Type: $type\r\n\r\n',
      ),
    );
    body.add(bytes);
    body.add(utf8.encode('\r\n--$boundary--\r\n'));
    final req = await _http.postUrl(Uri.parse('$base$path'));
    req.headers.set(HttpHeaders.userAgentHeader, _userAgent);
    req.headers.set(HttpHeaders.acceptHeader, 'application/json');
    if (_token != null) {
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $_token');
    }
    req.headers.set(
      HttpHeaders.contentTypeHeader,
      'multipart/form-data; boundary=$boundary',
    );
    req.add(body.takeBytes());
    final res = await req.close().timeout(const Duration(seconds: 120));
    final text = await utf8.decodeStream(res);
    try {
      return (res.statusCode, jsonDecode(text));
    } on FormatException {
      return (res.statusCode, text);
    }
  }

  /// True while the server is still writing the reply.
  Future<bool> replying(String conversationId) async {
    final json = await _call(
      'GET',
      '/api/agents/chat/status/$conversationId?generationProtocolVersion=2',
    );
    return json is Map && json['active'] == true;
  }

  // --- errands (a second small server, same login) ---------------------------

  /// The chat server's list of Kevin's other servers, or null if it has none.
  Future<dynamic> serverList() async {
    final (status, json, _) = await _raw('GET', serverListPath, auth: false);
    return status == 200 ? json : null;
  }

  /// The errand server's address, from the chat server's list. Asked once.
  Future<String> _errands() async {
    final known = _errandsBase;
    if (known != null) return known;
    final listed = listedAddress(await serverList(), 'errands');
    if (listed == null) {
      throw ApiError(503, 'This Kevin server lists no errand server.');
    }
    return _errandsBase = listed;
  }

  /// One call to the errand server, with the login kept fresh.
  Future<dynamic> _errand(String method, String path, {Object? body}) async =>
      _call(method, path, body: body, at: await _errands());

  String? _mapsBase;

  /// Kevin Maps' address, from the chat server's list. Asked once.
  Future<String> _mapsAddress() async {
    final known = _mapsBase;
    if (known != null) return known;
    final listed = listedAddress(await serverList(), 'maps');
    if (listed == null) {
      throw ApiError(503, 'This Kevin server has no Kevin Maps.');
    }
    return _mapsBase = listed;
  }

  /// The drive from this phone to a place, with the traffic of now.
  Future<PlaceTrip> placeTrip(MapPoint here, MapPoint place) async {
    final answer = await _call(
      'POST',
      '/v1/routes',
      body: {
        'mode': 'drive',
        'stops': [here.toJson(), place.toJson()],
      },
      at: await _mapsAddress(),
      notAllowed: ApiError(403, 'This account may not use Kevin Maps.'),
      // It changes nothing on the server.
      mayRepeat: true,
    );
    final trip = PlaceTrip.from(answer);
    if (trip == null) throw ApiError(502, 'The server sent no route.');
    return trip;
  }

  /// One tile of the map, or null where the map has none. It is public data,
  /// so no login goes with it.
  Future<Uint8List?> mapTile(TileAddress tile) async {
    final path = '/v1/map/tiles/${tile.zoom}/${tile.x}/${tile.y}';
    final address = Uri.parse('${await _mapsAddress()}$path');
    final req = await _http.getUrl(address);
    req.headers.set(HttpHeaders.userAgentHeader, _userAgent);
    final res = await req.close().timeout(const Duration(seconds: 30));
    if (res.statusCode != HttpStatus.ok) {
      await res.drain<void>();
      if (res.statusCode == HttpStatus.noContent) return null;
      throw ApiError(res.statusCode, 'The map could not be loaded.');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in res) {
      bytes.add(chunk);
    }
    return bytes.takeBytes();
  }

  /// What Kevin wants to do and this person has not answered yet.
  Future<List<Proposal>> proposals() async {
    final json = await _errand('GET', '/api/proposals');
    final found = <Proposal>[];
    for (final item in (json is List ? json : const [])) {
      final proposal = Proposal.from(item);
      if (proposal != null) found.add(proposal);
    }
    return found;
  }

  Future<Proposal> proposal(String id) async =>
      _readProposal(await _errand('GET', '/api/proposals/$id'));

  /// Tells the errand server what became of it. A 409 means another phone was
  /// first.
  Future<Proposal> moveProposal(
    String id,
    String state, {
    Map<String, dynamic>? result,
  }) async => _readProposal(
    await _errand(
      'POST',
      '/api/proposals/$id',
      body: {'state': state, 'result': result},
    ),
  );

  Proposal _readProposal(dynamic json) {
    final proposal = Proposal.from(json);
    if (proposal == null) throw ApiError(502, 'The server sent no proposal.');
    return proposal;
  }

  String? _calendarBase;

  /// Kevin Calendar's address, from the chat server's list. Asked once.
  Future<String> _calendarAddress() async {
    final known = _calendarBase;
    if (known != null) return known;
    final listed = listedAddress(await serverList(), 'calendar');
    if (listed == null) {
      throw ApiError(503, 'This Kevin server has no Kevin Calendar.');
    }
    return _calendarBase = listed;
  }

  /// One call to Kevin Calendar with this person's login.
  Future<dynamic> calendar(
    String method,
    String path, {
    Object? body,
    String? idempotencyKey,
  }) async => _call(
    method,
    path,
    body: body,
    at: await _calendarAddress(),
    idempotencyKey: idempotencyKey,
    notAllowed: ApiError(403, 'This account may not use Kevin Calendar.'),
    // Kevin Calendar knows the key of a write that it has seen.
    mayRepeat: idempotencyKey != null,
  );

  String? _tasksBase;

  /// Kevin Tasks' address, from the chat server's list. Asked once.
  Future<String> _tasksAddress() async {
    final known = _tasksBase;
    if (known != null) return known;
    final listed = listedAddress(await serverList(), 'tasks');
    if (listed == null) {
      throw ApiError(503, 'This Kevin server has no Kevin Tasks.');
    }
    return _tasksBase = listed;
  }

  /// One call to Kevin Tasks with this person's login.
  Future<dynamic> tasks(String method, String path) async => _call(
    method,
    path,
    at: await _tasksAddress(),
    notAllowed: ApiError(403, 'This account may not use Kevin Tasks.'),
  );

  String? _mailBase;

  /// Kevin Email's address, from the chat server's list. Asked once.
  Future<String> _mailAddress() async {
    final known = _mailBase;
    if (known != null) return known;
    final listed = listedAddress(await serverList(), 'mail');
    if (listed == null) {
      throw ApiError(503, 'This Kevin server has no Kevin Email.');
    }
    return _mailBase = listed;
  }

  /// One call to Kevin Email with this person's login. A write is never
  /// repeated by itself: an email could go out twice.
  Future<dynamic> mail(
    String method,
    String path, {
    Object? body,
    String? idempotencyKey,
  }) async => _call(
    method,
    path,
    body: body,
    at: await _mailAddress(),
    idempotencyKey: idempotencyKey,
    notAllowed: ApiError(403, 'This account may not use Kevin Email.'),
  );

  Future<List<Errand>> errands() async {
    final json = await _errand('GET', '/api/errands');
    return [
      for (final e in (json is List ? json : const []))
        if (e is Map)
          Errand(
            '${e['id']}',
            withoutDirectionMarks('${e['text']}'),
            '${e['state']}',
            e['last_result'] is String
                ? withoutDirectionMarks(e['last_result'] as String)
                : null,
          ),
    ];
  }

  Future<void> undoErrand(String id) => _errand('DELETE', '/api/errands/$id');

  Future<List<Approval>> approvals() async {
    final json = await _errand('GET', '/api/approvals');
    return [
      for (final a in (json is List ? json : const []))
        if (a is Map)
          Approval(
            '${a['id']}',
            withoutDirectionMarks('${a['question']}'),
            withoutDirectionMarks('${a['host']}'),
          ),
    ];
  }

  Future<void> answerApproval(String id, bool allow) =>
      _errand('POST', '/api/approvals/$id', body: {'allow': allow});

  /// The reminders of the coming week, and those of the last 12 hours. Every
  /// account may ask (kevin-server 0.3.17).
  Future<List<Reminder>> reminders() async {
    final json = await _errand('GET', '/api/reminders');
    // Not an empty list: that would take back the alarms.
    if (json is! List) throw ApiError(502, 'The errand server sent no list.');
    final found = <Reminder>[];
    for (final item in json) {
      final reminder = Reminder.from(item);
      if (reminder != null) found.add(reminder);
    }
    return found;
  }

  /// Takes back one coming reminder. Every account may (kevin-server 0.3.19).
  Future<void> undoReminder(String id) =>
      _errand('DELETE', '/api/reminders/$id');

  /// Takes back a reminder Kevin set on his own, and he makes no more like it
  /// (kevin-server 0.3.24). Works for one that rang too.
  Future<void> reminderNotUseful(String id) =>
      _errand('POST', '/api/not-useful/$id');

  /// For each app: may Kevin read what comes in, and remember it? A server
  /// without the inbox answers with an error.
  Future<Map<String, bool>> memorySwitches() async =>
      _switchesFrom(await _errand('GET', '/api/switches'));

  Future<Map<String, bool>> setMemorySwitch(String source, bool on) async =>
      _switchesFrom(
        await _errand(
          'POST',
          '/api/switches',
          body: {'source': source, 'on': on},
        ),
      );

  Map<String, bool> _switchesFrom(dynamic json) {
    if (json is! Map) throw ApiError(502, 'The server sent no switches.');
    final switches = <String, bool>{};
    json.forEach((source, on) {
      if (on is bool) switches['$source'] = on;
    });
    return switches;
  }

  /// What Kevin remembers for this person, and what waits for a yes.
  Future<List<SavedMemory>> memories() async {
    final json = await _errand('GET', '/api/memories');
    if (json is! List) throw ApiError(502, 'The server sent no memories.');
    final found = <SavedMemory>[];
    for (final item in json) {
      final memory = SavedMemory.from(item);
      if (memory != null) found.add(memory);
    }
    return found;
  }

  /// The person's yes or no to a memory that waits.
  Future<void> answerMemory(String name, bool keep) => _errand(
    'POST',
    '/api/memories/${Uri.encodeComponent(name)}',
    body: {'keep': keep},
  );

  /// The tasks Kevin found that wait for a yes (kevin-server 0.3.36).
  Future<List<FoundTask>> foundTasks() async {
    final json = await _errand('GET', '/api/found-tasks');
    if (json is! List) throw ApiError(502, 'The server sent no tasks.');
    final found = <FoundTask>[];
    for (final item in json) {
      final task = FoundTask.from(item);
      if (task != null) found.add(task);
    }
    return found;
  }

  /// The person's yes or no. A yes puts it on their list in Kevin Tasks.
  Future<void> answerFoundTask(String id, bool keep) => _errand(
    'POST',
    '/api/found-tasks/${Uri.encodeComponent(id)}',
    body: {'keep': keep},
  );

  /// Saves what the person typed. The server's guard can refuse it, and says
  /// why (kevin-server 0.3.23).
  Future<void> addMemory(String content) =>
      _errand('POST', '/api/memories', body: {'content': content});

  Future<void> changeMemory(String name, String content) => _errand(
    'PUT',
    '/api/memories/${Uri.encodeComponent(name)}',
    body: {'content': content},
  );

  Future<void> deleteMemory(String name) =>
      _errand('DELETE', '/api/memories/${Uri.encodeComponent(name)}');

  /// What the server's guard kept from Kevin, newest first.
  Future<List<HeldItem>> heldItems() async {
    final json = await _errand('GET', '/api/held');
    return [
      for (final item in (json is List ? json : const []))
        if (item is Map)
          HeldItem(
            DateTime.tryParse('${item['at']}')?.toLocal(),
            '${item['source']}',
            '${item['reason']}',
          ),
    ];
  }

  /// This person's own phone topic and its login, for nudges.
  Future<dynamic> pushLogin() => _errand('GET', '/api/push');

  Future<List<ActivityItem>> activity() async {
    final json = await _errand('GET', '/api/activity');
    return [
      for (final a in (json is List ? json : const []))
        if (a is Map)
          ActivityItem(
            DateTime.tryParse('${a['at']}')?.toLocal(),
            '${a['what']}',
            withoutDirectionMarks('${a['detail'] ?? ''}'),
            n: a['n'] is int ? a['n'] as int : null,
            source: a['source'] is String ? a['source'] as String : null,
            link: linkIn(a),
          ),
    ];
  }

  /// One call that carries sound: [wav] or [json] goes in, bytes come back.
  Future<Uint8List> _sound(String path, {Uint8List? wav, Object? json}) async {
    Future<(int, Uint8List)> once() async {
      final errands = await _errands();
      final req = await _http.openUrl('POST', Uri.parse('$errands$path'));
      req.headers.set(HttpHeaders.userAgentHeader, _userAgent);
      if (_token != null) {
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $_token');
      }
      final body = wav ?? Uint8List.fromList(utf8.encode(jsonEncode(json)));
      req.headers.contentType = wav != null
          ? ContentType('audio', 'wav')
          : ContentType.json;
      req.contentLength = body.length;
      req.add(body);
      final res = await req.close().timeout(const Duration(seconds: 60));
      final got = BytesBuilder(copy: false);
      await for (final part in res) {
        got.add(part);
      }
      return (res.statusCode, got.takeBytes());
    }

    if (_token == null) await _refresh();
    var (status, bytes) = await once();
    if (status == 401) {
      await _refresh();
      (status, bytes) = await once();
    }
    if (status == 401) throw SignedOut();
    if (status >= 400) throw ApiError(status, 'The voice server said no.');
    return bytes;
  }

  /// The words in one recorded sentence ([wav]: 16 kHz, 16 bit, one channel).
  /// Empty when nothing was understood. The home server does the hearing.
  Future<String> hear(Uint8List wav) async {
    final json = jsonDecode(
      utf8.decode(await _sound('/api/voice/stt', wav: wav)),
    );
    return json is Map ? '${json['text'] ?? ''}'.trim() : '';
  }

  /// The sound of [text] in Kevin's voice, as a .wav file.
  Future<Uint8List> say(String text, {String? voice}) =>
      _sound('/api/voice/tts', json: {'text': text, 'voice': ?voice});

  /// Kevin's voice for this account, and the voices to pick from.
  Future<VoiceChoice> voiceChoice() async =>
      VoiceChoice.fromJson(await _errand('GET', '/api/voice/choice'));

  /// Pick Kevin's voice for this account.
  Future<VoiceChoice> chooseVoice(String id) async => VoiceChoice.fromJson(
    await _errand('POST', '/api/voice/choice', body: {'voice': id}),
  );

  /// The weather at home, or null when the server has none. The home screen
  /// works without it, so no error leaves this call but a lost login.
  Future<Weather?> weather() async {
    try {
      return Weather.from(await _errand('GET', '/api/weather'));
    } on SignedOut {
      rethrow;
    } catch (_) {
      return null;
    }
  }

  /// Take back a to-do item or a calendar event Kevin added.
  Future<void> undoActivity(int n) => _errand('POST', '/api/activity/$n/undo');

  /// Stop nudges that contain [word].
  Future<void> muteNudges(String word) =>
      _errand('POST', '/api/mutes', body: {'word': word});

  /// The words that stop a nudge for this person, sorted.
  Future<List<String>> mutedWords() async {
    final json = await _errand('GET', '/api/mutes');
    if (json is! List) return [];
    return [
      for (final word in json)
        if (word is String) word,
    ];
  }

  /// Nudges that contain [word] are allowed again.
  Future<void> unmuteNudges(String word) =>
      _errand('POST', '/api/mutes', body: {'word': word, 'stop': false});

  /// This person's quiet hours: when Kevin does not buzz their phone.
  Future<QuietHours> quietHours() async =>
      QuietHours.fromJson(await _errand('GET', '/api/quiet'));

  /// This person's own quiet hours, in whole hours (0 to 23).
  Future<QuietHours> setQuietHours(int from, int to) async =>
      QuietHours.fromJson(
        await _errand('POST', '/api/quiet', body: {'from': from, 'to': to}),
      );

  /// Back to the household's quiet hours.
  Future<QuietHours> useHouseQuietHours() async => QuietHours.fromJson(
    await _errand('POST', '/api/quiet', body: {'reset': true}),
  );

  /// Where this person's weather is for: their own ZIP code, or the house.
  Future<WeatherPlace> weatherPlace() async =>
      WeatherPlace.fromJson(await _errand('GET', '/api/place'));

  /// This person's weather by ZIP code. A wrong ZIP code is an ApiError: 400
  /// for one that is not 5 digits, 404 for one the server does not know.
  Future<WeatherPlace> setWeatherPlace(String zip) async =>
      WeatherPlace.fromJson(
        await _errand('POST', '/api/place', body: {'zip': zip}),
      );

  /// Back to the house's weather.
  Future<WeatherPlace> useHouseWeather() async => WeatherPlace.fromJson(
    await _errand('POST', '/api/place', body: {'reset': true}),
  );

  /// The email of the signed-in account, or null when the server sends none.
  Future<String?> accountEmail() async {
    final json = await _call('GET', '/api/user');
    if (json is! Map) return null;
    final email = json['email'];
    return email is String && email.isNotEmpty ? email : null;
  }

  /// The bytes of one picture: for the full-screen view, saving and sharing.
  Future<Uint8List> picture(String path) =>
      _bytesAt('$base$path', () => pictureHeaders);

  /// Headers for a byte read from the errand server: the login only.
  Map<String, String> get errandHeaders => {
    HttpHeaders.userAgentHeader: _userAgent,
    if (_token != null) HttpHeaders.authorizationHeader: 'Bearer $_token',
  };

  /// GET bytes with [headers] (read again after a renewed login).
  Future<Uint8List> _bytesAt(
    String url,
    Map<String, String> Function() headers,
  ) async {
    for (var attempt = 0; ; attempt++) {
      final req = await _http.getUrl(Uri.parse(url));
      headers().forEach(req.headers.set);
      final res = await req.close().timeout(const Duration(seconds: 60));
      if (res.statusCode == 200) {
        final out = BytesBuilder(copy: false);
        await for (final chunk in res) {
          out.add(chunk);
        }
        return out.takeBytes();
      }
      await res.drain<void>();
      // The login for pictures is short-lived. Renew it one time.
      if (res.statusCode == 401 && attempt == 0) {
        await _refresh();
        continue;
      }
      if (res.statusCode == 401) throw SignedOut();
      throw ApiError(res.statusCode, 'The picture could not be loaded.');
    }
  }

  /// The bytes of one clip. No login is sent: the clip's address is signed,
  /// and it is served by the picture server, not by the chat server.
  Future<Uint8List> video(String path) async {
    final req = await _http.getUrl(Uri.parse('$base$path'));
    req.headers.set(HttpHeaders.userAgentHeader, _userAgent);
    final res = await req.close().timeout(const Duration(seconds: 120));
    if (res.statusCode != 200) {
      await res.drain<void>();
      throw ApiError(res.statusCode, 'The video could not be loaded.');
    }
    final out = BytesBuilder(copy: false);
    await for (final chunk in res) {
      out.add(chunk);
    }
    return out.takeBytes();
  }

  /// Headers a picture request needs.
  Map<String, String> get pictureHeaders {
    final h = {HttpHeaders.userAgentHeader: _userAgent};
    final token = _token;
    var cookie = refreshCookie;
    if (cookie == null && _pictureKey != null) {
      cookie = 'refreshToken=$_pictureKey';
    }
    if (token != null) h[HttpHeaders.authorizationHeader] = 'Bearer $token';
    if (cookie != null) h[HttpHeaders.cookieHeader] = cookie;
    return h;
  }
}

String _uuid() {
  final r = List<int>.generate(16, (_) => _rng.nextInt(256));
  r[6] = (r[6] & 0x0f) | 0x40;
  r[8] = (r[8] & 0x3f) | 0x80;
  final h = r.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
      '${h.substring(16, 20)}-${h.substring(20)}';
}

final _rng = Random.secure();

/// When Kevin holds nudges and news for this person: from [from] o'clock up
/// to [to] o'clock, local time. [own] is false for the household's hours.
class QuietHours {
  const QuietHours(this.from, this.to, {required this.own});
  final int from, to;
  final bool own;

  static QuietHours fromJson(dynamic json) {
    if (json is! Map) throw ApiError(0, 'The server sent no quiet hours.');
    final start = json['from'], end = json['to'];
    if (start is! int ||
        end is! int ||
        start < 0 ||
        start > 23 ||
        end < 0 ||
        end > 23) {
      throw ApiError(0, 'The server sent no quiet hours.');
    }
    return QuietHours(start, end, own: json['own'] == true);
  }
}

/// Where a person's weather is for: [zip] when they chose one, else the house.
class WeatherPlace {
  const WeatherPlace(this.zip);
  final String? zip;

  bool get own => zip != null;

  static WeatherPlace fromJson(dynamic json) {
    if (json is! Map) throw ApiError(0, 'The server sent no weather place.');
    final zip = json['zip'];
    if (zip is String && RegExp(r'^[0-9]{5}$').hasMatch(zip)) {
      return WeatherPlace(zip);
    }
    return const WeatherPlace(null);
  }
}

/// One of Kevin's voices: its id for the server, its name for a person.
class KevinVoice {
  const KevinVoice(this.id, this.name);
  final String id, name;
}

/// The voice that counts for this account, and the ones to pick from.
class VoiceChoice {
  const VoiceChoice(this.voice, this.choices);
  final String voice;
  final List<KevinVoice> choices;

  static VoiceChoice fromJson(dynamic json) {
    if (json is! Map || json['voice'] is! String || json['choices'] is! List) {
      throw ApiError(0, 'The server sent no voices.');
    }
    final choices = <KevinVoice>[];
    for (final c in json['choices'] as List) {
      if (c is Map && c['id'] is String && c['name'] is String) {
        choices.add(KevinVoice(c['id'] as String, c['name'] as String));
      }
    }
    return VoiceChoice(json['voice'] as String, choices);
  }
}
