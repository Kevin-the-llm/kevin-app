// The numbers in the phone's contacts, and who a person means by a name.
// The contacts stay on the phone: no server gets them.
import 'package:flutter/services.dart';

const _channel = MethodChannel('io.github.kevin_the_llm.kevin/music');

/// One number of one contact.
class PhoneNumber {
  const PhoneNumber({
    required this.contactId,
    required this.name,
    required this.number,
    this.nicknames = const [],
    this.kind = '',
    this.label = '',
    this.isMain = false,
  });
  final String contactId;
  final String name;
  final List<String> nicknames;

  /// As the phone can dial it.
  final String number;

  /// "mobile", "home", "work", or empty for any other kind.
  final String kind;

  /// The phone's own word for the kind, in its language.
  final String label;

  /// The person chose it as the contact's default number.
  final bool isMain;

  /// "Sam Smith, mobile".
  String get shown => label.isEmpty ? name : '$name, ${label.toLowerCase()}';
}

/// The numbers in the contacts, and if Kevin may start a call himself.
class PhoneBook {
  const PhoneBook(this.numbers, {this.canCall = false});
  final List<PhoneNumber> numbers;
  final bool canCall;
}

/// The person did not let Kevin see the contacts.
class ContactsRefused implements Exception {}

/// The phone's contacts. Android asks the person at the first use. Null when
/// this device can't call. Tests put a fake here.
Future<PhoneBook?> Function() readPhoneBook = _readOnDevice;

/// Shows a list and gives the place of the picked line, or null for none.
/// Tests put a fake here.
Future<int?> Function(List<String> lines) pickLine = _pickOnDevice;

Future<PhoneBook?> _readOnDevice() async {
  Object? answer;
  try {
    answer = await _channel.invokeMethod<Object>('phoneBook');
  } on PlatformException {
    return null;
  } on MissingPluginException {
    return null;
  }
  if (answer is! Map) return null;
  if (answer['error'] == 'refused') throw ContactsRefused();
  final rows = answer['numbers'];
  if (rows is! List) return null;
  return PhoneBook([
    for (final row in rows) _numberFrom(row as Map),
  ], canCall: answer['canCall'] == true);
}

PhoneNumber _numberFrom(Map<dynamic, dynamic> row) => PhoneNumber(
  contactId: '${row['contactId']}',
  name: '${row['name']}',
  nicknames: [for (final nickname in row['nicknames'] as List) '$nickname'],
  number: '${row['number']}',
  kind: '${row['kind']}',
  label: '${row['label']}',
  isMain: row['isMain'] == true,
);

Future<int?> _pickOnDevice(List<String> lines) async {
  try {
    return await _channel.invokeMethod<int>('pickLine', {
      'title': 'Who should I call?',
      'lines': lines,
    });
  } on PlatformException {
    return null;
  }
}

/// The numbers that fit what a person said, like "sam smith" or "sams work
/// phone". [isSure]: one of them is clearly meant, and it is the first.
class FoundNumbers {
  const FoundNumbers(this.numbers, {required this.isSure});
  final List<PhoneNumber> numbers;
  final bool isSure;
}

const _kindWords = {
  'cell': 'mobile',
  'cellphone': 'mobile',
  'mobile': 'mobile',
  'home': 'home',
  'house': 'home',
  'work': 'work',
  'office': 'work',
};
final _kindAtEnd = RegExp(
  r'^(?<name>.+?)(?: (?:at|on)(?: (?:his|her|their|the))?)? '
  '(?<kind>${_kindWords.keys.join('|')})(?: phone| number)?\$',
);

/// The numbers in [all] for [said], a name and maybe a kind of number.
FoundNumbers findNumbers(String said, List<PhoneNumber> all) {
  final words = nameWords(said);
  // First as it is: a contact can be called "Sam Work".
  final asNamed = _numbersOf(words, all);
  if (asNamed.isNotEmpty) return _choose(asNamed);

  final match = _kindAtEnd.firstMatch(words);
  if (match == null) return const FoundNumbers([], isSure: false);
  final name = match.namedGroup('name')!;
  var numbers = _numbersOf(name, all);
  if (numbers.isEmpty && name.endsWith('s')) {
    // "Sam's work phone" comes without its apostrophe.
    numbers = _numbersOf(name.substring(0, name.length - 1), all);
  }
  return _chooseKind(numbers, _kindWords[match.namedGroup('kind')]!);
}

