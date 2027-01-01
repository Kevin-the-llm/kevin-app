// The whole daily brief: the weather, today's plans, tasks and reminders, and
// what comes tomorrow.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'brief.dart';
import 'brief_card.dart';
import 'day_answer.dart';
import 'day_copy.dart';
import 'look.dart';
import 'weather_card.dart';
import 'weather_card_view.dart';

/// The server knows this sentence and answers with today's weather card.
const weatherAsk = "What's the weather today?";

class BriefScreen extends StatefulWidget {
  const BriefScreen({
    super.key,
    required this.api,
    required this.onSignedOut,
    this.now = DateTime.now,
  });
  final Api api;
  final VoidCallback onSignedOut;

  /// A test sets its own time.
  final DateTime Function() now;

  @override
  State<BriefScreen> createState() => _BriefScreenState();
}

class _BriefScreenState extends State<BriefScreen> with WidgetsBindingObserver {
  /// Null until it loaded.
  Brief? brief;
  WeatherCard? weather;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// The phone can have slept until the next day.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_load());
  }

  Future<void> _load() async {
    // On its own: a slow forecast does not hold up the plans.
    unawaited(_loadWeather());
    try {
      final newBrief = await getBrief(widget.api, widget.now());
      if (mounted) setState(() => brief = newBrief);
    } on SignedOut {
      if (mounted) widget.onSignedOut();
    }
  }

  Future<void> _loadWeather() async {
    final answer = await widget.api.quickWeather(weatherAsk);
    if (mounted) setState(() => weather = answer?.weather);
  }

  @override
  Widget build(BuildContext context) {
    final loadedBrief = brief;
    return Scaffold(
      body: NarrowSafeArea(
        child: Column(
          children: [
            const Header('Your day'),
            Expanded(
              child: loadedBrief == null
                  ? const Center(child: CircularProgressIndicator())
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                        children: _parts(context, loadedBrief),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _parts(BuildContext context, Brief brief) {
    final text = Theme.of(context).textTheme;
    final soft = KevinColors.of(context).soft;
    final words = MaterialLocalizations.of(context);
    final weather = this.weather;
    final today = _todayRows(context, brief);
    final tomorrow = _tomorrowRows(context, brief);
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
        child: Text(
          words.formatFullDate(brief.today),
          style: text.bodyMedium?.copyWith(color: soft),
        ),
      ),
      if (weather != null) WeatherCardView(weather),
      if (brief.unreachable.isNotEmpty) _UnreachableCard(brief.unreachable),
      if (today.isNotEmpty)
        ...today
      else if (brief.unreachable.isEmpty)
        SoftCard(
          child: Text('Nothing planned for today.', style: text.titleMedium),
        ),
      if (tomorrow.isNotEmpty)
        _Section(
          'Tomorrow',
          icon: Icons.wb_twilight,
          kind: TagKind.purple,
          rows: tomorrow,
        ),
    ];
  }

  List<Widget> _todayRows(BuildContext context, Brief brief) {
    final events = brief.eventsOn(brief.today);
    final tasks = brief.tasksForToday;
    final reminders = brief.remindersLeftToday;
    return [
      if (events.isNotEmpty)
        _Section(
          'Plans',
          icon: Icons.event,
          kind: TagKind.blue,
          rows: [
            for (final event in events)
              _eventRow(
                context,
                event,
                brief.today,
                isOver: !event.end.isAfter(brief.madeAt),
              ),
          ],
        ),
      if (tasks.isNotEmpty)
        _Section(
          'To do',
          icon: Icons.task_alt,
          kind: TagKind.green,
          rows: [
            for (final task in tasks)
              _taskRow(context, task, isLate: brief.isLate(task)),
          ],
        ),
      if (reminders.isNotEmpty)
        _Section(
          'Reminders',
          icon: Icons.notifications,
          kind: TagKind.yellow,
          rows: [
            for (final reminder in reminders)
              _Row(
                reminder.text,
                details: phoneTime(
                  context,
                  TimeOfDay.fromDateTime(reminder.at),
                ),
              ),
          ],
        ),
    ];
  }

  List<_Row> _tomorrowRows(BuildContext context, Brief brief) => [
    for (final event in brief.eventsOn(brief.tomorrow))
      _eventRow(context, event, brief.tomorrow),
    for (final task in brief.tasksForTomorrow) _taskRow(context, task),
  ];

  _Row _eventRow(
    BuildContext context,
    DayEvent event,
    DateTime day, {
    bool isOver = false,
  }) {
    final time = eventTime(context, event, day);
    return _Row(
      event.title,
      details: event.location.isEmpty ? time : '$time, ${event.location}',
      isOver: isOver,
    );
  }

  _Row _taskRow(BuildContext context, DayTask task, {bool isLate = false}) =>
      _Row(task.title, details: _taskDetails(context, task, isLate: isLate));

  /// "Late, from Mon, Dec 28", "6:00 PM", "Last day for this" or "Any time".
  String _taskDetails(
    BuildContext context,
    DayTask task, {
    required bool isLate,
  }) {
    if (isLate) {
      final day = DateTime.parse(task.day!);
      final dayName = MaterialLocalizations.of(context).formatMediumDate(day);
      return 'Late, from $dayName';
    }
    final time = task.time;
    if (task.date != null && time != null) {
      final moment = DateTime.parse('${task.date}T$time');
      return phoneTime(context, TimeOfDay.fromDateTime(moment));
    }
    return task.date == null ? 'Last day for this' : 'Any time';
  }
}

/// One card with a name and its rows.
class _Section extends StatelessWidget {
  const _Section(
    this.title, {
    required this.icon,
    required this.kind,
    required this.rows,
  });
  final String title;
  final IconData icon;
  final TagKind kind;
  final List<_Row> rows;

  @override
  Widget build(BuildContext context) => SoftCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Tag(title, icon: icon, kind: kind),
        const SizedBox(height: 2),
        ...rows,
      ],
    ),
  );
}

/// One plan, task or reminder.
class _Row extends StatelessWidget {
  const _Row(this.title, {required this.details, this.isOver = false});
  final String title;
  final String details;

  /// A plan that ended already is paler.
  final bool isOver;

  @override
  Widget build(BuildContext context) {
    final k = KevinColors.of(context);
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: text.titleMedium?.copyWith(color: isOver ? k.soft : k.ink),
            ),
            const SizedBox(height: 2),
            Text(details, style: text.bodySmall?.copyWith(color: k.soft)),
          ],
        ),
      ),
    );
  }
}

/// "I can't reach your calendar and your tasks now."
class _UnreachableCard extends StatelessWidget {
  const _UnreachableCard(this.parts);
  final List<BriefPart> parts;

  @override
  Widget build(BuildContext context) {
    final names = joinWords([for (final part in parts) part.words]);
    return SoftCard(
      child: Row(
        children: [
          Icon(Icons.cloud_off, color: KevinColors.of(context).soft),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              "I can't reach $names now.",
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }
}
