// DEMO LOGIN ONLY: accounts live on this phone. Real accounts need a server.
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum Role {
  customer('Passenger / Customer'),
  driver('Driver'),
  admin('Admin');

  const Role(this.label);
  final String label;
}

/// Test accounts for the staff portals. Remove when a real server is added.
const demoStaff = {
  Role.driver: (user: 'driver', password: 'driver123', name: 'Demo Driver'),
  Role.admin: (user: 'admin', password: 'admin123', name: 'Demo Admin'),
};

class Session {
  const Session(this.role, this.name);
  final Role role;
  final String name;
}

class Auth {
  static const _session = 'session';

  static String _key(String mobile) => 'customer:$mobile';

  static String _hash(String mobile, String password) =>
      sha256.convert(utf8.encode('$mobile:$password')).toString();

  static Future<Session?> current() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(_session);
    if (saved == null) return null;
    return Session(Role.values.byName(saved[0]), saved[1]);
  }

  static Future<Session> _open(Role role, String name) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_session, [role.name, name]);
    return Session(role, name);
  }

  /// Returns null when the user or password is wrong for this portal.
  static Future<Session?> login(Role role, String user, String password) async {
    final id = user.trim();
    if (role != Role.customer) {
      final staff = demoStaff[role]!;
      if (id != staff.user || password != staff.password) return null;
      return _open(role, staff.name);
    }
    final prefs = await SharedPreferences.getInstance();
    final account = prefs.getStringList(_key(id));
    if (account == null || account[1] != _hash(id, password)) return null;
    return _open(role, account[0]);
  }

  /// Returns null when the mobile number already has an account.
  static Future<Session?> register(
    String name,
    String mobile,
    String password,
  ) async {
    final id = mobile.trim();
    final prefs = await SharedPreferences.getInstance();
    if (prefs.containsKey(_key(id))) return null;
    await prefs.setStringList(_key(id), [name.trim(), _hash(id, password)]);
    return _open(Role.customer, name.trim());
  }

  static Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_session);
  }
}
