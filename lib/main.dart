import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'core/config.dart';
import 'core/theme.dart';
import 'screens/auth_gate.dart';
import 'services/auth.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (isOnline) {
    await Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: firebaseApiKey,
        appId: firebaseAppId,
        messagingSenderId: firebaseMessagingSenderId,
        projectId: firebaseProjectId,
      ),
    );
  }
  runApp(const GelloRideApp());
}

class GelloRideApp extends StatefulWidget {
  const GelloRideApp({super.key});

  @override
  State<GelloRideApp> createState() => _GelloRideAppState();
}

class _GelloRideAppState extends State<GelloRideApp> {
  final _navigator = GlobalKey<NavigatorState>();
  StreamSubscription<fb.User?>? _auth;
  bool _first = true;

  @override
  void initState() {
    super.initState();
    if (!isOnline) return;
    // Google sign-in finishes outside the login screen.
    _auth = firebaseAuth.authStateChanges().listen((user) {
      final id = user?.uid;
      if (_first) {
        _first = false;
        Auth.shownUserId ??= id;
        return;
      }
      if (id == null || Auth.busy || id == Auth.shownUserId) return;
      Auth.shownUserId = id;
      final context = _navigator.currentContext;
      if (context != null) restart(context);
    }, onError: (Object _) {});
  }

  @override
  void dispose() {
    _auth?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'GelloRide',
    navigatorKey: _navigator,
    debugShowCheckedModeBanner: false,
    theme: brandTheme(),
    home: const AuthGate(minSplash: Duration(milliseconds: 2200)),
  );
}
