// The demo: Kevin with made-up household data and no server. The server
// address screen opens it with "Try the demo", for people who have no Kevin
// server yet and for app store reviewers. Nothing leaves the phone, and
// nothing is kept: every start of the demo begins with the same data.
import 'dart:typed_data';

import 'api.dart';
import 'day_copy.dart';
import 'document.dart';
import 'found_task.dart';
import 'photo.dart';
import 'proposal.dart';

/// What Kevin answers every message in the demo.
const demoReply =
    "This is the demo, so I can't really answer yet. With your own Kevin "
    'server I would reply here, run errands for you and use your house.';

/// What the demo "hears" when the person talks to Kevin out loud.
const demoHeard = "What's on today?";

class DemoApi extends Api {
  // A login that is never sent anywhere: it only makes hasLogin true. The
  // address is what Settings shows as the server.
  DemoApi() : super('demo', refreshCookie: 'demo');

  final _chats = <Conversation>[
    Conversation('soup', 'Soup for a cold evening', DateTime(2026, 12, 14, 18)),
    Conversation('trip', 'Packing for the cabin', DateTime(2026, 12, 12, 9)),
    Conversation('lights', 'Porch lights', DateTime(2026, 12, 10, 21)),
  ];

  final _messages = <String, List<Message>>{
    'soup': [
      _message('soup1', true, 'What soup can I make with leeks and potatoes?'),
      _message(
        'soup2',
        false,
        'Leek and potato soup! Soften the leeks in butter, add diced '
            'potatoes and stock, simmer for 20 minutes, then blend.',
      ),
    ],
    'trip': [
      _message(
        'trip1',
        true,
        'What should we pack for two nights at the cabin?',
      ),
      _message(
        'trip2',
        false,
        'Warm layers, boots, a flashlight, games for the evening, and food '
            'for five meals. The forecast there says snow on Saturday.',
      ),
    ],
    'lights': [
      _message('lights1', true, 'Turn on the porch lights at sunset.'),
      _message(
        'lights2',
        false,
        "Done. I'll turn them on at sunset every day.",
        tools: const ['home'],
      ),
    ],
  };

  final _errands = <Errand>[
    Errand(
      'e1',
      'Look every morning and tell you when the library has the book you asked for.',
      'live',
      'Not in yet',
    ),
    Errand('e2', 'Remind you to water the plants every Sunday.', 'live', null),
  ];

  final _approvals = <Approval>[
    Approval(
      'a1',
      'May Kevin read library.example.com to check for your book?',
      'library.example.com',
    ),
  ];

  final _activity = <ActivityItem>[
    ActivityItem(DateTime(2026, 12, 15, 8, 0), 'todo-added', 'Buy milk', n: 3),
    ActivityItem(
      DateTime(2026, 12, 14, 9, 30),
      'fired',
      'The library page changed',
      n: 2,
    ),
    ActivityItem(
      DateTime(2026, 12, 13, 19, 0),
      'created',
      'Water the plants',
      n: 1,
    ),
  ];

  final _memories = <SavedMemory>[
    SavedMemory(
      'm1',
      'Soccer practice moved to Tuesdays',
      source: 'text',
      waits: true,
      isFromOthers: true,
    ),
    SavedMemory('m2', 'The sleeping bag is at Grandma\'s house'),
  ];
  final _foundTasks = <FoundTask>[
    FoundTask(
      't1',
      'Send the school form back',
      day: DateTime(2026, 12, 18),
      source: 'email',
    ),
  ];
  final _reminders = <Reminder>[
    Reminder(
      'r1',
      DateTime.now().add(const Duration(days: 1)),
      'Camping is at 4 PM today. Do you have your tent and sleeping bag?',
      source: 'calendar',
    ),
  ];
  final _switches = <String, bool>{'chat': true};
  final _mutedWords = <String>['football'];
  QuietHours _quietHours = const QuietHours(22, 7, own: false);
  WeatherPlace _weatherPlace = const WeatherPlace(null);
  VoiceChoice _voices = const VoiceChoice('en_US-hfc_female-medium', [
    KevinVoice(
      'en_US-hfc_female-medium',
      "Female, clear (Kevin's first voice)",
    ),
    KevinVoice('en_US-hfc_male-medium', 'Male'),
  ]);
  int _nextId = 1;

  static Message _message(
    String id,
    bool fromUser,
    String text, {
    List<String> tools = const [],
  }) => Message(
    id: id,
    fromUser: fromUser,
    text: text,
    tools: tools,
    pictures: const [],
    failed: false,
  );

