// Kevin's written answers: Markdown (lists, bold, code) in the app's own look.
// The chat and the assistant panel both show answers with it.
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:material_ui/material_ui.dart';

import 'link.dart';
import 'look.dart';

/// One answer of Kevin, with its formatting.
class KevinMarkdown extends StatelessWidget {
  const KevinMarkdown(this.answer, {super.key});
  final String answer;

  @override
  Widget build(BuildContext context) => MarkdownBody(
    data: answer,
    selectable: true,
    onTapLink: (_, link, _) => openLink(context, link),
    styleSheet: kevinMarkdownStyle(context),
    // Pictures in the text are not loaded: a picture address in an answer
    // could point anywhere.
    imageBuilder: (_, _, _) => const SizedBox.shrink(),
  );
}

/// Kevin's Markdown in the app's own colours and letters.
/// The Markdown package still reads the old Material theme, which this app
/// does not set, so without this its text stays dark in the dark theme.
MarkdownStyleSheet kevinMarkdownStyle(BuildContext context) {
  final k = KevinColors.of(context);
  final text = Theme.of(context).textTheme;
  final body = text.bodyMedium!.copyWith(color: k.ink);
  final heading = text.titleMedium!.copyWith(color: k.ink);
  return MarkdownStyleSheet(
    p: body,
    listBullet: body,
    blockquote: body,
    tableBody: body,
    tableHead: body.copyWith(fontWeight: FontWeight.w800),
    h1: text.titleLarge!.copyWith(color: k.ink),
    h2: text.titleLarge!.copyWith(color: k.ink),
    h3: heading,
    h4: heading,
    h5: heading,
    h6: heading,
    a: body.copyWith(color: k.coral, decoration: TextDecoration.underline),
    checkbox: body.copyWith(color: k.coral),
    code: body.copyWith(
      fontFamily: 'monospace',
      fontSize: body.fontSize! * 0.9,
      backgroundColor: k.chip,
    ),
    codeblockDecoration: BoxDecoration(
      color: k.chip,
      borderRadius: BorderRadius.circular(10),
    ),
    blockquoteDecoration: BoxDecoration(
      color: k.chip,
      borderRadius: BorderRadius.circular(6),
      border: Border(left: BorderSide(color: k.coral, width: 3)),
    ),
    tableBorder: TableBorder.all(color: k.edge),
  );
}
