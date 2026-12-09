// With a Supabase project in config.dart, accounts are online.
// Without it, DEMO MODE: accounts live on this phone only.
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../core/config.dart';

const bool isOnline = supabaseUrl != '' && supabaseKey != '';

/// Where Google sign-in and email links return to.
const authRedirect = 'ph.gelloride.gelloride://login-callback';

sb.SupabaseClient get db => sb.Supabase.instance.client;

enum Role {
  customer('Passenger / Customer'),
  driver('Driver'),
  admin('Admin');

  const Role(this.label);
  final String label;
}

/// Demo mode only. Online staff accounts are set up in Supabase.
const demoStaff = {
  Role.driver: (user: 'driver', password: 'driver123', name: 'Demo Driver'),
  Role.admin: (user: 'admin', password: 'admin123', name: 'Demo Admin'),
};

class Session {
  const Session(this.role, this.name, this.id);
  final Role role;
  final String name;
  final String id;
}

class AuthError implements Exception {
  const AuthError(this.message);
  final String message;
}

class Auth {
  static const _session = 'session';

  /// Online user the screens currently reflect.
  static String? shownUserId;

  /// True while a password login is still checking the account's role.
  static bool busy = false;

  static String _key(String email) => 'customer:$email';

  static String _hash(String email, String password) =>
      sha256.convert(utf8.encode('$email:$password')).toString();

  static Future<Session?> current() async {
    final prefs = await SharedPreferences.getInstance();
    if (isOnline) {
      final user = db.auth.currentUser;
      shownUserId = user?.id;
      if (user == null) return null;
      return _profile(user.id);
    }
    final saved = prefs.getStringList(_session);
    if (saved == null || saved.length < 3) return null;
    return Session(Role.values.byName(saved[0]), saved[1], saved[2]);
  }

  /// Reads the role from the server, or the last saved copy when offline.
  static Future<Session> _profile(String id) async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final row = await db
          .from('profiles')
          .select()
          .eq('id', id)
          .single()
          .timeout(const Duration(seconds: 10));
      await prefs.setStringList('profile:$id', [
        row['role'] as String,
        row['full_name'] as String,
      ]);
    } catch (_) {
      // Fall through to the saved copy.
    }
    final saved = prefs.getStringList('profile:$id');
    if (saved == null) return Session(Role.customer, 'Customer', id);
    return Session(Role.values.byName(saved[0]), saved[1], id);
  }

  static Future<Session> _open(Role role, String name, String id) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_session, [role.name, name, id]);
    return Session(role, name, id);
  }

  static Future<void> login(Role role, String user, String password) async {
    final id = user.trim().toLowerCase();
    if (isOnline) return _onlineLogin(role, id, password);
    if (role != Role.customer) {
      final staff = demoStaff[role]!;
      if (id != staff.user || password != staff.password) {
        throw const AuthError('Wrong login details.');
      }
      await _open(role, staff.name, staff.user);
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    final account = prefs.getStringList(_key(id));
    if (account == null || account[1] != _hash(id, password)) {
      throw const AuthError('Wrong email or password.');
    }
    await _open(role, account[0], id);
  }

  static Future<void> _onlineLogin(
    Role role,
    String email,
    String password,
  ) async {
    busy = true;
    try {
      final res = await db.auth.signInWithPassword(
        email: email,
        password: password,
      );
      final session = await _profile(res.user!.id);
      if (session.role != role) {
        await db.auth.signOut();
        throw AuthError('This is not a ${role.label} account.');
      }
      shownUserId = session.id;
    } on sb.AuthException catch (e) {
      throw AuthError(e.message);
    } finally {
      busy = false;
    }
  }

  /// Returns true when the customer must confirm their email first.
  static Future<bool> register(
    String name,
    String email,
    String password,
  ) async {
    final id = email.trim().toLowerCase();
    if (isOnline) {
      try {
        final res = await db.auth.signUp(
          email: id,
          password: password,
          data: {'full_name': name.trim()},
          emailRedirectTo: authRedirect,
        );
        return res.session == null;
      } on sb.AuthException catch (e) {
        throw AuthError(e.message);
      }
    }
    final prefs = await SharedPreferences.getInstance();
    if (prefs.containsKey(_key(id))) {
      throw const AuthError('That email already has an account.');
    }
    await prefs.setStringList(_key(id), [name.trim(), _hash(id, password)]);
    await _open(Role.customer, name.trim(), id);
    return false;
  }

  static Future<void> google() async {
    if (!isOnline) {
      throw const AuthError(
        'Google sign-in needs the online database to be set up first.',
      );
    }
    try {
      await db.auth.signInWithOAuth(
        sb.OAuthProvider.google,
        redirectTo: authRedirect,
      );
    } on sb.AuthException catch (e) {
      throw AuthError(e.message);
    }
  }

  static Future<void> logout() async {
    if (isOnline) {
      shownUserId = null;
      await db.auth.signOut();
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_session);
  }
}
