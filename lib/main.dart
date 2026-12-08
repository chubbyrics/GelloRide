import 'package:flutter/material.dart';

import 'core/theme.dart';
import 'screens/auth_gate.dart';

void main() => runApp(const GelloRideApp());

class GelloRideApp extends StatelessWidget {
  const GelloRideApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'GelloRide',
    debugShowCheckedModeBanner: false,
    theme: brandTheme(),
    home: const AuthGate(),
  );
}
