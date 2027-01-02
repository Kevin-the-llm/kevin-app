// "Add this task?": something this person still has to do, in somebody else's
// words. Kevin found it in what he reads, and it waits on the server for a yes.
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'found_in.dart';
import 'look.dart';

/// A to-do that waits for the person's yes.
class FoundTask {
  const FoundTask(this.id, this.title, {this.day, this.source = '', this.link});
  final String id;
  final String title;

  /// The day it must be done by, or null when nobody said one.
  final DateTime? day;

  /// The app Kevin read it in, like "email".
  final String source;

  /// Opens the item Kevin read it in, or null.
  final String? link;

  /// Null when a part is missing.
  static FoundTask? from(dynamic json) {
    if (json is! Map) return null;
    final id = json['id'], title = json['title'];
    if (id is! String || title is! String) return null;
    return FoundTask(
      id,
      withoutDirectionMarks(title),
      day: DateTime.tryParse('${json['date']}'),
      source: '${json['source'] ?? ''}',
      link: linkIn(json),
    );
  }

  /// "For January 9. From an email, in somebody else's words."
  String details(MaterialLocalizations words) {
    final parts = <String>[];
    final day = this.day;
    if (day != null) parts.add('For ${words.formatMediumDate(day)}.');
    final where = fromWhere(source);
    if (where.isNotEmpty) parts.add("$where, in somebody else's words.");
    return parts.join(' ');
  }
}

/// The card with Yes and No on the home screen.
class FoundTaskCard extends StatelessWidget {
  const FoundTaskCard(this.task, {super.key, required this.onAnswer});
  final FoundTask task;
  final ValueChanged<bool> onAnswer;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final details = task.details(MaterialLocalizations.of(context));
    return SoftCard(
      onPeach: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Tag('Add this task?', icon: Icons.task_alt),
          const SizedBox(height: 8),
          Text(task.title, style: text.titleMedium),
          if (details.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              details,
              style: text.bodySmall?.copyWith(
                color: KevinColors.of(context).soft,
              ),
            ),
          ],
          OpenFoundChip(task.link),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: PushButton('Yes', onTap: () => onAnswer(true))),
              const SizedBox(width: 10),
              Expanded(
                child: PushButton(
                  'No',
                  primary: false,
                  onTap: () => onAnswer(false),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
