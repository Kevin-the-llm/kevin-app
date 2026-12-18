// "Report this answer": a person flags an answer of Kevin's as offensive or
// wrong. Google Play asks every app with an AI chat for this. The report is
// a GitHub issue that the person sees, can change, and sends themselves, so
// nothing leaves the phone without them.
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'api.dart';

const _channel = MethodChannel('io.github.kevin_the_llm.kevin/music');

/// Where reports go: a new issue in this app's repository.
const reportIssuesAddress =
    'https://github.com/kevin-the-llm/kevin-app/issues/new';

/// The most room an answer may take in the address once encoded. GitHub
/// refuses an address much over 8000 characters, and a letter outside
/// English can take 6 to 12 characters there.
const reportEncodedLimit = 6000;

/// Opens [address] in the browser. Returns words for the person when it did
/// not work, or null. Tests put a fake here.
Future<String?> Function(Uri address) openReport = _openOnDevice;

Future<String?> _openOnDevice(Uri address) async {
  try {
    return await _channel.invokeMethod<String>('report', {
      'address': address.toString(),
    });
  } on PlatformException {
    return 'missing';
  }
}

/// [words], cut so they stay under [reportEncodedLimit] once encoded into
/// the address. Counted per whole character, so an emoji is never split.
String shortenForReport(String words) {
  final kept = StringBuffer();
  var encodedLength = 0;
  for (final rune in words.runes) {
    final character = String.fromCharCode(rune);
    encodedLength += Uri.encodeQueryComponent(character).length;
    if (encodedLength > reportEncodedLimit) return '$kept…';
    kept.write(character);
  }
  return kept.toString();
}

/// The issue address for a report of [message], with its words filled in.
/// Only Kevin's answer goes in, never what the person asked.
Uri reportAddress(Message message) {
  // Quoted first, so the "> " on each line counts toward the limit too.
  final quoted = '> ${message.text.replaceAll('\n', '\n> ')}';
  final body = StringBuffer()
    ..writeln('**What was wrong with this answer?**')
    ..writeln()
    ..writeln('(Say why it was offensive, harmful or wrong.)')
    ..writeln()
    ..writeln('**Kevin\'s answer**')
    ..writeln()
    ..writeln(shortenForReport(quoted));
  if (message.pictures.isNotEmpty) {
    body
      ..writeln()
      ..writeln('The answer also had ${message.pictures.length} picture(s).');
  }
  return Uri.parse(reportIssuesAddress).replace(
    queryParameters: {
      'title': 'Report: an answer from Kevin',
      'body': body.toString(),
    },
  );
}

/// Asks first, then opens the report in the browser. The person sends it
/// there, or not.
Future<void> reportAnswer(BuildContext context, Message message) async {
  final yes = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Report this answer?'),
      content: const Text(
        'This opens a new GitHub issue with Kevin\'s answer filled in, '
        'not your question. You can change it before you send it. '
        'GitHub issues are public.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Open GitHub'),
        ),
      ],
    ),
  );
  if (yes != true) return;
  final problem = await openReport(reportAddress(message));
  if (problem == null || !context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text('No browser could open the report.')),
  );
}
