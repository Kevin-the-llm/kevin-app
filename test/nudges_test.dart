import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/api.dart';
import 'package:kevin/nudges.dart';

void main() {
  test('a nudge has no marks that turn its words around', () {
    final got = parsePoll(
      '{"id":"a","time":1,"event":"message","title":"K\u202Eiv","message":"Pay \u202Ewon"}\n',
    );
    expect(got.single.title, 'Kiv');
    expect(got.single.text, 'Pay won');
  });

  test('a nudge shows no words on the lock screen', () {
    expect(
      nudgeDetails('Pick up QA milk').visibility,
      NotificationVisibility.secret,
    );
  });

  test('the ntfy server comes from the chat server\'s list', () {
    const serverList = {'version': 1, 'ntfy': 'https://push.example.com/'};
    expect(listedAddress(serverList, 'ntfy'), 'https://push.example.com');
    expect(listedAddress(serverList, 'errands'), isNull);
  });

  test('a reminder that rang on this phone does not show as a push', () {
    const body =
        '{"id":"a","time":1,"event":"message","message":"Bins",'
        '"tags":["reminder-e3fa91c0b2d"]}\n'
        '{"id":"b","time":2,"event":"message","message":"Milk",'
        '"tags":["reminder-e000000000a"]}\n'
        '{"id":"c","time":3,"event":"message","message":"Rain"}\n';
    final news = parsePoll(body);
    expect(news.first.reminderId, 'e3fa91c0b2d');
    expect(news.last.reminderId, isNull);
    final now = DateTime.utc(2026, 12, 26, 17);
    final seen = {
      'e3fa91c0b2d': now,
      // Its alarm waits for the old time: it was moved to an earlier one.
      'e000000000a': now.add(const Duration(hours: 1)),
    };
    final left = withoutRungReminders(news, seen, now);
    expect([for (final nudge in left) nudge.text], ['Milk', 'Rain']);
  });

  test('only real messages are read, oldest first', () {
    const body =
        '{"id":"b","time":20,"event":"message","title":"Kevin","message":"Two"}\n'
        '{"id":"k","time":15,"event":"keepalive"}\n'
        'not json\n'
        '{"id":"a","time":10,"event":"message","message":"One"}\n';
    final got = parsePoll(body);
    expect(got.map((n) => n.id), ['a', 'b']);
    expect(got.first.title, 'Kevin');
    expect(got.last.text, 'Two');
  });

  test('a topic login is checked before it is kept', () {
    expect(
      PushLogin.from({'topic': 'abc-123', 'user': 'u', 'password': 'p'})?.topic,
      'abc-123',
    );
    expect(PushLogin.from({'topic': '../x'}), isNull);
    expect(PushLogin.from({'topic': ''}), isNull);
    expect(PushLogin.from('nope'), isNull);
  });

  test('nudges already shown are not shown again, also after a sign-out', () {
    var seen = <String, List<String>>{};
    // The first time on this phone: the last 12 hours.
    expect(sinceFor(seen, 't-me'), '12h');
    seen = markSeen(seen, 't-me', ['abc']);
    expect(sinceFor(seen, 't-me'), 'abc');
    // Another account on the same phone has its own place.
    expect(sinceFor(seen, 't-other'), '12h');
    seen = markSeen(seen, 't-other', ['xyz']);
    expect(sinceFor(seen, 't-me'), 'abc');
    expect(sinceFor(seen, 't-other'), 'xyz');
  });

  test('two nudges sent in the same second do not bring each other back', () {
    const summary = Nudge('a', 1, 'Kevin', 'To do today: Pay the QA bill');
    const plan = Nudge('b', 1, 'Kevin', 'Dentist at 9');
    final seen = markSeen({}, 't-me', ['a', 'b']);
    expect(sinceFor(seen, 't-me'), 'b');
    // ntfy's answer to "after b" holds a, which has the same second.
    expect(withoutShown([summary], seen, 't-me'), isEmpty);

    const later = Nudge('c', 2, 'Kevin', 'Bins');
    final news = withoutShown([summary, plan, later], seen, 't-me');
    expect(news, [later]);
  });

  test('only the last shown nudges are kept', () {
    final ids = [for (var number = 0; number < 60; number++) 'n$number'];
    final kept = markSeen({}, 't-me', ids)['t-me']!;
    expect(kept.length, 50);
    expect(kept.last, 'n59');
  });
}
