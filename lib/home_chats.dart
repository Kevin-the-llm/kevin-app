// Chats that only switch things in the house ("turn on the lights") go to
// their own list, so the list of chats keeps the talks a person comes back
// to.
//
// The app decides from what Kevin DID, never from what anybody said: a chat
// is a home chat when every answer used only the house controls or the
// music, and nothing else. The server keeps it as an archived chat; the
// "Home" tab shows those. When a home chat turns into a real talk, it comes
// back to the normal list.
import 'api.dart';

/// The tools of a home chat: Home Assistant ("home"), and the music, clock
/// and maps apps of the phone.
const homeTools = {'home', 'music', 'clock', 'maps', 'phone'};

/// A short talk, where every answer only used [homeTools].
bool isHomeChat(List<Message> list) {
  final answers = list.where((m) => !m.fromUser).toList();
  final asked = list.where((m) => m.fromUser).length;
  return answers.isNotEmpty &&
      asked <= 4 &&
      answers.every(
        (m) =>
            !m.failed &&
            m.tools.isNotEmpty &&
            m.tools.every(homeTools.contains),
      );
}

/// Moves the chat to the list it belongs in. [archived]: where it is now.
/// Returns where it is after. A failure leaves it where it was.
Future<bool> sortChat(
  Api api,
  String id,
  List<Message> list, {
  required bool archived,
}) async {
  final home = isHomeChat(list);
  if (home == archived) return archived;
  try {
    await api.archive(id, home);
    return home;
  } catch (_) {
    return archived;
  }
}
