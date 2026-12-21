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
    'forbidden' => 'This account is not assigned to manage the lot.',
    'invalid_transition' =>
      'The visit status changed. Refresh the roster before continuing.',
    'space_occupied' =>
      'Another vehicle is still checked in. Verify departure first.',
    'space_not_found' => 'This space is not in service. Refresh the lot.',
    'closure_not_found' =>
      'This closure has ended or the space has already reopened.',
    'closure_conflict' =>
      'A booking or closure overlaps this time. Check the roster.',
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
    'pending_booking' =>
      'Return home and check the previous confirmation first.',
    'booking_not_found' =>
      'This booking could not be found. Check My bookings.',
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
    String? revoking,
    Map<String, String>? query,
  }) async {
    final uri = Uri.parse('$endpoint$path').replace(queryParameters: query);
    if (uri.scheme != 'https' &&
        !(kDebugMode &&
            uri.scheme == 'http' &&
            const ['localhost', '127.0.0.1', '10.0.2.2'].contains(uri.host))) {
      throw const ApiError('configuration');
    }
    final token = revoking ?? _token;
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
    try {
      await store.write(_sessionKey, null);
    } finally {
      notifyListeners();
    }
  }

  Future<void> signOut() async {
    final previous = _token;
    if (previous == null) return;
    // Forget locally even if revocation on the lot network times out.
    await _forget();
    await _request('/auth/logout', data: {}, revoking: previous);
  }

  bool get isStaff => _user?['role'] == 'staff';

  Future<Json> roster() async => await _request('/staff/roster') as Json;

  Future<List<Json>> audit() async =>
      (await _request('/staff/audit') as List).cast<Json>();

  Future<void> visit(String id, String event) async {
    await _request('/staff/visits/$id', data: {'event': event});
  }

  Future<void> closeSpace(
    int space,
    DateTime? start,
    DateTime end,
    String reason,
  ) async {
    await _request(
      '/staff/closures',
      data: {
        'space': space,
        if (start != null) 'start': start.toUtc().toIso8601String(),
        'end': end.toUtc().toIso8601String(),
        'reason': reason.trim(),
      },
    );
  }

  Future<void> reopen(String id, String reason) async {
    await _request(
      '/staff/closures/$id/reopen',
      data: {'reason': reason.trim()},
    );
  }

  Future<void> setPaused(bool paused, String reason) async {
    await _request(
      '/staff/pause',
      data: {'paused': paused, 'reason': reason.trim()},
    );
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

  Future<List<Json>> history() async =>
      (await _request('/reservations') as List).cast<Json>();

  Future<Json> cancel(String id) async =>
      await _request('/reservations/$id/cancel', data: {}) as Json;

  // Keep one unfinished confirmation per server and driver. An app restart
  // must not turn an uncertain submission into a new request.
  String get _pendingKey {
    if (_user == null) throw const ApiError('unauthorized');
    return '$_sessionKey.pending.${_user!['id']}';
  }

  Future<Json?> pending() async {
    final encoded = await store.read(_pendingKey);
    return encoded == null ? null : jsonDecode(encoded) as Json;
  }

  final _keys = Expando<String>();
  bool _confirming = false;

  Future<Json> reserve(Json quote) => _submit(quote);
  Future<Json> recover() => _submit(null);

  Future<Json> _submit(Json? quote) async {
    if (_confirming) throw const ApiError('unknown_result');
    _confirming = true;
    try {
      final key = _pendingKey;
      final previous = await pending();
      if (quote == null && previous == null) {
        throw const ApiError('booking_not_found');
      }
      if (quote != null &&
          previous != null &&
          _keys[quote] != previous['request_key']) {
        throw const ApiError('pending_booking');
      }
      final body =
          previous ??
          <String, dynamic>{
            for (final field in ['space', 'start', 'hours', 'rate_version'])
              field: quote![field],
            'request_key': _keys[quote!] ??= const Uuid().v4(),
          };
      if (previous == null) await store.write(key, jsonEncode(body));
      if (_pendingKey != key) throw const ApiError('unauthorized');

      Json? result;
      try {
        if (previous != null) {
          try {
            result =
                await _request('/reservations/by-key/${body['request_key']}')
                    as Json;
          } on ApiError catch (error) {
            if (error.code != 'booking_not_found') rethrow;
          }
        }
        // A concurrent original request may still be in flight after a 404.
        // The same key serializes both requests at the database.
        if (_pendingKey != key) throw const ApiError('unauthorized');
        result ??= await _request('/reservations', data: body) as Json;
      } on ApiError catch (error) {
        // Only a definitive refusal of the reservation releases this key.
        const rejected = {
          'space_taken',
          'space_closed',
          'space_not_found',
          'lot_paused',
          'invalid_time',
          'outside_hours',
          'invalid_input',
          'price_changed',
        };
        if (rejected.contains(error.code)) {
          await store.write(key, null);
        } else if (error.code != 'unauthorized' &&
            error.code != 'too_many_attempts') {
          throw const ApiError('unknown_result');
        }
        rethrow;
      }
      await store.write(key, null);
      return result;
    } finally {
      _confirming = false;
    }
  }

  @override
  void dispose() {
    _http.close();
    super.dispose();
  }
}
