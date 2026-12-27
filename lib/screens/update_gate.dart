import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../services/update_check.dart';

/// Shows the app, unless the server says this version is too old. Then it
/// shows an "update the app" screen instead.
class UpdateGate extends StatefulWidget {
  const UpdateGate({super.key, required this.child});

  final Widget child;

  @override
  State<UpdateGate> createState() => _UpdateGateState();
}

class _UpdateGateState extends State<UpdateGate> {
  String? _url;

  @override
  void initState() {
    super.initState();
    UpdateCheck.mustUpdate().then((url) {
      if (mounted && url != null) setState(() => _url = url);
    });
  }

  @override
  Widget build(BuildContext context) {
    final url = _url;
    if (url == null) return widget.child;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.system_update, size: 72, color: Brand.blue),
              const SizedBox(height: 20),
              const Text(
                'Please update GelloRide',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: Brand.deep,
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'This version is out of date and can no longer book trips. '
                'Update to the newest version to keep using the app.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Brand.muted),
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: () => UpdateCheck.open(url),
                icon: const Icon(Icons.open_in_new),
                label: const Text('Update now'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
