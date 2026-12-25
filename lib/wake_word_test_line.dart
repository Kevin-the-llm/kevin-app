// The line under the "Hey Kevin" setting that shows if Kevin listens now, and
// how close the last sounds came to his name.
import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'wake_word.dart';

class WakeWordTest extends StatefulWidget {
  const WakeWordTest({super.key});

  @override
  State<WakeWordTest> createState() => _WakeWordTestState();
}

class _WakeWordTestState extends State<WakeWordTest> {
  /// The match stays on the screen this long, so a person can read it.
  static const _reportsToKeep = 10;

  Timer? _everySecond;

  /// The newest is last. Null: Kevin did not listen at that moment.
  final _reports = <WakeWordReport?>[];

  @override
  void initState() {
    super.initState();
    _everySecond = Timer.periodic(const Duration(seconds: 1), (_) => _look());
  }

  @override
  void dispose() {
    _everySecond?.cancel();
    super.dispose();
  }

  Future<void> _look() async {
    final report = await WakeWord.report();
    if (!mounted) return;
    setState(() {
      _reports.add(report);
      if (_reports.length > _reportsToKeep) _reports.removeAt(0);
    });
  }

  @override
  Widget build(BuildContext context) => Text(_words());

  String _words() {
    if (_reports.isEmpty) return 'Checking if Kevin listens...';
    final now = _reports.last;
    if (now == null || !now.isListening) return 'Kevin is not listening now.';
    if (!now.hasSound) {
      return 'Kevin hears nothing at all. Another app may be using the '
          'microphone.';
    }
    return 'Kevin is listening. Say "Hey Kevin" to test him. Closest match in '
        'the last 10 seconds: ${_percent(_closestMatch())}. He answers at '
        '${_percent(now.sureEnough)}.';
  }

  double _closestMatch() {
    var closest = 0.0;
    for (final report in _reports) {
      if (report != null) closest = math.max(closest, report.closestMatch);
    }
    return closest;
  }

  String _percent(double part) => '${(part * 100).floor()}%';
}
