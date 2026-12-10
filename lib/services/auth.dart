// With Firebase values in config.dart, accounts are online.
// Without them, DEMO MODE: accounts live on this phone only.
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/config.dart';

const bool isOnline =
    firebaseApiKey != '' &&
    firebaseAppId != '' &&
    firebaseMessagingSenderId != '' &&
    firebaseProjectId != '';

fb.FirebaseAuth get firebaseAuth => fb.FirebaseAuth.instance;

enum Role {
  customer('Passenger / Customer'),
  driver('Driver'),
  admin('Admin');

  const Role(this.label);
  final String label;
}

/// Demo mode only. Online staff accounts are set up in the Firebase console.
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
  static const _timeout = Duration(seconds: 10);

  /// Online user the screens currently reflect.
  static String? shownUserId;

  /// True while our own login or sign-up is running.
  static bool busy = false;

  static String _key(String email) => 'customer:$email';

  static String _hash(String email, String password) =>
      sha256.convert(utf8.encode('$email:$password')).toString();

  static String _friendly(fb.FirebaseAuthException e) => switch (e.code) {
    'invalid-credential' ||
    'wrong-password' ||
    'user-not-found' ||
    'invalid-email' => 'Wrong email or password.',
    'email-already-in-use' => 'That email already has an account.',
    'weak-password' => 'Choose a longer password.',
    'network-request-failed' => 'No internet connection.',
    'too-many-requests' => 'Too many tries. Please wait and try again.',
    'user-disabled' => 'This account is disabled.',
    'web-context-canceled' || 'canceled' => 'Sign-in was cancelled.',
    _ => 'Sign-in failed (${e.code}).',
  };

  static Future<Session?> current() async {
    final prefs = await SharedPreferences.getInstance();
    if (isOnline) {
      final user = firebaseAuth.currentUser;
      shownUserId = user?.uid;
      if (user == null) return null;
      return _profile(user);
    }
    final saved = prefs.getStringList(_session);
    if (saved == null || saved.length < 3) return null;
    return Session(Role.values.byName(saved[0]), saved[1], saved[2]);
  }

  /// Reads the role from Firestore (creating a customer profile the first
  /// time), or the last saved copy when offline.
  static Future<Session> _profile(fb.User user) async {
    final prefs = await SharedPreferences.getInstance();
    final fallbackName =
        user.displayName ?? user.email?.split('@').first ?? 'Customer';
    try {
      final ref = FirebaseFirestore.instance.collection('users').doc(user.uid);
      var snap = await ref.get().timeout(_timeout);
      if (!snap.exists) {
        await ref
            .set({'role': 'customer', 'full_name': user.displayName ?? ''})
            .timeout(_timeout);
        snap = await ref.get().timeout(_timeout);
      }
      final data = snap.data()!;
      await prefs.setStringList('profile:${user.uid}', [
        data['role'] as String,
        (data['full_name'] as String?) ?? '',
      ]);
    } catch (_) {
      // Fall through to the saved copy.
    }
    final saved = prefs.getStringList('profile:${user.uid}');
    if (saved == null) return Session(Role.customer, fallbackName, user.uid);
    return Session(
      Role.values.byName(saved[0]),
      saved[1].isEmpty ? fallbackName : saved[1],
      user.uid,
    );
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
      final cred = await firebaseAuth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      final session = await _profile(cred.user!);
      if (session.role != role) {
        await firebaseAuth.signOut();
        throw AuthError('This is not a ${role.label} account.');
      }
      shownUserId = session.id;
    } on fb.FirebaseAuthException catch (e) {
      throw AuthError(_friendly(e));
    } finally {
      busy = false;
    }
  }

  /// Creates a customer account. Always returns false: no email step.
  static Future<bool> register(
    String name,
    String email,
    String password,
  ) async {
    final id = email.trim().toLowerCase();
    if (isOnline) {
      busy = true;
      try {
        final cred = await firebaseAuth.createUserWithEmailAndPassword(
          email: id,
          password: password,
        );
        await cred.user!.updateDisplayName(name.trim());
        await FirebaseFirestore.instance
            .collection('users')
            .doc(cred.user!.uid)
            .set({'role': 'customer', 'full_name': name.trim()});
        shownUserId = cred.user!.uid;
      } on fb.FirebaseAuthException catch (e) {
        throw AuthError(_friendly(e));
      } finally {
        busy = false;
      }
      return false;
    }
    final prefs = await SharedPreferences.getInstance();
    if (prefs.containsKey(_key(id))) {
      throw const AuthError('That email already has an account.');
    }
    await prefs.setStringList(_key(id), [name.trim(), _hash(id, password)]);
    await _open(Role.customer, name.trim(), id);
    return false;
  }

  /// The app restarts itself when sign-in finishes (see main.dart).
  static Future<void> google() async {
    if (!isOnline) {
      throw const AuthError(
        'Google sign-in needs the online database to be set up first.',
      );
    }
    try {
      await firebaseAuth.signInWithProvider(fb.GoogleAuthProvider());
    } on fb.FirebaseAuthException catch (e) {
      throw AuthError(_friendly(e));
    }
  }

  static Future<void> logout() async {
    if (isOnline) {
      shownUserId = null;
      await firebaseAuth.signOut();
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_session);
  }
}