/// The numbers of the contacts called [name]. A contact with exactly that
/// name or nickname goes before one that only has it as a part.
List<PhoneNumber> _numbersOf(String name, List<PhoneNumber> all) {
  if (name.isEmpty) return const [];
  final exact = <PhoneNumber>[];
  final partly = <PhoneNumber>[];
  for (final number in all) {
    final names = [number.name, ...number.nicknames].map(nameWords);
    if (names.contains(name)) {
      exact.add(number);
    } else if (_hasAllWords(nameWords(number.name), name)) {
      partly.add(number);
    }
  }
  return _withoutDoubles(exact.isEmpty ? partly : exact);
}

bool _hasAllWords(String fullName, String name) {
  final words = fullName.split(' ');
  return name.split(' ').every(words.contains);
}

/// The same number can be saved in two accounts of one phone.
List<PhoneNumber> _withoutDoubles(List<PhoneNumber> numbers) {
  final seen = <String>{};
  return [
    for (final number in numbers)
      if (seen.add(number.number)) number,
  ];
}

/// One contact's only number, default number or only mobile number is meant.
/// With more than that, the person picks.
FoundNumbers _choose(List<PhoneNumber> numbers) {
  final contacts = {for (final number in numbers) number.contactId};
  if (contacts.length != 1) return FoundNumbers(numbers, isSure: false);
  if (numbers.length == 1) return FoundNumbers(numbers, isSure: true);

  final main = numbers.where((number) => number.isMain).toList();
  if (main.length == 1) return FoundNumbers(main, isSure: true);
  final mobile = numbers.where((number) => number.kind == 'mobile').toList();
  if (mobile.length == 1) return FoundNumbers(mobile, isSure: true);
  return FoundNumbers(numbers, isSure: false);
}

/// Without a number of the [kind] asked for, the person picks another one.
FoundNumbers _chooseKind(List<PhoneNumber> numbers, String kind) {
  final ofKind = numbers.where((number) => number.kind == kind).toList();
  if (ofKind.isEmpty) return FoundNumbers(numbers, isSure: false);
  return _choose(ofKind);
}

/// The number that [said] means. The person picks when more than one fits.
/// [picked] is null when they picked none, and [found] is false when nobody
/// has that name.
Future<({bool found, PhoneNumber? picked})> pickNumber(
  String said,
  PhoneBook book,
) async {
  final fits = findNumbers(said, book.numbers);
  if (fits.numbers.isEmpty) return (found: false, picked: null);
  if (fits.isSure) return (found: true, picked: fits.numbers.first);
  final place = await pickLine([
    for (final number in fits.numbers) '${number.shown}\n${number.number}',
  ]);
  return (found: true, picked: place == null ? null : fits.numbers[place]);
}

const _accents = {
  'a': 'àáâãäåā',
  'c': 'çćč',
  'd': 'ďđ',
  'e': 'èéêëēęě',
  'g': 'ğ',
  'i': 'ìíîïī',
  'l': 'ł',
  'n': 'ñńň',
  'o': 'òóôõöøō',
  'r': 'řŕ',
  's': 'śšşș',
  't': 'ťţț',
  'u': 'ùúûüūů',
  'y': 'ýÿ',
  'z': 'źżž',
};

/// [text] in lower case, with "josé" as "jose".
String withoutAccents(String text) {
  // An accent can also be a character of its own after the letter.
  var plain = text.toLowerCase().replaceAll(RegExp('[\u0300-\u036f]'), '');
  for (final MapEntry(key: letter, value: accented) in _accents.entries) {
    plain = plain.replaceAll(RegExp('[$accented]'), letter);
  }
  return plain;
}

/// The words of a name, in any alphabet: "Sam O'Neil (gym) ❤" is
/// "sam oneil gym".
String nameWords(String name) =>
    withoutAccents(name)
        .replaceAll(RegExp("['’]"), '')
        .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true), ' ')
        .trim();