  /// A new id for a message or a chat made in the demo.
  String _newId(String prefix) => '$prefix${_nextId++}';

  @override
  Future<bool> reachable() async => true;

  @override
  Future<void> login(String email, String password) async {}

  @override
  Future<void> logout() async {
    refreshCookie = null;
  }

  @override
  Future<String?> accountEmail() async => 'demo@example.com';

  @override
  Future<List<Conversation>> conversations({bool archived = false}) async {
    if (archived) return const [];
    return [..._chats];
  }

  @override
  Future<void> archive(String conversationId, bool on) async {}

  @override
  Future<List<Message>> messages(String conversationId) async {
    return [...?_messages[conversationId]];
  }

  @override
  Future<String> send(
    String text, {
    String? conversationId,
    String? parentMessageId,
    bool spoken = false,
    bool locked = false,
    List<Map<String, dynamic>>? files,
  }) async {
    final chatId = conversationId ?? _newChat(text);
    final chat = _messages.putIfAbsent(chatId, () => []);
    chat.add(_message(_newId('you'), true, text));
    chat.add(_message(_newId('kevin'), false, demoReply));
    return chatId;
  }

  /// Starts a chat named after its first message, at the top of the list.
  String _newChat(String firstMessage) {
    final chatId = _newId('chat');
    _chats.insert(0, Conversation(chatId, firstMessage, DateTime.now()));
    return chatId;
  }

  @override
  Future<bool> replying(String conversationId) async => false;

  @override
  Future<QuickAnswer?> quick(String text) async => null;

  @override
  Future<QuickAnswer?> quickLocked(String text) async => null;

  @override
  Future<QuickAnswer?> quickWeather(String text) async => null;

  @override
  Future<String?> saveQuick(
    String conversationId, {
    required String? parentMessageId,
    required String ask,
    required QuickAnswer answer,
  }) async => null;

  @override
  Future<Map<String, dynamic>> sendPhoto(Photo photo) async {
    throw ApiError(0, 'Photos need your own Kevin server.');
  }

  @override
  Future<SentDocument> sendDocument(Document document) async {
    throw ApiError(0, 'Files need your own Kevin server.');
  }

  @override
  Future<dynamic> serverList() async => const {
    'calendar': 'https://calendar.example.com',
    'tasks': 'https://tasks.example.com',
  };

  /// Today's and tomorrow's plans. A change to an event does nothing.
  @override
  Future<dynamic> calendar(
    String method,
    String path, {
    Object? body,
    String? idempotencyKey,
  }) async => {
    'instances': [
      _event('Dentist', 'Main Street 12', daysFromNow: 0, hour: 15),
      _event('Movie night', 'Home', daysFromNow: 0, hour: 20),
      _event('Camping', 'Lake park', daysFromNow: 1, hour: 16),
    ],
  };

  static Map<String, dynamic> _event(
    String title,
    String location, {
    required int daysFromNow,
    required int hour,
  }) {
    final now = DateTime.now();
    final day = now.day + daysFromNow;
    return {
      'title': title,
      'location': location,
      'all_day': false,
      'start': DateTime(now.year, now.month, day, hour).toIso8601String(),
      'end': DateTime(now.year, now.month, day, hour + 1).toIso8601String(),
    };
  }

  @override
  Future<dynamic> tasks(String method, String path) async => {
    'tasks': [
      {'title': 'Buy milk', 'date': dateText(DateTime.now())},
    ],
  };

  @override
  Future<List<Proposal>> proposals() async => const [];

  @override
  Future<List<Errand>> errands() async => [..._errands];

  @override
  Future<void> undoErrand(String id) async {
    _errands.removeWhere((errand) => errand.id == id);
  }

  @override
  Future<List<Approval>> approvals() async => [..._approvals];

  @override
  Future<void> answerApproval(String id, bool allow) async {
    _approvals.removeWhere((approval) => approval.id == id);
  }

  @override
  Future<List<Reminder>> reminders() async => [..._reminders];

  @override
  Future<void> undoReminder(String id) async {
    _reminders.removeWhere((reminder) => reminder.id == id);
  }

  @override
  Future<void> reminderNotUseful(String id) => undoReminder(id);

  @override
  Future<Map<String, bool>> memorySwitches() async => {..._switches};

  @override
  Future<Map<String, bool>> setMemorySwitch(String source, bool on) async {
    _switches[source] = on;
    return {..._switches};
  }

  @override
  Future<List<FoundTask>> foundTasks() async => [..._foundTasks];

