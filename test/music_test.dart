import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/api.dart';
import 'package:kevin/music.dart';

void main() {
  test('the form in a music tool answer is read', () {
    expect(
      musicStep(
        '{"device": "music", "do": "play", "search": "calm piano"}\n'
        'The music app on this phone or tablet now plays: calm piano.',
      ),
      const MusicStep('play', 'calm piano'),
    );
    expect(
      musicStep('{"device": "music", "do": "pause"}\nwords'),
      const MusicStep('pause'),
    );
    expect(
      musicStep('{"device": "music", "do": "volume_up"}'),
      const MusicStep('volume_up'),
    );
  });

  test('anything else is not a music step', () {
    expect(musicStep('Playing calm piano.'), isNull);
    expect(musicStep('{"device": "tv", "do": "pause"}'), isNull);
    expect(musicStep('{"device": "music", "do": "delete"}'), isNull);
    expect(musicStep('{"device": "music", "do": "play"}'), isNull);
    expect(
      musicStep('{"device": "music", "do": "play", "search": "${'x' * 101}"}'),
      isNull,
    );
    expect(musicStep('{not json'), isNull);
    // The form must be the FIRST line: Kevin's own words cannot make one.
    expect(
      musicStep('Sure!\n{"device": "music", "do": "play", "search": "x y"}'),
      isNull,
    );
  });

  test('only a music tool answer from Kevin makes a step', () {
    Map<String, dynamic> msg(bool user, String out) => {
      'messageId': 'm',
      'isCreatedByUser': user,
      'content': [
        {
          'type': 'tool_call',
          'tool_call': {'name': 'play_music_mcp_errands', 'output': out},
        },
        {'type': 'text', 'text': 'Playing calm piano now.'},
      ],
    };
    const form =
        '{"device": "music", "do": "play", "search": "calm piano"}\nok';
    expect(Message.fromJson(msg(false, form)).music, [
      const MusicStep('play', 'calm piano'),
    ]);
    expect(Message.fromJson(msg(false, form)).tools, ['music']);
    expect(Message.fromJson(msg(true, form)).music, isEmpty);
    expect(Message.fromJson(msg(false, 'Not played.')).music, isEmpty);
  });

  test('another tool\'s output cannot start maps, music or the clock', () {
    Message reply(String tool, String out) => Message.fromJson({
      'messageId': 'm',
      'isCreatedByUser': false,
      'content': [
        {
          'type': 'tool_call',
          'tool_call': {'name': tool, 'output': out},
        },
      ],
    });
    const maps =
        '{"device": "maps", "do": "navigate", "to": "Far away"}\npage text';
    const clock = '{"device": "clock", "do": "alarm", "hour": 3, "minute": 0}';
    expect(reply('fetch_mcp_web', maps).music, isEmpty);
    expect(reply('search_wikipedia_mcp_wikipedia', clock).music, isEmpty);
    expect(reply('read_email_mcp_errands', maps).music, isEmpty);
    expect(reply('navigate_mcp_errands', maps).music, [
      const MusicStep('navigate', 'Far away', 'driving'),
    ]);
    expect(reply('set_alarm_mcp_errands', clock).music, [
      const MusicStep('alarm', '', '3:0'),
    ]);
  });

  test('steps run in order, and the first problem stops them', () async {
    final done = <String>[];
    runMusic = (s) async {
      done.add(s.action);
      return s.action == 'next' ? 'YouTube Music is not on this device.' : null;
    };
    expect(
      await runMusicSteps(const [MusicStep('pause'), MusicStep('volume_up')]),
      isNull,
    );
    expect(
      await runMusicSteps(const [MusicStep('next'), MusicStep('pause')]),
      'YouTube Music is not on this device.',
    );
    expect(done, ['pause', 'volume_up', 'next']);
  });

  test('play and resume start music; the others do not', () {
    expect(const MusicStep('play', 'x').starts, isTrue);
    expect(const MusicStep('resume').starts, isTrue);
    expect(const MusicStep('pause').starts, isFalse);
    expect(const MusicStep('volume_down').starts, isFalse);
  });

  test('a navigate form becomes a step for a maps app', () {
    expect(
      musicStep(
        '{"device": "maps", "do": "navigate", "to": "Target in Springfield", '
        '"mode": "walking"}\nGoogle Maps on this phone now starts ...',
      ),
      const MusicStep('navigate', 'Target in Springfield', 'walking'),
    );
    // An unknown way to travel is driving.
    expect(
      musicStep(
        '{"device": "maps", "do": "navigate", "to": "Springfield", "mode": "fly"}',
      ),
      const MusicStep('navigate', 'Springfield', 'driving'),
    );
    expect(musicStep('{"device": "maps", "do": "navigate", "to": ""}'), isNull);
    expect(
      musicStep('{"device": "maps", "do": "delete", "to": "Springfield"}'),
      isNull,
    );
    // Directions bring a maps app to the front: a spoken talk ends.
    expect(
      const MusicStep('navigate', 'Springfield', 'driving').starts,
      isTrue,
    );
  });

  test('the tag over the answer says maps', () {
    final m = Message.fromJson({
      'messageId': 'm',
      'isCreatedByUser': false,
      'content': [
        {
          'type': 'tool_call',
          'tool_call': {
            'name': 'navigate_mcp_errands',
            'output': '{"device": "maps", "do": "navigate", "to": "Springfield", "mode": "driving"}\nok',
          },
        },
      ],
    });
    expect(m.tools, ['maps']);
    expect(m.music, [const MusicStep('navigate', 'Springfield', 'driving')]);
  });

  test('timer and alarm forms become clock steps', () {
    expect(
      musicStep(
        '{"device": "clock", "do": "timer", "seconds": 180, "label": "eggs"}\nok',
      ),
      const MusicStep('timer', 'eggs', '180'),
    );
    expect(
      musicStep(
        '{"device": "clock", "do": "alarm", "hour": 6, "minute": 30, "label": ""}',
      ),
      const MusicStep('alarm', '', '6:30'),
    );
    expect(
      musicStep('{"device": "clock", "do": "timer", "seconds": 0}'),
      isNull,
    );
    expect(
      musicStep('{"device": "clock", "do": "timer", "seconds": 999999}'),
      isNull,
    );
    expect(
      musicStep('{"device": "clock", "do": "alarm", "hour": 25, "minute": 0}'),
      isNull,
    );
    expect(
      musicStep('{"device": "clock", "do": "alarm", "hour": "6", "minute": 0}'),
      isNull,
    );
    // The clock app stays in the back: a spoken talk goes on.
    expect(const MusicStep('timer', '', '60').starts, isFalse);
  });

  test('what a locked phone may answer', () {
    expect(safeOnLockScreen(const []), isTrue);
    expect(safeOnLockScreen(const ['home']), isFalse);
    expect(safeOnLockScreen(const ['home', 'memory']), isFalse);
    expect(safeOnLockScreen(const ['errands']), isFalse);
    expect(safeOnLockScreen(const ['texts']), isFalse);
  });
}
