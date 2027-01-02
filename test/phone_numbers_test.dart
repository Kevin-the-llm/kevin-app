// Who a person means by a name, from the numbers in the phone's contacts.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/phone_numbers.dart';

PhoneNumber number(
  String contactId,
  String name,
  String digits, {
  String kind = 'mobile',
  List<String> nicknames = const [],
  bool isMain = false,
}) => PhoneNumber(
  contactId: contactId,
  name: name,
  number: digits,
  kind: kind,
  label: kind,
  nicknames: nicknames,
  isMain: isMain,
);

final contacts = [
  number('1', 'Sam Smith', '101'),
  number('1', 'Sam Smith', '102', kind: 'work'),
  number('2', 'Anna Jones', '201', kind: 'home', nicknames: ['Grandma']),
  number('3', 'Anna Lee ❤', '301'),
  number('4', 'José O’Neil', '401', kind: 'home'),
  number('4', 'José O’Neil', '402', kind: 'work'),
  number('5', 'Chris', '501'),
  number('6', 'Chris Brown', '601'),
  number('7', 'Dana White', '701', kind: 'home'),
  number('7', 'Dana White', '702', kind: 'work', isMain: true),
  number('8', 'Mom', '801'),
  number('9', 'Mom', '801'),
  number('10', 'Анна', '901'),
];

List<String> digitsFor(String said) => [
  for (final found in findNumbers(said, contacts).numbers) found.number,
];

void main() {
  test('one number is clearly meant', () {
    const numberOf = {
      'sam': '101',
      'Sam Smith': '101',
      'sams work phone': '102',
      "Sam's office": '102',
      'sam at work': '102',
      'sam on his cell': '101',
      'grandma': '201',
      'anna lee': '301',
      'jose oneil at home': '401',
      'chris': '501',
      'dana': '702',
      'mom': '801',
      'анна': '901',
    };
    for (final MapEntry(key: said, value: digits) in numberOf.entries) {
      final found = findNumbers(said, contacts);
      expect(found.isSure, isTrue, reason: said);
      expect(found.numbers.single.number, digits, reason: said);
    }
  });

  test('the person picks when more than one fits', () {
    const numbersOf = {
      'anna': ['201', '301'],
      'jose': ['401', '402'],
      // No such number: never another one without asking.
      'anna lee at work': ['301'],
    };
    for (final MapEntry(key: said, value: digits) in numbersOf.entries) {
      expect(findNumbers(said, contacts).isSure, isFalse, reason: said);
      expect(digitsFor(said), digits, reason: said);
    }
  });

  test('nobody has that name', () {
    for (final said in ['sa', 'samantha', 'the library', 'work', '']) {
      expect(digitsFor(said), isEmpty, reason: said);
    }
  });
}