  @override
  Future<void> answerFoundTask(String id, bool keep) async {
    _foundTasks.removeWhere((task) => task.id == id);
  }

  @override
  Future<List<SavedMemory>> memories() async => [..._memories];

  @override
  Future<void> answerMemory(String name, bool keep) async {
    final index = _memories.indexWhere((memory) => memory.name == name);
    if (index < 0) return;
    final memory = _memories.removeAt(index);
    if (!keep) return;
    _memories.insert(
      index,
      SavedMemory(name, memory.content, source: memory.source),
    );
  }

  @override
  Future<void> addMemory(String content) async {
    _memories.add(SavedMemory('m${_memories.length + 1}', content));
  }

  @override
  Future<void> changeMemory(String name, String content) async {
    final index = _memories.indexWhere((memory) => memory.name == name);
    if (index >= 0) _memories[index] = SavedMemory(name, content);
  }

  @override
  Future<void> deleteMemory(String name) async {
    _memories.removeWhere((memory) => memory.name == name);
  }

  @override
  Future<List<HeldItem>> heldItems() async => const [];

  @override
  Future<dynamic> pushLogin() async => null;

  @override
  Future<List<ActivityItem>> activity() async => [..._activity];

  @override
  Future<void> undoActivity(int n) async {
    _activity.removeWhere((item) => item.n == n);
  }

  @override
  Future<Weather?> weather() async =>
      const Weather(WeatherSky.cloudy, temp: 41, text: 'Cloudy');

  @override
  Future<WeatherPlace> weatherPlace() async => _weatherPlace;

  @override
  Future<WeatherPlace> setWeatherPlace(String zip) async {
    return _weatherPlace = WeatherPlace(zip);
  }

  @override
  Future<WeatherPlace> useHouseWeather() async {
    return _weatherPlace = const WeatherPlace(null);
  }

  @override
  Future<void> muteNudges(String word) async => _mutedWords.add(word);

  @override
  Future<List<String>> mutedWords() async => [..._mutedWords];

  @override
  Future<void> unmuteNudges(String word) async => _mutedWords.remove(word);

  @override
  Future<QuietHours> quietHours() async => _quietHours;

  @override
  Future<QuietHours> setQuietHours(int from, int to) async {
    return _quietHours = QuietHours(from, to, own: true);
  }

  @override
  Future<QuietHours> useHouseQuietHours() async {
    return _quietHours = const QuietHours(22, 7, own: false);
  }

  @override
  Future<String> hear(Uint8List wav) async => demoHeard;

  @override
  Future<Uint8List> say(String text, {String? voice}) async => silentWav();

  @override
  Future<VoiceChoice> voiceChoice() async => _voices;

  @override
  Future<VoiceChoice> chooseVoice(String id) async {
    return _voices = VoiceChoice(id, _voices.choices);
  }

  @override
  Future<Uint8List> picture(String path) async {
    throw ApiError(0, 'Pictures need your own Kevin server.');
  }

  @override
  Future<Uint8List> video(String path) async {
    throw ApiError(0, 'Clips need your own Kevin server.');
  }
}

/// A quarter second of silence as a WAV file: the demo's "voice", so talking
/// to Kevin works on screen without a voice server.
Uint8List silentWav() {
  const sampleRate = 16000;
  const sampleCount = sampleRate ~/ 4;
  const dataSize = sampleCount * 2; // 16-bit mono
  final bytes = ByteData(44 + dataSize);
  _writeAscii(bytes, 0, 'RIFF');
  bytes.setUint32(4, 36 + dataSize, Endian.little);
  _writeAscii(bytes, 8, 'WAVE');
  _writeAscii(bytes, 12, 'fmt ');
  bytes.setUint32(16, 16, Endian.little); // size of the fmt chunk
  bytes.setUint16(20, 1, Endian.little); // PCM
  bytes.setUint16(22, 1, Endian.little); // mono
  bytes.setUint32(24, sampleRate, Endian.little);
  bytes.setUint32(28, sampleRate * 2, Endian.little); // bytes per second
  bytes.setUint16(32, 2, Endian.little); // bytes per sample
  bytes.setUint16(34, 16, Endian.little); // bits per sample
  _writeAscii(bytes, 36, 'data');
  bytes.setUint32(40, dataSize, Endian.little);
  return bytes.buffer.asUint8List();
}

void _writeAscii(ByteData bytes, int offset, String text) {
  for (var index = 0; index < text.length; index++) {
    bytes.setUint8(offset + index, text.codeUnitAt(index));
  }
}
