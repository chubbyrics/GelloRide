import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../services/app_lock.dart';

/// The on/off switch in the Account tab.
class FingerprintTile extends StatefulWidget {
  const FingerprintTile({super.key, required this.userId});
  final String userId;

  @override
  State<FingerprintTile> createState() => _FingerprintTileState();
}

class _FingerprintTileState extends State<FingerprintTile> {
  bool _available = false;
  bool _on = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final available = await AppLock.available();
    final on = await AppLock.isOn(widget.userId);
    if (!mounted) return;
    setState(() {
      _available = available;
      _on = on;
    });
  }

  Future<void> _change(bool value) async {
    if (value) {
      await AppLock.turnOn(widget.userId);
    } else {
      await AppLock.turnOff();
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) => Card(
    child: SwitchListTile(
      secondary: const Icon(Icons.fingerprint, color: Brand.blue),
      title: const Text('Fingerprint unlock'),
      subtitle: Text(
        _available || _on
            ? 'Ask for your fingerprint when the app opens'
            : 'Add a fingerprint in your phone settings first',
      ),
      value: _on,
      onChanged: _available || _on ? _change : null,
    ),
  );
}
