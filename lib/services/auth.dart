// With apiUrl in config.dart, accounts are on the GelloRide server (PostgreSQL).
// Without it, DEMO MODE: accounts live on this phone only.
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/config.dart';
import 'api.dart';
import 'app_lock.dart';
import 'push.dart';

bool get isOnline => apiUrl.isNotEmpty;

enum Role {
  customer('Passenger / Customer'),
  driver('Driver'),
  admin('Admin');

  const Role(this.label);
  final String label;
}

/// Demo mode only. Online drivers sign up in the app; admins use the website.
const demoStaff = {
  Role.driver: (user: 'driver', password: 'driver123', name: 'Demo Driver'),
};

class Session {
  const Session(
    this.role,
    this.name,
    this.id, {
    this.needs = const [],
    this.phone = '',
    this.plate = '',
    this.vehicle = '',
    this.color = '',
    this.photos = const [],
  });
  final Role role;
  final String name;
  final String id;

  /// What the person still has to add: terms, phone, selfie, and for drivers license, orcr, valid_id, vehicle.
  final List<String> needs;
  final String phone;

  /// Drivers only: the motorcycle shown to customers.
  final String plate;
  final String vehicle;
  final String color;

  /// Which pictures are already uploaded (selfie, license, orcr, valid_id).
  final List<String> photos;
}

class AuthError implements Exception {
  const AuthError(this.message);
  final String message;
}

class Auth {
  static const _session = 'session';
  static const _profile = 'profile';

  static String _key(String email) => 'customer:$email';

  static String _hash(String email, String password) =>
      sha256.convert(utf8.encode('$email:$password')).toString();

  static Session _sessionFrom(Map<String, dynamic> u) => Session(
    Role.values.byName(u['role'] as String),
    (u['name'] as String?) ?? '',
    u['id'] as String,
    needs: [for (final n in (u['needs'] as List? ?? const [])) '$n'],
    phone: (u['phone'] as String?) ?? '',
    plate: (u['plate'] as String?) ?? '',
    vehicle: (u['vehicle'] as String?) ?? '',
    color: (u['color'] as String?) ?? '',
    photos: [for (final n in (u['photos'] as List? ?? const [])) '$n'],
  );

  static Future<Session?> current() async {
    final prefs = await SharedPreferences.getInstance();
    if (isOnline) {
      if (await Api.token() == null) return null;
      try {
        final me = await Api.call('GET', '/me') as Map<String, dynamic>;
        // Keep the renewed sign-in, so people who use the app stay signed in.
        final fresh = me['token'];
        if (fresh is String) await Api.setToken(fresh);
        final s = _sessionFrom(me);
        await prefs.setStringList(_profile, [s.role.name, s.name, s.id]);
        return s;
      } on ApiError catch (e) {
        if (e.status == 401) {
          await Api.setToken(null);
          await prefs.remove(_profile);
          return null;
        }
        // No connection: use the last saved copy.
        final saved = prefs.getStringList(_profile);
        if (saved == null || saved.length < 3) return null;
        return Session(Role.values.byName(saved[0]), saved[1], saved[2]);
      }
    }
    final saved = prefs.getStringList(_session);
    if (saved == null || saved.length < 3) return null;
    return Session(Role.values.byName(saved[0]), saved[1], saved[2]);
  }

