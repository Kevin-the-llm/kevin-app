// The store card on the screen, and opening the store (see app_card.dart).
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'app_card.dart';
import 'look.dart';

const _channel = MethodChannel('io.github.kevin_the_llm.kevin/music');

/// Opens the app's page in its store. Returns words for the person when it
/// did not work, or null. Tests put a fake here.
Future<String?> Function(AppCard) openStore = _onDevice;

/// The store icon's bytes, read with the phone's public CAs.
Future<Uint8List> iconBytes(String url) async {
  final client = HttpClient(context: SecurityContext(withTrustedRoots: true))
    ..connectionTimeout = const Duration(seconds: 10);
  try {
    final res = await (await client.getUrl(Uri.parse(url)))
        .close()
        .timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) throw HttpException('icon ${res.statusCode}');
    final out = BytesBuilder(copy: false);
    await for (final chunk in res) {
      out.add(chunk);
    }
    return out.takeBytes();
  } finally {
    client.close(force: true);
  }
}

/// Icons already asked for, so a rebuild does not fetch them again.
final _icons = <String, Future<Uint8List>>{};

/// A store icon, or [fallback] while it loads or when it cannot.
Widget storeIcon(String url, Widget fallback) => FutureBuilder<Uint8List>(
  future: _icons.putIfAbsent(
    url,
    () => iconBytes(url)
      ..catchError((_) {
        // Try again the next time the card is drawn.
        _icons.remove(url);
        return Uint8List(0);
      }),
  ),
  builder: (_, got) => got.hasData
      ? Image.memory(
          got.data!,
          width: 56,
          height: 56,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback,
        )
      : fallback,
);

Future<String?> _onDevice(AppCard card) async {
  if (!Platform.isAndroid) return 'The store opens on Android only.';
  try {
    final no = await _channel.invokeMethod<String>('store', {
      'store': card.store,
      'id': card.id,
    });
    return switch (no) {
      null => null,
      'missing' =>
        card.fdroid
            ? 'F-Droid is not on this phone.'
            : 'The Play Store is not on this phone.',
      _ => 'The store did not open.',
    };
  } on PlatformException {
    return 'The store did not open.';
  }
}

/// One app, as a card in Kevin's answer. A tap opens its store page.
class AppCardView extends StatelessWidget {
  const AppCardView(this.card, {super.key, this.onOpened});
  final AppCard card;

  /// Called after the store opened (the panel closes itself with it).
  final VoidCallback? onOpened;

  @override
  Widget build(BuildContext context) {
    final k = KevinColors.of(context);
    // Short words: the button must fit in the phone panel's narrow sheet.
    final where = card.fdroid ? 'F-Droid' : 'Play Store';
    Future<void> open() async {
      final no = await openStore(card);
      if (no == null) {
        onOpened?.call();
      } else if (context.mounted) {
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(SnackBar(content: Text(no)));
      }
    }

    final fallback = Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        color: k.peach,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Icon(card.fdroid ? Icons.home : Icons.shop, size: 30),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      // The screen's own color, with an edge, so the card stands out in
      // Kevin's white bubble and the button (chip color) stands out on it.
      child: Material(
        color: k.bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: k.edge),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: open,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: card.icon == null
                          ? fallback
                          : storeIcon(card.icon!, fallback),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            card.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (card.by.isNotEmpty)
                            Text(
                              card.by,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 13.5),
                            ),
                          if (card.fdroid)
                            const Padding(
                              padding: EdgeInsets.only(top: 4),
                              child: Tag(
                                'Own build',
                                icon: Icons.home,
                                kind: TagKind.green,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (card.summary.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      card.summary,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: SoftChip(
                    'Open in $where',
                    icon: Icons.open_in_new,
                    onTap: open,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
