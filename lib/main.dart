import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import 'core/config.dart';
import 'core/theme.dart';
import 'screens/auth_gate.dart';
import 'services/auth.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (isOnline) {
    await sb.Supabase.initialize(url: supabaseUrl, anonKey: supabaseKey);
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
  StreamSubscription<sb.AuthState>? _auth;

  @override
  void initState() {
    super.initState();
    if (!isOnline) return;
    // Google sign-in and email links finish outside the login screen.
    _auth = db.auth.onAuthStateChange.listen((state) {
      final id = state.session?.user.id;
      if (state.event != sb.AuthChangeEvent.signedIn ||
          Auth.busy ||
          id == null ||
          id == Auth.shownUserId) {
        return;
      }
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
    home: const AuthGate(),
  );
}
