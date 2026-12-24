// The weather card on the screen (see weather_card.dart): the weather now,
// then hour by hour for one day or day by day for more.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'look.dart';
import 'weather_card.dart';
import 'weather_icon.dart';

/// True when the person picked °C on a card. All cards on the screen follow.
final weatherInCelsius = ValueNotifier<bool>(false);

/// What the row of hours or days shows.
enum WeatherTab {
  temperature('Temperature'),
  precipitation('Precipitation'),
  wind('Wind');

  const WeatherTab(this.label);
  final String label;
}

const _weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

const _windAngles = {
  'N': 0,
  'NE': 45,
  'E': 90,
  'SE': 135,
  'S': 180,
  'SW': 225,
  'W': 270,
  'NW': 315,
};

String weekdayName(DateTime date) => _weekdays[date.weekday - 1];

/// "18°", in the unit the person picked.
String degrees(num fahrenheit, {required bool celsius}) {
  final shown = celsius ? (fahrenheit - 32) * 5 / 9 : fahrenheit;
  return '${shown.round()}°';
}

/// "12 mph", or "19 km/h" next to Celsius.
String windSpeed(num milesPerHour, {required bool celsius}) {
  if (celsius) return '${(milesPerHour * 1.609344).round()} km/h';
  return '${milesPerHour.round()} mph';
}

/// "5 PM", or "17:00" on a phone set to 24 hours.
String hourLabel(DateTime time, {required bool use24Hours}) {
  if (use24Hours) return '${time.hour.toString().padLeft(2, '0')}:00';
  final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;
  return '$hour ${time.hour < 12 ? 'AM' : 'PM'}';
}

class WeatherCardView extends StatefulWidget {
  const WeatherCardView(this.card, {super.key});
  final WeatherCard card;

  @override
  State<WeatherCardView> createState() => _WeatherCardViewState();
}

class _WeatherCardViewState extends State<WeatherCardView> {
  WeatherTab _tab = WeatherTab.temperature;

