// "Your day" on the home screen: how much today holds and what comes next. A
// tap opens the whole brief (brief_screen.dart).
import 'package:material_ui/material_ui.dart';

import 'brief.dart';
import 'look.dart';

class BriefCard extends StatelessWidget {
  const BriefCard(this.brief, {super.key, required this.onTap});
  final Brief brief;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = KevinColors.of(context);
    final text = Theme.of(context).textTheme;
    final next = _nextWords(context);
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SoftCard(
          onPeach: true,
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Tag(
                      'Your day',
                      icon: Icons.today,
                      kind: TagKind.purple,
                    ),
                    const SizedBox(height: 8),
                    Text(dayInWords(brief), style: text.titleMedium),
                    if (next != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        next,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall?.copyWith(color: k.soft),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right, color: k.soft),
            ],
          ),
        ),
      ),
    );
  }

  /// "Next: 3:00 PM, Dentist", or null when no plan comes today.
  String? _nextWords(BuildContext context) {
    final event = brief.nextEvent;
    if (event == null) return null;
    final time = phoneTime(context, TimeOfDay.fromDateTime(event.start));
    return 'Next: $time, ${event.title}';
  }
}

/// "2 plans, 1 task and 1 reminder today."
String dayInWords(Brief brief) {
  final counts = [
    ..._count(brief.eventsOn(brief.today).length, 'plan'),
    ..._count(brief.tasksForToday.length, 'task'),
    ..._count(brief.remindersLeftToday.length, 'reminder'),
  ];
  if (counts.isNotEmpty) return '${joinWords(counts)} today.';
  // "Nothing" would be a guess when a part is missing.
  if (brief.unreachable.isNotEmpty) return 'I can only see part of your day.';
  return 'Nothing planned for today.';
}

/// "1 plan" or "2 plans", and nothing for none.
List<String> _count(int count, String name) {
  if (count == 0) return const [];
  return [count == 1 ? '1 $name' : '$count ${name}s'];
}

/// "a", "a and b" or "a, b and c".
String joinWords(List<String> words) {
  if (words.length < 2) return words.join();
  final allButLast = words.sublist(0, words.length - 1);
  return '${allButLast.join(', ')} and ${words.last}';
}