  static Future<Session> _open(Role role, String name, String id) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_session, [role.name, name, id]);
    return Session(role, name, id);
  }

  /// Calls a sign-in route and keeps the token it returns.
  static Future<void> _online(String path, Map<String, Object?> body) async {
    try {
      final reply = await Api.call('POST', path, body: body) as Map;
      await Api.setToken(reply['token'] as String);
      final s = _sessionFrom(Map<String, dynamic>.from(reply['user'] as Map));
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_profile, [s.role.name, s.name, s.id]);
    } on ApiError catch (e) {
      throw AuthError(e.message);
    }
  }

  static Future<void> login(Role role, String user, String password) async {
    final id = user.trim().toLowerCase();
    if (isOnline) {
      return _online('/auth/login', {
        'email': id,
        'password': password,
        'app': role.name,
      });
    }
    if (role != Role.customer) {
      final staff = demoStaff[role];
      if (staff == null || id != staff.user || password != staff.password) {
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

  /// Creates an account. Customers can use it straight away; drivers must
  /// be approved by an admin first. Always returns false: no email step.
  static Future<bool> register(
    String name,
    String email,
    String password, {
    Role role = Role.customer,
    String phone = '',
    String plate = '',
    String vehicle = '',
    String color = '',
    bool acceptTerms = false,
  }) async {
    final id = email.trim().toLowerCase();
    if (isOnline) {
      await _online(
        role == Role.driver ? '/auth/register-driver' : '/auth/register',
        {
          'name': name.trim(),
          'email': id,
          'password': password,
          'phone': phone.trim(),
          'acceptTerms': acceptTerms,
          if (role == Role.driver) ...{
            'plate': plate.trim(),
            'vehicle': vehicle.trim(),
            'color': color.trim(),
          },
        },
      );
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

  /// Saves the mobile number (used when an account was made without one).
  static Future<void> setPhone(String phone) async {
    try {
      await Api.call('PUT', '/me/phone', body: {'phone': phone.trim()});
    } on ApiError catch (e) {
      throw AuthError(e.message);
    }
  }

  /// Drivers: plate, motorcycle model and color.
  static Future<void> setVehicle(
    String plate,
    String vehicle,
    String color,
  ) async {
    try {
      await Api.call(
        'PUT',
        '/me/vehicle',
        body: {
          'plate': plate.trim(),
          'vehicle': vehicle.trim(),
          'color': color.trim(),
        },
      );
    } on ApiError catch (e) {
      throw AuthError(e.message);
    }
  }

  /// For accounts made before the Terms existed, or with Google.
  static Future<void> acceptTerms() async {
    try {
      await Api.call('PUT', '/me/terms', body: {'accept': true});
    } on ApiError catch (e) {
      throw AuthError(e.message);
    }
  }

  /// Uploads a selfie or a driver's license picture (kind: selfie | license | orcr | valid_id).
  static Future<void> uploadPhoto(String kind, List<int> bytes) async {
    try {
      await Api.call(
        'PUT',
        '/me/photo/$kind',
        body: {'image': base64Encode(bytes)},
        timeout: const Duration(seconds: 60),
      );
    } on ApiError catch (e) {
      throw AuthError(e.message);
    }
  }

  /// Signs in with a Google account. The server checks the Google token.
  static Future<void> google({Role role = Role.customer}) async {
    if (!isOnline) {
      throw const AuthError(
        'Google sign-in needs the server to be connected first.',
      );
    }
    if (googleServerClientId.isEmpty) {
      throw const AuthError('Google sign-in is not set up yet.');
    }
    final google = GoogleSignIn(
      scopes: const ['email'],
      serverClientId: googleServerClientId,
    );
    final String? idToken;
    try {
      await google.signOut(); // always lets the person pick an account
      final account = await google.signIn();
      if (account == null) throw const AuthError('Sign-in was cancelled.');
      idToken = (await account.authentication).idToken;
    } on AuthError {
      rethrow;
    } catch (_) {
      throw const AuthError('Google sign-in failed. Please try again.');
    }
    if (idToken == null) {
      throw const AuthError('Google did not give a sign-in token.');
    }
    await _online('/auth/google', {'idToken': idToken, 'app': role.name});
  }

  /// Asks the GelloRide admin for a temporary password.
  static Future<void> forgot(String email) async {
    try {
      await Api.call('POST', '/auth/forgot', body: {'email': email.trim()});
    } on ApiError catch (e) {
      throw AuthError(e.message);
    }
  }

  /// Replaces a temporary password with the person's own.
  static Future<void> choosePassword(String password) async {
    try {
      final me = await Api.call(
        'PUT',
        '/me/password',
        body: {'password': password},
      ) as Map;
      await Api.setToken(me['token'] as String);
    } on ApiError catch (e) {
      throw AuthError(e.message);
    }
  }

  static Future<void> logout() async {
    // The next person to sign in must use a password, not this fingerprint.
    await AppLock.turnOff();
    final prefs = await SharedPreferences.getInstance();
    if (isOnline) {
      await Push.stop();
      await Api.setToken(null);
      await prefs.remove(_profile);
      try {
        await GoogleSignIn().signOut();
      } catch (_) {}
      return;
    }
    await prefs.remove(_session);
  }
}
