import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'core/theme.dart';
import 'screens/auth_gate.dart';
import 'screens/lock_gate.dart';
import 'screens/update_gate.dart';
import 'services/app_lock.dart';
import 'services/safety.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Crashes and errors go to the admin website (Security tab) when online.
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    Safety.reportError(details.exception, details.stack);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    Safety.reportError(error, stack);
    return true;
  };
  runApp(const GelloRideApp());
}

class GelloRideApp extends StatelessWidget {
  const GelloRideApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'GelloRide',
    debugShowCheckedModeBanner: false,
    theme: brandTheme(),
    navigatorKey: AppLock.navigator,
    builder: (context, child) => LockGate(child: child!),
    home: const UpdateGate(
      child: AuthGate(minSplash: Duration(milliseconds: 2200)),
    ),
  );
}
