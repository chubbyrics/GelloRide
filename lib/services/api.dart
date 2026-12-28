import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/config.dart';
import 'safety.dart' show appVersion;

/// A problem talking to the GelloRide server. [offline] means no connection.
class ApiError implements Exception {
  const ApiError(this.message, {this.status, this.offline = false});
  final String message;
  final int? status;
  final bool offline;

  @override
  String toString() => message;
}

/// Talks to the GelloRide server (the api/ folder) with the saved sign-in token.
class Api {
  static const _tokenKey = 'api_token';
  static String? _token;
  static bool _loaded = false;

  static Future<String?> token() async {
    if (!_loaded) {
      final prefs = await SharedPreferences.getInstance();
      _token = prefs.getString(_tokenKey);
      _loaded = true;
    }
    return _token;
  }

  static Future<void> setToken(String? value) async {
    final prefs = await SharedPreferences.getInstance();
    _token = value;
    _loaded = true;
    if (value == null) {
      await prefs.remove(_tokenKey);
    } else {
      await prefs.setString(_tokenKey, value);
    }
  }

  /// Sign-in header for pictures that the server only shows to the right people.
  static Future<Map<String, String>> authHeaders() async {
    final saved = await token();
    return {if (saved != null) 'authorization': 'Bearer $saved'};
  }

  /// Returns the decoded JSON reply. Throws [ApiError].
  static Future<dynamic> call(
    String method,
    String path, {
    Object? body,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final headers = <String, String>{
      'content-type': 'application/json',
      'accept': 'application/json',
      'x-app-version': appVersion,
    };
    final saved = await token();
    if (saved != null) headers['authorization'] = 'Bearer $saved';
    final uri = Uri.parse('$apiUrl$path');
    final encoded = body == null ? null : jsonEncode(body);
    final Future<http.Response> request = switch (method) {
      'GET' => http.get(uri, headers: headers),
      'POST' => http.post(uri, headers: headers, body: encoded),
      'PUT' => http.put(uri, headers: headers, body: encoded),
      'PATCH' => http.patch(uri, headers: headers, body: encoded),
      'DELETE' => http.delete(uri, headers: headers, body: encoded),
      _ => throw ArgumentError('Unknown method $method'),
    };
    final http.Response res;
    try {
      res = await request.timeout(timeout);
    } catch (_) {
      throw const ApiError(
        'No internet connection. Please try again.',
        offline: true,
      );
    }
    dynamic data;
    if (res.body.isNotEmpty) {
      try {
        data = jsonDecode(res.body);
      } catch (_) {}
    }
    if (res.statusCode >= 400) {
      var message = 'Something went wrong (${res.statusCode}).';
      if (data is Map && data['message'] != null) {
        final m = data['message'];
        message = m is List ? m.join(' ') : '$m';
      }
      throw ApiError(message, status: res.statusCode);
    }
    return data;
  }
}
