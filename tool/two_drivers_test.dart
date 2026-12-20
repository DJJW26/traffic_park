// Run only against a disposable local test API, never a live lot.
import 'package:flutter_test/flutter_test.dart';
import 'package:traffic_park/client.dart';
import 'package:uuid/uuid.dart';

class MemoryStore extends DeviceStore {
  final _values = <String, String?>{};

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String? value) async => _values[key] = value;
}

void main() {
  test('two local drivers compete, retry, cancel and rebook', () async {
    ParkClient phone(DeviceStore store) {
      final client = ParkClient(
        endpoint: 'http://127.0.0.1:9876',
        store: store,
      );
      addTearDown(client.dispose);
      return client;
    }

    final devices = [MemoryStore(), MemoryStore()];
    final clients = devices.map(phone).toList();
    final password = const Uuid().v4();
    for (final client in clients) {
      await client.signIn(
        const Uuid().v4().replaceAll('-', ''),
        password,
        register: true,
      );
      // Both accounts are created for this test. Release reservations even
      // if a later assertion fails or a successful response is lost.
      addTearDown(() async {
        if (client.username != null) {
          for (final record in await client.history()) {
            if (record['cancelled_at'] == null) {
              await client.cancel(record['id']);
            }
          }
          await client.signOut();
        }
      });
    }

    final lot = await clients.first.lot();
    final now = DateTime.parse(lot['server_time']).toUtc();
    final start = DateTime.utc(now.year, now.month, now.day + 1, 10);
    Future<List<int>> available(ParkClient client) async {
      final response = await client.availability(start, 2);
      return [
        for (final row in response['spaces'] as List)
          if (row['status'] == 'available') row['number'] as int,
      ];
    }

    final initial = await available(clients.first);
    expect(initial, isNotEmpty, reason: 'The test interval needs a free space');
    final space = initial.first;
    final quotes = await Future.wait(
      clients.map((c) => c.quote(space, start, 2)),
    );
    final results = await Future.wait(
      List.generate(2, (i) async {
        try {
          return await clients[i].reserve(quotes[i]);
        } on ApiError catch (error) {
          expect(error.code, 'space_taken');
          return null;
        }
      }),
    );
    final saved = results.whereType<Json>().single;
    final id = saved['id'] as String;
    final winner = results.indexOf(saved);
    final owner = clients[winner];
    final other = clients[1 - winner];
    expect(saved['space'], space);
    expect(saved['total_cents'], 2 * lot['hourly_cents']);
    expect(await available(other), unorderedEquals(initial.skip(1)));
    expect(await owner.reserve(quotes[winner]), saved);
    expect(await owner.history(), [saved]);
    expect(await other.history(), isEmpty);
    await expectLater(
      other.cancel(id),
      throwsA(
        isA<ApiError>().having((e) => e.code, 'code', 'booking_not_found'),
      ),
    );

    final cancelled = await owner.cancel(id);
    expect(cancelled['cancelled_at'], isNotNull);
    expect(await owner.cancel(id), cancelled);
    // An old confirmation retry must never recreate the cancelled reservation.
    expect(await owner.reserve(quotes[winner]), cancelled);
    expect(await available(other), unorderedEquals(initial));

    final username = owner.username!;
    final restored = phone(devices[winner]);
    await restored.restore();
    expect(restored.username, username);
    expect(await restored.history(), [cancelled]);
    await owner.signOut();
    final reopened = phone(devices[winner]);
    await reopened.restore();
    expect(reopened.username, isNull);
    await reopened.signIn(username, password, register: false);
    expect(await reopened.history(), [cancelled]);
    await reopened.signOut();

    final replacement = await other.reserve(await other.quote(space, start, 2));
    expect(replacement['id'], isNot(id));
    expect(replacement['space'], space);
    expect(await other.history(), [replacement]);
    await other.cancel(replacement['id']);
    expect(await available(other), unorderedEquals(initial));
  });
}
