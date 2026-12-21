import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:traffic_park/client.dart';

class _Store extends DeviceStore {
  final values = <String, String?>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String? value) async => values[key] = value;
}

void main() {
  test(
    'slow sign-out cannot restore an old account or erase a new one',
    () async {
      final store = _Store();
      final logout = Completer<http.Response>();
      final started = Completer<void>();
      final transport = MockClient((request) async {
        if (request.url.path == '/auth/logout') {
          expect(request.headers['authorization'], 'Bearer a-session');
          started.complete();
          return logout.future;
        }
        final name = jsonDecode(request.body)['username'];
        return http.Response(
          jsonEncode({
            'token': '$name-session',
            'user': {'id': name, 'username': name},
          }),
          200,
        );
      });
      final client = ParkClient(store: store, transport: transport);
      addTearDown(client.dispose);
      await client.signIn('a', 'local-password', register: false);
      final signingOut = client.signOut();
      await started.future;
      expect(store.values.values.single, isNull);
      expect(client.username, isNull);
      await client.signOut();
      await client.signIn('b', 'local-password', register: false);
      logout.complete(http.Response('{"detail":"unauthorized"}', 401));
      await expectLater(signingOut, throwsA(isA<ApiError>()));
      expect(client.username, 'b');
      expect(store.values.values.single, 'b-session');
    },
  );

  test(
    'a pending booking survives lookup failure and stays private across accounts',
    () async {
      final store = _Store();
      final transport = MockClient((request) async {
        if (request.url.path == '/auth/login') {
          final name = jsonDecode(request.body)['username'];
          return http.Response(
            jsonEncode({
              'token': name,
              'user': {'id': name, 'username': name},
            }),
            200,
          );
        }
        if (request.url.path == '/auth/logout') return http.Response('', 204);
        if (request.url.path.startsWith('/reservations/by-key/')) {
          return http.Response('{"detail":"too_many_attempts"}', 429);
        }
        throw http.ClientException('Offline');
      });
      final client = ParkClient(store: store, transport: transport);
      addTearDown(client.dispose);
      await client.signIn('driver1', 'local-password', register: false);
      await expectLater(
        client.reserve({
          'start': '2030-12-01T09:00:00Z',
          'space': 2,
          'hours': 2,
          'rate_version': 1,
        }),
        throwsA(isA<ApiError>()),
      );
      final pending = await client.pending();
      expect(pending, isNotNull);
      await expectLater(
        client.recover(),
        throwsA(
          isA<ApiError>().having((e) => e.code, 'code', 'too_many_attempts'),
        ),
      );
      expect(await client.pending(), pending);
      await client.signOut();
      await client.signIn('driver2', 'local-password', register: false);
      expect(await client.pending(), isNull);
      await client.signOut();
      await client.signIn('driver1', 'local-password', register: false);
      expect(await client.pending(), pending);
    },
  );
}
