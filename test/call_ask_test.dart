// "Call Sam", from the words to the step that starts the call.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/api.dart';
import 'package:kevin/call_ask.dart';
import 'package:kevin/music.dart';
import 'package:kevin/phone_numbers.dart';

const sam = PhoneNumber(
  contactId: '1',
  name: 'Sam Smith',
  number: '+15155550100',
  kind: 'mobile',
  label: 'Mobile',
);
const otherSam = PhoneNumber(
  contactId: '2',
  name: 'Sam Jones',
  number: '+15155550101',
);

void main() {
  final realReadPhoneBook = readPhoneBook;
  final realPickLine = pickLine;
  tearDown(() {
    readPhoneBook = realReadPhoneBook;
    pickLine = realPickLine;
  });

  void haveContacts(List<PhoneNumber> numbers, {bool canCall = true}) {
    readPhoneBook = () async => PhoneBook(numbers, canCall: canCall);
  }

  test('the name in a plain ask', () {
    const nameOf = {
      'Call Sam': 'sam',
      'Hey Kevin, can you please call my mom?': 'mom',
      "call Sam's work phone": 'sams work phone',
      'Call José.': 'jose',
      'Call Jose\u0301': 'jose',
      'Call Jiří Novák': 'jiri novak',
      'Call Анна, please': 'анна',
      'Call Анна Smith': 'анна smith',
      'Call 李 Wang': '李 wang',
      'give Grandma a call': 'grandma',
      'make a phone call to the dentist': 'dentist',
    };
    for (final MapEntry(key: ask, value: name) in nameOf.entries) {
      expect(nameToCall(ask), name, reason: ask);
    }
  });

  test('other asks name nobody', () {
    const asks = [
      'call it a day',
      'call me a taxi',
      'call him back',
      'remind me to call Sam',
      "don't call Sam",
      'phone brightness to 50%',
      'who called Sam?',
      'call',
      '',
    ];
    for (final ask in asks) {
      expect(nameToCall(ask), isNull, reason: ask);
    }
  });

  test('the call starts', () async {
    haveContacts([sam]);
    final answer = await callAnswer('Call Sam');
    expect(answer?.text, 'Calling Sam Smith, mobile.');
    expect(answer?.tools, ['phone']);
    expect(answer?.steps, [const MusicStep('call', '+15155550100')]);
  });

  test('without the permission to call, the phone app opens', () async {
    haveContacts([sam], canCall: false);
    final answer = await callAnswer('Call Sam');
    expect(answer?.text, 'Tap the call button to call Sam Smith, mobile.');
    expect(answer?.steps, [const MusicStep('dial', '+15155550100')]);
  });

  test('the person picks one of two, or none', () async {
    haveContacts([sam, otherSam]);
    pickLine = (lines) async {
      expect(lines.last, 'Sam Jones\n+15155550101');
      return 1;
    };
    final answer = await callAnswer('Call Sam');
    expect(answer?.steps, [const MusicStep('call', '+15155550101')]);

    pickLine = (_) async => null;
    final noAnswer = await callAnswer('Call Sam');
    expect(noAnswer?.text, "Okay, I won't call anyone.");
    expect(noAnswer?.steps, isEmpty);
  });

  test('a name that is in no contact goes to the chat model', () async {
    haveContacts([sam]);
    expect(await callAnswer('Call the library'), isNull);
    readPhoneBook = () async => null; // a tablet
    expect(await callAnswer('Call Sam'), isNull);
  });

  test('a name in another alphabet never calls somebody else', () async {
    haveContacts([sam]);
    expect(await callAnswer('Call Анна Smith'), isNull);
    expect(await callAnswer('Call 李 Smith'), isNull);
  });

  test('without the contacts Kevin says what to do', () async {
    readPhoneBook = () async => throw ContactsRefused();
    final answer = await callAnswer('Call Sam');
    expect(answer?.text, contactsRefused);
    expect(answer?.steps, isEmpty);
  });

  test('a form from a server can only look up a name', () {
    expect(
      musicStep('{"device": "phone", "do": "call_contact", "name": "Sam"}'),
      const MusicStep('call_contact', 'Sam'),
    );
    const refused = [
      '{"device": "phone", "do": "call_contact", "name": " "}',
      '{"device": "phone", "do": "call", "name": "Sam"}',
      '{"device": "phone", "do": "call", "number": "5155550100"}',
      '{"device": "phone", "do": "dial", "value": "5155550100"}',
    ];
    for (final form in refused) {
      expect(musicStep(form), isNull, reason: form);
      expect(QuickAnswer('Done.', 'phone', form: form).steps, isEmpty);
    }
  });

  test("the chat tool's answer holds its step", () {
    final message = Message.fromJson({
      'messageId': 'm1',
      'isCreatedByUser': false,
      'content': [
        {
          'type': 'tool_call',
          'tool_call': {
            'name': 'call_contact_mcp_errands',
            'output':
                '{"device": "phone", "do": "call_contact", "name": "Sam"}\nOk.',
          },
        },
      ],
    });
    expect(message.tools, ['phone']);
    expect(message.music, [const MusicStep('call_contact', 'Sam')]);
  });
}
