import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

typedef Json = Map<String, dynamic>;

class ApiError implements Exception {
  const ApiError(this.code);
  final String code;

  String get message => switch (code) {
    'invalid_credentials' => 'Check your username and password.',
    'invalid_input' => 'Check your details and try again.',
    'unauthorized' => 'Session expired. Sign in again.',
    'username_taken' => 'This username is already in use.',
    'too_many_attempts' => 'Too many attempts. Try again in a minute.',
    'space_taken' ||
    'space_closed' => 'This space is no longer available. Choose another.',
    'lot_paused' => 'The lot has paused new reservations.',
    'price_changed' =>
      'The rate changed. Review the new total before confirming.',
    'invalid_time' || 'outside_hours' => 'Choose a new time within lot hours.',
    'too_late' => 'This reservation has already started.',
    'unknown_result' =>
      'Confirmation uncertain. Check your reservation before booking again.',
    'storage' => 'Secure device storage is unavailable. Try again.',
    'configuration' =>
      'Use HTTPS for the lot server or a local debug connection.',
    _ => 'Cannot reach the lot server. Check your connection and retry.',
  };

  @override
  String toString() => message;
}

class DeviceStore {
  const DeviceStore();
  static const _storage = FlutterSecureStorage();

  Future<String?> read(String key) async {
    try {
      return await _storage.read(key: key);
    } catch (_) {
      throw const ApiError('storage');
    }
  }

  Future<void> write(String key, String? value) async {
    try {
      await _storage.write(key: key, value: value);
    } catch (_) {
      throw const ApiError('storage');
    }
  }
}

class ParkClient extends ChangeNotifier {
  ParkClient({
    this.endpoint = const String.fromEnvironment(
      'PARK_API',
      defaultValue: 'http://10.0.2.2:8787',
    ),
    this.store = const DeviceStore(),
    http.Client? transport,
  }) : _http = transport ?? http.Client();

  final String endpoint;
  final DeviceStore store;
  final http.Client _http;
  String? _token;
  Json? _user;
  String? get username => _user?['username'];
  String get _sessionKey =>
      'park.${base64Url.encode(utf8.encode(endpoint))}.session';

  Future<dynamic> _request(
    String path, {
    Json? data,
    Map<String, String>? query,
  }) async {
    final uri = Uri.parse('$endpoint$path').replace(queryParameters: query);
    if (uri.scheme != 'https' &&
        !(kDebugMode &&
            uri.scheme == 'http' &&
            const ['localhost', '127.0.0.1', '10.0.2.2'].contains(uri.host))) {
      throw const ApiError('configuration');
    }
    final token = _token;
    final request = http.Request(data == null ? 'GET' : 'POST', uri)
      ..followRedirects = false;
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    if (data != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(data);
    }
    try {
      final response = await _http
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 10));
      if (response.statusCode == 204) return null;
      if (response.statusCode >= 500) throw const ApiError('offline');
      final payload = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        if (response.statusCode == 401 && token != null && token == _token) {
          await _forget();
        }
        throw ApiError(
          payload is Json && payload['detail'] is String
              ? payload['detail']
              : 'offline',
        );
      }
      return payload;
    } on ApiError {
      rethrow;
    } on Exception {
      throw const ApiError('offline');
    }
  }

  Future<void> restore() async {
    _token = await store.read(_sessionKey);
    if (_token == null) return;
    try {
      _user = await _request('/auth/me') as Json;
      notifyListeners();
    } on ApiError catch (e) {
      if (e.code != 'unauthorized') rethrow;
    }
  }

  Future<void> signIn(
    String username,
    String password, {
    required bool register,
  }) async {
    final result = await _request(
      register ? '/auth/register' : '/auth/login',
      data: {'username': username.trim(), 'password': password},
    );
    await store.write(_sessionKey, result['token']);
    _token = result['token'];
    _user = result['user'];
    notifyListeners();
  }

  Future<void> _forget() async {
    _user = null;
    _token = null;
    notifyListeners();
    await store.write(_sessionKey, null);
  }

  Future<void> signOut() async {
    try {
      await _request('/auth/logout', data: {});
    } finally {
      await _forget();
    }
  }

  Future<Json> lot() async => await _request('/lot') as Json;

  Future<Json> availability(DateTime start, int hours) async =>
      await _request(
            '/availability',
            query: {
              'start': start.toUtc().toIso8601String(),
              'hours': '$hours',
            },
          )
          as Json;

  Future<Json> quote(int space, DateTime start, int hours) async =>
      await _request(
            '/quote',
            data: {
              'space': space,
              'start': start.toUtc().toIso8601String(),
              'hours': hours,
            },
          )
          as Json;

  final _keys = Expando<String>();

  Future<Json> reserve(Json quote) async {
    final body = <String, dynamic>{
      for (final field in ['space', 'start', 'hours', 'rate_version'])
        field: quote[field],
      'request_key': _keys[quote] ??= const Uuid().v4(),
    };
    try {
      return await _request('/reservations', data: body) as Json;
    } on ApiError catch (e) {
      if (e.code == 'offline') throw const ApiError('unknown_result');
      rethrow;
    }
  }

  @override
  void dispose() {
    _http.close();
    super.dispose();
  }
}
