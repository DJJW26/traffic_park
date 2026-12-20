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
  test('two drivers compete for one interval on the local API', () async {
    const endpoint = 'http://127.0.0.1:9876';
    ParkClient phone(DeviceStore store) =>
        ParkClient(endpoint: endpoint, store: store);
    final devices = [MemoryStore(), MemoryStore()];
    final clients = devices.map(phone).toList();
    for (final client in clients) {
      await client.signIn(
        const Uuid().v4().substring(0, 16),
        const Uuid().v4(),
        register: true,
      );
    }
    final now = DateTime.parse(
      (await clients.first.lot())['server_time'],
    ).toUtc();
    final start = DateTime.utc(now.year, now.month, now.day + 1, 10);
    final quotes = await Future.wait(clients.map((c) => c.quote(7, start, 2)));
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
    expect(results.whereType<Json>(), hasLength(1));
    final winner = results.indexWhere((r) => r != null);
    final loser = clients[1 - winner];
    final spaces = (await loser.availability(start, 2))['spaces'] as List;
    expect(spaces.where((s) => s['status'] == 'available'), hasLength(19));
    expect(results[winner]!['total_cents'], 200);
    final restored = phone(devices[winner]);
    await restored.restore();
    expect(restored.username, clients[winner].username);
    await restored.signOut();
    for (final client in [...clients, restored]) {
      client.dispose();
    }
  });
}
