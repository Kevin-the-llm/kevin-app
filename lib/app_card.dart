// A store card for an Android app Kevin found (the server's find_app tool).
//
// The card comes from the tool's own output, never from Kevin's words: the
// server looked the app up in the store, so the model cannot make up a link.
// The first line of that output is a fixed form:
//   {"device":"apps","cards":[{"store":"fdroid"|"play","id":..,"name":..,
//    "by":..,"summary":..,"icon":"https://play-lh.googleusercontent.com/.."}]}
import 'dart:convert';

/// An Android package name: two or more dotted parts, each starting with a letter.
final appId = RegExp(r'^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)+$');
const iconHost = 'play-lh.googleusercontent.com';

class AppCard {
  const AppCard(
    this.store,
    this.id,
    this.name, {
    this.by = '',
    this.summary = '',
    this.icon,
  });
  final String store; // "fdroid" or "play"
  final String id;
  final String name;
  final String by;
  final String summary;
  final String? icon; // only a Google Play icon address, or null

  /// From the server owner's own F-Droid store, not the Play Store.
  bool get fdroid => store == 'fdroid';

  @override
  bool operator ==(Object other) =>
      other is AppCard && other.store == store && other.id == id;
  @override
  int get hashCode => Object.hash(store, id);
  @override
  String toString() => 'AppCard($store, $id)';
}

String _line(Object? v, int max) {
  final s = '${v ?? ''}'.replaceAll(RegExp(r'[\x00-\x1f\x7f]+'), ' ').trim();
  return s.length > max ? s.substring(0, max) : s;
}

/// The cards in one tool output, in the server's order. Anything that does
/// not pass is left out.
List<AppCard> appCards(String toolOutput) {
  final first = toolOutput.split('\n').first.trim();
  if (!first.startsWith('{')) return const [];
  Object? form;
  try {
    form = jsonDecode(first);
  } on FormatException {
    return const [];
  }
  if (form is! Map || form['device'] != 'apps' || form['cards'] is! List) {
    return const [];
  }
  final out = <AppCard>[];
  for (final c in form['cards'] as List) {
    if (c is! Map) continue;
    final store = c['store'];
    final id = '${c['id'] ?? ''}';
    final name = _line(c['name'], 80);
    if ((store != 'fdroid' && store != 'play') ||
        id.length > 150 ||
        !appId.hasMatch(id) ||
        name.isEmpty) {
      continue;
    }
    String? icon;
    final u = Uri.tryParse('${c['icon'] ?? ''}');
    if (store == 'play' &&
        u != null &&
        u.scheme == 'https' &&
        u.host == iconHost &&
        !u.hasPort &&
        u.userInfo.isEmpty) {
      icon = u.toString();
    }
    final card = AppCard(
      store as String,
      id,
      name,
      by: _line(c['by'], 80),
      summary: _line(c['summary'], 200),
      icon: icon,
    );
    if (!out.contains(card)) out.add(card);
    if (out.length == 3) break;
  }
  return out;
}
