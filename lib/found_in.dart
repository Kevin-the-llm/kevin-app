// Where Kevin found what he says on his own: the words for it, and the button
// that opens it. The server sends a link to the email, event, chat or to-do,
// and the phone opens it in its own Kevin app (KevinItems.kt).
import 'package:material_ui/material_ui.dart';

import 'link.dart';
import 'look.dart';

const _sourceNames = {
  'chat': 'a chat',
  'text': 'a text message',
  'email': 'an email',
  'calendar': 'the calendar',
};

/// "From an email", or nothing for an app this version does not know.
String fromWhere(String source) {
  final name = _sourceNames[source];
  return name == null ? '' : 'From $name';
}

/// [text] of a notification with its source on a line of its own.
String withSource(String text, String? source) {
  final where = fromWhere(source ?? '');
  return where.isEmpty ? text : '$text\n$where.';
}

/// What the button on [link] says, or null for a link that is not to one of
/// Kevin's own apps.
String? openWords(String? link) {
  final address = Uri.tryParse(link ?? '');
  if (address == null) return null;
  if (address.scheme == 'kevintexts') {
    final isOneText = address.queryParameters.containsKey('text');
    return isOneText ? 'Open the text' : 'Open the chat';
  }
  if (address.scheme != 'https') return null;
  final place = address.fragment;
  if (place.startsWith('/email/')) return 'Open the email';
  if (place.startsWith('/event/')) return 'Open the event';
  if (place.startsWith('/task/')) return 'Open the task';
  return null;
}

/// Opens what Kevin found something in. It does not ask first like [openLink]:
/// the server made this link, not an answer. Returns words for the person when
/// it did not work, or null.
Future<String?> openFound(String? link) async {
  if (openWords(link) == null) return null;
  final problem = await openInBrowser(Uri.parse(link!));
  if (problem == null) return null;
  return 'The app for this is not on this phone.';
}

/// The button that opens [link], or nothing when there is no such link.
class OpenFoundChip extends StatelessWidget {
  const OpenFoundChip(this.link, {super.key});
  final String? link;

  @override
  Widget build(BuildContext context) {
    final words = openWords(link);
    if (words == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: SoftChip(
        words,
        icon: Icons.open_in_new,
        onTap: () => _open(context),
      ),
    );
  }

  Future<void> _open(BuildContext context) async {
    final problem = await openFound(link);
    if (problem == null || !context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(problem)));
  }
}
