import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/api.dart';
import 'package:kevin/app_card.dart';

const icon = 'https://play-lh.googleusercontent.com/AEX_3Bk5=s0-br30';

String out(List<Map<String, Object?>> cards) =>
    '${jsonEncode({'device': 'apps', 'cards': cards})}\nGoogle Play has it.';

const wikipedia = {
  'store': 'play',
  'id': 'org.wikipedia',
  'name': 'Wikipedia',
  'by': 'Wikimedia Foundation',
  'summary': 'Read articles',
  'icon': icon,
};

void main() {
  test('a Play card has all its parts', () {
    final c = appCards(out([wikipedia])).single;
    expect(c.store, 'play');
    expect(c.id, 'org.wikipedia');
    expect(c.name, 'Wikipedia');
    expect(c.by, 'Wikimedia Foundation');
    expect(c.summary, 'Read articles');
    expect(c.icon, icon);
  });

  test('the server order is kept: the own F-Droid build first', () {
    final cards = appCards(
      out([
        {'store': 'fdroid', 'id': 'org.example.notes.own', 'name': 'Notes'},
        {...wikipedia, 'id': 'org.example.notes', 'name': 'Notes'},
      ]),
    );
    expect(cards.map((c) => c.store), ['fdroid', 'play']);
    expect(cards.first.fdroid, isTrue);
  });

  test('a bad id, store or name is left out', () {
    expect(
      appCards(
        out([
          {...wikipedia, 'id': 'nodots'},
          {...wikipedia, 'id': 'com.x/../evil'},
          {...wikipedia, 'id': 'com.x&y=1'},
          {...wikipedia, 'store': 'web'},
          {...wikipedia, 'name': ''},
        ]),
      ),
      isEmpty,
    );
  });

  test('only a Google Play icon over https is kept', () {
    for (final bad in [
      'http://play-lh.googleusercontent.com/x',
      'https://evil.example/x.png',
      'https://play-lh.googleusercontent.com.evil.example/x',
      'https://u@play-lh.googleusercontent.com/x',
      'https://play-lh.googleusercontent.com:8443/x',
    ]) {
      expect(
        appCards(
          out([
            {...wikipedia, 'icon': bad},
          ]),
        ).single.icon,
        isNull,
        reason: bad,
      );
    }
    expect(
      appCards(
        out([
          {'store': 'fdroid', 'id': 'a.b.own', 'name': 'B', 'icon': icon},
        ]),
      ).single.icon,
      isNull,
    );
  });

  test('not the form: no cards', () {
    expect(appCards('Google Play has Wikipedia.'), isEmpty);
    expect(appCards('{not json'), isEmpty);
    expect(appCards('{"device":"maps","do":"navigate","to":"x"}'), isEmpty);
    expect(appCards('Not found: no app called zz.'), isEmpty);
  });

  test('control letters are taken out of the words', () {
    final c = appCards(
      out([
        {...wikipedia, 'name': 'Bad\u0007Name'},
      ]),
    ).single;
    expect(c.name, 'Bad Name');
  });

  test('a reply that used find_app has its cards and the apps tag', () {
    final m = Message.fromJson({
      'messageId': 'a',
      'isCreatedByUser': false,
      'content': [
        {
          'type': 'tool_call',
          'tool_call': {
            'name': 'find_app_mcp_errands',
            'output': out([wikipedia]),
          },
        },
        {'type': 'text', 'text': 'Here is Wikipedia.'},
      ],
    });
    expect(m.tools, ['apps']);
    expect(m.apps.single.id, 'org.wikipedia');
    expect(m.text, 'Here is Wikipedia.');
  });

  test('a card in another tool output is not shown', () {
    final m = Message.fromJson({
      'messageId': 'c',
      'isCreatedByUser': false,
      'content': [
        {
          'type': 'tool_call',
          'tool_call': {
            'name': 'search_wikipedia_mcp_wikipedia',
            'output': out([wikipedia]),
          },
        },
      ],
    });
    expect(m.apps, isEmpty);
  });

  test('a card in the model text alone is not shown', () {
    final m = Message.fromJson({
      'messageId': 'b',
      'isCreatedByUser': false,
      'content': [
        {
          'type': 'text',
          'text': out([wikipedia]),
        },
      ],
    });
    expect(m.apps, isEmpty);
  });
}