  @override
  Widget build(BuildContext context) {
    final k = KevinColors.of(context);
    return ValueListenableBuilder<bool>(
      valueListenable: weatherInCelsius,
      builder: (context, celsius, _) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          color: k.bg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: k.edge),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: _Header(widget.card, celsius: celsius),
            ),
            const SizedBox(height: 10),
            _tabs(),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(children: _columns(context, celsius)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
              // The free data asks for its source to be named.
              child: Text(
                'Weather data by Open-Meteo.com',
                style: TextStyle(color: k.soft, fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tabs() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Row(
      children: [
        for (final tab in WeatherTab.values)
          _TabButton(
            tab.label,
            selected: tab == _tab,
            onTap: () => setState(() => _tab = tab),
          ),
      ],
    ),
  );

  List<Widget> _columns(BuildContext context, bool celsius) {
    final card = widget.card;
    if (card.hourly) {
      final use24Hours = MediaQuery.alwaysUse24HourFormatOf(context);
      return [
        for (final hour in card.hours)
          _Column(
            title: hourLabel(hour.time, use24Hours: use24Hours),
            tab: _tab,
            sky: hour.sky,
            isDay: hour.isDay,
            chance: hour.chance,
            temperature: degrees(hour.temp, celsius: celsius),
            wind: windSpeed(hour.wind, celsius: celsius),
            windFrom: hour.windFrom,
          ),
      ];
    }
    return [
      for (final day in card.days)
        _Column(
          title: weekdayName(day.date).substring(0, 3),
          // Past a week the same weekday comes again, so the date helps.
          subtitle: card.days.length > 7
              ? '${day.date.month}/${day.date.day}'
              : null,
          tab: _tab,
          sky: day.sky,
          isDay: true,
          chance: day.chance,
          temperature:
              '${degrees(day.high, celsius: celsius)} / '
              '${degrees(day.low, celsius: celsius)}',
          wind: windSpeed(day.wind, celsius: celsius),
          windFrom: day.windFrom,
        ),
    ];
  }
}

/// The day and place, the big temperature, and the day's high and low.
class _Header extends StatelessWidget {
  const _Header(this.card, {required this.celsius});
  final WeatherCard card;
  final bool celsius;

  @override
  Widget build(BuildContext context) {
    final k = KevinColors.of(context);
    final day = card.days.first;
    final now = card.now;
    final title = [
      weekdayName(day.date),
      if (card.place.isNotEmpty) card.place,
    ].join(' • ');
    final facts = [
      'High: ${degrees(day.high, celsius: celsius)}',
      'Low: ${degrees(day.low, celsius: celsius)}',
      'Precip: ${day.chance}%',
    ].join('   ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            WeatherIcon(
              now?.sky ?? day.sky,
              isDay: now?.isDay ?? true,
              size: 58,
            ),
            const SizedBox(width: 14),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  children: [
                    Text(
                      // A coming day has no "now", so its high leads.
                      degrees(now?.temp ?? day.high, celsius: celsius),
                      style: const TextStyle(
                        fontSize: 42,
                        height: 1.1,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 6),
                    _UnitButton('C', selected: celsius),
                    Text('|', style: TextStyle(color: k.soft, fontSize: 20)),
                    _UnitButton('F', selected: !celsius),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          now?.text ?? day.text,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 2),
        Text(facts, style: TextStyle(color: k.soft, fontSize: 14)),
      ],
    );
  }
}

/// "°C" or "°F" next to the big temperature. A tap switches every card.
class _UnitButton extends StatelessWidget {
  const _UnitButton(this.unit, {required this.selected});
  final String unit;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final k = KevinColors.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: unit == 'C' ? 'Celsius' : 'Fahrenheit',
      excludeSemantics: true,
      child: InkResponse(
        onTap: () => weatherInCelsius.value = unit == 'C',
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Text(
            '°$unit',
            style: TextStyle(
              color: selected ? k.ink : k.soft.withValues(alpha: 0.7),
              fontSize: 22,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton(this.label, {required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final k = KevinColors.of(context);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? k.peach : Colors.transparent,
        borderRadius: BorderRadius.circular(99),
        child: InkWell(
          borderRadius: BorderRadius.circular(99),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Text(
              label,
              style: TextStyle(
                color: selected ? k.chipInk : k.soft,
                fontSize: 14,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One hour or one day.
class _Column extends StatelessWidget {
  const _Column({
    required this.title,
    required this.tab,
    required this.sky,
    required this.isDay,
    required this.chance,
    required this.temperature,
    required this.wind,
    required this.windFrom,
    this.subtitle,
  });
  final String title;
  final String? subtitle;
  final WeatherTab tab;
  final CardSky sky;
  final bool isDay;
  final int chance;
  final String temperature, wind, windFrom;

  @override
  Widget build(BuildContext context) {
    final k = KevinColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final blue = dark ? const Color(0xFF7DB4FF) : const Color(0xFF1B63C6);
    final date = subtitle;
    return Semantics(
      label: _spoken,
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minWidth: 58),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Column(
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            if (date != null)
              Text(date, style: TextStyle(color: k.soft, fontSize: 12)),
            const SizedBox(height: 8),
            ...switch (tab) {
              WeatherTab.temperature => _temperature(blue),
              WeatherTab.precipitation => _precipitation(blue, k),
              WeatherTab.wind => _wind(blue, k),
            },
          ],
        ),
      ),
    );
  }

  String get _spoken {
    final from = windFrom.isEmpty ? '' : ' from $windFrom';
    final facts = switch (tab) {
      WeatherTab.temperature =>
        '${skyWords(sky, isDay: isDay)}, $temperature, $chance% precipitation',
      WeatherTab.precipitation => '$chance% precipitation',
      WeatherTab.wind => 'wind $wind$from',
    };
    return '$title: $facts';
  }

  List<Widget> _temperature(Color blue) => [
    WeatherIcon(sky, isDay: isDay),
    const SizedBox(height: 6),
    Text('$chance%', style: TextStyle(color: blue, fontSize: 13.5)),
    const SizedBox(height: 4),
    Text(temperature, style: const TextStyle(fontSize: 14.5)),
  ];

  /// A bar that fills up with the chance of rain or snow.
  List<Widget> _precipitation(Color blue, KevinColors k) => [
    Container(
      width: 20,
      height: 58,
      alignment: Alignment.bottomCenter,
      decoration: BoxDecoration(
        color: k.chip,
        borderRadius: BorderRadius.circular(6),
      ),
      child: FractionallySizedBox(
        heightFactor: chance / 100,
        child: Container(
          decoration: BoxDecoration(
            color: blue,
            borderRadius: BorderRadius.circular(6),
          ),
        ),
      ),
    ),
    const SizedBox(height: 6),
    Text('$chance%', style: TextStyle(color: blue, fontSize: 14.5)),
  ];

  /// An arrow that points where the wind goes, with where it comes from.
  List<Widget> _wind(Color blue, KevinColors k) => [
    SizedBox(
      height: 34,
      child: windFrom.isEmpty
          ? null
          : Transform.rotate(
              angle: ((_windAngles[windFrom] ?? 0) + 180) * math.pi / 180,
              child: Icon(Icons.navigation, color: blue, size: 24),
            ),
    ),
    const SizedBox(height: 6),
    Text(windFrom, style: TextStyle(color: k.soft, fontSize: 13.5)),
    const SizedBox(height: 4),
    Text(wind, style: const TextStyle(fontSize: 14.5)),
  ];
}
