import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../services/app_lock.dart';
import 'auth_gate.dart';

/// Covers the whole app with a fingerprint screen: when it opens, and when the
/// person comes back after being away. The app keeps running underneath, so
/// booking and chat alerts still sound.
class LockGate extends StatefulWidget {
  const LockGate({super.key, required this.child});
  final Widget child;

  static const relockAfter = Duration(minutes: 5);

  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> with WidgetsBindingObserver {
  DateTime? _leftAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _leftAt ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final left = _leftAt;
      _leftAt = null;
      if (AppLock.protected != null &&
          left != null &&
          DateTime.now().difference(left) >= LockGate.relockAfter) {
        FocusManager.instance.primaryFocus?.unfocus();
        AppLock.locked.value = true;
      }
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: AppLock.locked,
    builder: (context, locked, _) =>
        Stack(children: [widget.child, if (locked) const _LockScreen()]),
  );
}

class _LockScreen extends StatefulWidget {
  const _LockScreen();

  @override
  State<_LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<_LockScreen> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
  }

  Future<void> _unlock() async {
    if (_busy || !mounted) return;
    setState(() => _busy = true);
    final ok = await AppLock.ask('Unlock GelloRide');
    if (ok) AppLock.locked.value = false;
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _logOut() async {
    final context = AppLock.navigator.currentContext;
    if (context != null) await signOut(context);
    AppLock.locked.value = false;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.fingerprint, size: 96, color: Brand.blue),
            const SizedBox(height: 16),
            const Text(
              'GelloRide is locked',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: Brand.deep,
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _busy ? null : _unlock,
              icon: const Icon(Icons.lock_open),
              label: const Text('Unlock'),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _logOut,
              child: const Text('Log out and use password'),
            ),
          ],
        ),
      ),
    ),
  );
}

/// After signing in, asks once whether to use fingerprint unlock.
class FingerprintOffer extends StatefulWidget {
  const FingerprintOffer({
    super.key,
    required this.userId,
    required this.child,
  });
  final String userId;
  final Widget child;

  @override
  State<FingerprintOffer> createState() => _FingerprintOfferState();
}

class _FingerprintOfferState extends State<FingerprintOffer> {
  @override
  void initState() {
    super.initState();
    _offer();
  }

  Future<void> _offer() async {
    if (!await AppLock.shouldOffer(widget.userId) || !mounted) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.fingerprint, size: 48, color: Brand.blue),
        title: const Text('Use your fingerprint?'),
        content: const Text(
          'Open GelloRide with your fingerprint. You can change this any time '
          'in Account.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Turn on'),
          ),
        ],
      ),
    );
    if (yes == true) await AppLock.turnOn(widget.userId);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
