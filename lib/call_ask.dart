// "Call Sam": the app finds Sam in the phone's contacts and starts the call.
// It does this itself, before any server is asked, so the contacts stay on the
// phone. Looser words ("could you ring my sister?") go to the chat model,
// whose tool only opens the phone app (music.dart).
import 'api.dart';
import 'music.dart';
import 'phone_numbers.dart';
import 'quick_clock.dart';

const _longestAsk = 80;
final _callPatterns = [
  RegExp(r'^(?:call|dial) (?<name>.+)$'),
  RegExp(r'^give (?<name>.+) a call$'),
  RegExp(r'^make a (?:phone )?call to (?<name>.+)$'),
];

/// "Call it a day", "call him" and "call me a taxi" name no contact.
const _notNames = {
  ...{'a', 'an', 'it', 'this', 'that', 'off', 'for', 'back'},
  ...{'me', 'us', 'him', 'her', 'them', 'someone', 'somebody'},
};

/// The name in a plain ask to call somebody, like "sam" or "sams work phone".
/// Null for anything else.
String? nameToCall(String ask) {
  // Not plainWords: it drops letters like "ж", and "call Анна Smith" must
  // never become a call to another Smith.
  final words = withoutPoliteWords(nameWords(ask));
  if (words.length > _longestAsk) return null;
  for (final pattern in _callPatterns) {
    final match = pattern.firstMatch(words);
    if (match == null) continue;
    final name = match
        .namedGroup('name')!
        .replaceFirst(RegExp('^(?:my|the) '), '');
    if (_notNames.contains(name.split(' ').first)) return null;
    return name;
  }
  return null;
}

/// The answer to "call Sam", with the call in it. Null when [ask] is about
/// something else, or nobody in the contacts has that name.
Future<QuickAnswer?> callAnswer(String ask) async {
  final name = nameToCall(ask);
  if (name == null) return null;
  final PhoneBook? book;
  try {
    book = await readPhoneBook();
  } on ContactsRefused {
    return const QuickAnswer(contactsRefused, 'phone');
  }
  if (book == null) return null;
  final choice = await pickNumber(name, book);
  if (!choice.found) return null;
  final number = choice.picked;
  if (number == null) {
    return const QuickAnswer("Okay, I won't call anyone.", 'phone');
  }
  if (!book.canCall) {
    return QuickAnswer(
      'Tap the call button to call ${number.shown}.',
      'phone',
      step: MusicStep('dial', number.number),
    );
  }
  return QuickAnswer(
    'Calling ${number.shown}.',
    'phone',
    step: MusicStep('call', number.number),
  );
}
