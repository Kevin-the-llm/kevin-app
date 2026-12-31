import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/test/test_flutter_secure_storage_platform.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevin/store.dart';

/// The old storage of 3.6.158 and before, with a fixed upgrade state.
class OldStorage extends TestFlutterSecureStoragePlatform {
  OldStorage(super.data, this.state);

  final SecureStorageUpgradeState state;

  @override
  Future<SecureStorageUpgradeStatus> checkUpgradeStatus({
    required Map<String, String> options,
  }) async {
    return SecureStorageUpgradeStatus(state: state);
  }
}

/// An old storage whose every read fails, like a key lost in the upgrade.
class BrokenStorage extends OldStorage {
  BrokenStorage() : super({}, SecureStorageUpgradeState.ok);

  @override
  Future<Map<String, String>> readAll({
    required Map<String, String> options,
  }) async {
    throw PlatformException(code: 'broken');
  }
}

/// Puts an old storage holding [data] in [state] under Store.
Map<String, String> useOldStorage(
  Map<String, String> data,
  SecureStorageUpgradeState state,
) {
  FlutterSecureStoragePlatform.instance = OldStorage(data, state);
  return data;
}

/// SecureBox as a plain map, through its method channel.
Map<String, String> useSecureBox() {
  const channel = MethodChannel('io.github.kevin_the_llm/secure_box');
  final saved = <String, String>{};
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (call) async {
    final arguments = (call.arguments as Map?) ?? {};
    final key = arguments['key'] as String?;
    if (call.method == 'read') return saved[key];
    if (call.method == 'write') saved[key!] = arguments['value'] as String;
    if (call.method == 'delete') saved.remove(key);
    if (call.method == 'deleteAll') saved.clear();
    return null;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  return saved;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'the login and choices move into SecureBox, and the old storage is emptied',
    () async {
      final old = useOldStorage({
        'server': 'https://kevin.home',
        'refresh': 'cookie',
        'mic-off': '1',
      }, SecureStorageUpgradeState.ok);
      final box = useSecureBox();
      await Store.prepare();
      expect(await Store.server(), 'https://kevin.home');
      expect(await Store.cookie(), 'cookie');
      expect(await Store.micOff(), isTrue);
      expect(old, isEmpty);
      expect(box['moved-to-secure-box'], '1');
    },
  );

  test('after the move, a later start leaves both storages alone', () async {
    final old = useOldStorage({
      'server': 'https://old.home',
    }, SecureStorageUpgradeState.ok);
    final box = useSecureBox()
      ..['moved-to-secure-box'] = '1'
      ..['server'] = 'https://kevin.home';
    await Store.prepare();
    expect(box['server'], 'https://kevin.home');
    expect(old['server'], 'https://old.home');
  });

  test(
    'an old storage that cannot be read keeps microphone and camera off',
    () async {
      FlutterSecureStoragePlatform.instance = BrokenStorage();
      useSecureBox();
      await Store.prepare();
      expect(await Store.micOff(), isTrue);
      expect(await Store.cameraOff(), isTrue);
    },
  );

  test('lost old data: microphone and camera start off', () async {
    useOldStorage({
      'server': 'unreadable',
    }, SecureStorageUpgradeState.legacyDataUnreadable);
    final box = useSecureBox();
    await Store.prepare();
    expect(await Store.micOff(), isTrue);
    expect(await Store.cameraOff(), isTrue);
    expect(box.containsKey('server'), isFalse);
  });

  test('old data already discarded: microphone and camera start off', () async {
    useOldStorage({}, SecureStorageUpgradeState.legacyDataDiscarded);
    useSecureBox();
    await Store.prepare();
    expect(await Store.micOff(), isTrue);
    expect(await Store.cameraOff(), isTrue);
  });

  test('the one shown nudge that an older app saved still counts', () async {
    final box = useSecureBox();
    box['push-seen'] = '{"t-me":"abc"}';
    expect(await Store.pushSeen(), {
      't-me': ['abc'],
    });

    const shown = {
      't-me': ['abc', 'def'],
    };
    await Store.setPushSeen(shown);
    expect(await Store.pushSeen(), shown);
  });
}
