// Links in Kevin's answers. An answer can hold words from a web page, so a
// link in it can be a trap. The app shows the whole address and asks before
// the browser opens.
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('io.github.kevin_the_llm.kevin/music');

/// Opens [address] in the browser. Returns words for the person when it did
/// not work, or null. Tests put a fake here.
Future<String?> Function(Uri address) openInBrowser = _openOnDevice;

Future<String?> _openOnDevice(Uri address) async {
  try {
    return await _channel.invokeMethod<String>('web', {
      'address': address.toString(),
    });
  } on PlatformException {
    return 'missing';
  }
}

/// The web address in [link], or null when it is not one the app opens.
/// Only web pages: other links could start another app.
Uri? webAddress(String? link) {
  final address = Uri.tryParse(link ?? '');
  if (address == null || address.host.isEmpty) return null;
  if (address.scheme != 'https' && address.scheme != 'http') return null;
  return address;
}

/// Shows where [link] goes and asks, then opens it in the browser.
Future<void> openLink(BuildContext context, String? link) async {
  // A chat in Kevin Texts is on this phone only: there is no site to show.
  if (link != null && link.startsWith('kevintexts://')) {
    final problem = await openInBrowser(Uri.parse(link));
    if (problem != null && context.mounted) {
      _tell(context, 'Kevin Texts is not on this phone.');
    }
    return;
  }
  final address = webAddress(link);
  if (address == null) {
    _tell(context, 'Kevin can open only web links.');
    return;
  }
  final yes = await _askToOpen(context, address);
  if (!yes) return;
  final problem = await openInBrowser(address);
  if (problem == null || !context.mounted) return;
  _tell(context, 'No browser could open the link.');
}

void _tell(BuildContext context, String words) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(words)));
}

/// The site has its own line: a long address can hide which site it is.
Future<bool> _askToOpen(BuildContext context, Uri address) async {
  final yes = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Open this link?'),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Site: ${address.host}'),
            const SizedBox(height: 12),
            Text('$address'),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Open'),
        ),
      ],
    ),
  );
  return yes ?? false;
}
