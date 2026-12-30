// The "Offline Kevin" switch on the settings page: it downloads the model for
// answers without a connection, shows how far it is, and deletes it.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'day_copy.dart';
import 'look.dart';
import 'offline_model.dart';

class OfflineModelCard extends StatefulWidget {
  const OfflineModelCard({super.key});

  @override
  State<OfflineModelCard> createState() => _OfflineModelCardState();
}

class _OfflineModelCardState extends State<OfflineModelCard> {
  bool isSupported = false;
  OfflineModelStatus status = const OfflineModelStatus(OfflineModelState.off);

  /// Why the last tap started no download. Empty when it did.
  String startTrouble = '';
  Timer? _nextLook;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _nextLook?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final supported = await OfflineModel.isSupported();
    if (!mounted) return;
    setState(() => isSupported = supported);
    if (supported) await _look();
  }

  /// Reads the status now, and every second while it can change.
  Future<void> _look() async {
    _nextLook?.cancel();
    final now = await OfflineModel.status();
    if (!mounted) return;
    setState(() => status = now);
    _nextLook?.cancel();
    if (now.isMoving) _nextLook = Timer(const Duration(seconds: 1), _look);
  }

  Future<void> _setOn(bool on) => on ? _turnOn() : _turnOff();

  Future<void> _turnOn() async {
    final mayUseMobileData = await _askHowToDownload();
    if (mayUseMobileData == null) return;
    final trouble = await OfflineModel.start(
      mayUseMobileData: mayUseMobileData,
    );
    if (!mounted) return;
    setState(() => startTrouble = trouble ?? '');
    await _look();
  }

  Future<void> _turnOff() async {
    if (!await _mayDelete()) return;
    await OfflineModel.turnOff();
    await forgetDayCopy();
    if (!mounted) return;
    setState(() => startTrouble = '');
    await _look();
  }

  /// True to use mobile data too, false for Wi-Fi only, null for no download.
  Future<bool?> _askHowToDownload() => showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Download offline Kevin?'),
      content: Text(
        'The download is ${_gigabytes(status.sizeBytes)}. It goes on when you '
        'close the app.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Also on mobile data'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Only on Wi-Fi'),
        ),
      ],
    ),
  );

  Future<bool> _mayDelete() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Turn off offline Kevin?'),
        content: const Text(
          'This deletes what was downloaded. To use it again, you have to '
          'download it again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Turn off'),
          ),
        ],
      ),
    );
    return yes ?? false;
  }

  @override
  Widget build(BuildContext context) {
    if (!isSupported) return const SizedBox.shrink();
    final isDownloading = status.state == OfflineModelState.downloading;
    final hasFailed = status.state == OfflineModelState.failed;
    return SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Material(
            type: MaterialType.transparency,
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Offline Kevin'),
              subtitle: const Text(
                'Without a connection, a smaller Kevin on this phone answers. '
                'He knows less and makes more mistakes.',
              ),
              value: status.state != OfflineModelState.off,
              onChanged: _setOn,
            ),
          ),
          Text(_statusWords()),
          if (isDownloading) ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(value: status.doneBytes / status.sizeBytes),
          ],
          if (hasFailed)
            TextButton(onPressed: _turnOn, child: const Text('Try again')),
        ],
      ),
    );
  }

  String _statusWords() {
    final size = _gigabytes(status.sizeBytes);
    final space = _gigabytes(status.spaceBytes);
    switch (status.state) {
      case OfflineModelState.off:
        if (startTrouble.isNotEmpty) return _troubleWords(startTrouble);
        return 'Turning it on downloads $size. It then uses $space on this phone.';
      case OfflineModelState.waiting:
        if (status.reason == 'wifi') return 'The download waits for Wi-Fi.';
        return 'The download waits for a connection.';
      case OfflineModelState.downloading:
        return 'Downloading: ${_gigabytes(status.doneBytes)} of $size.';
      case OfflineModelState.checking:
        return 'Checking the download...';
      case OfflineModelState.ready:
        return 'Ready. It uses $space on this phone.';
      case OfflineModelState.failed:
        return _troubleWords(status.reason);
    }
  }

  String _troubleWords(String trouble) {
    if (trouble == 'space') {
      final space = _gigabytes(status.spaceBytes);
      return 'This phone has too little free space. Offline Kevin needs '
          '$space, and 1 GB to spare.';
    }
    return 'The download did not work.';
  }

  /// "3.5 GB", as the phone's own storage page counts.
  String _gigabytes(int bytes) => '${(bytes / 1e9).toStringAsFixed(1)} GB';
}
