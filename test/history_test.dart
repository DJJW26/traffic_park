import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:traffic_park/client.dart';
import 'package:traffic_park/pages/history.dart';

Json _entry(int hour, {bool cancelled = false}) {
  final start = DateTime.utc(2030, 5, 1, hour);
  return {
    'id': '$hour',
    'reference': 'PS-$hour',
    'space': hour,
    'start': start.toIso8601String(),
    'end': start.add(const Duration(hours: 1)).toIso8601String(),
    'cancelled_at': cancelled ? '2030-04-30T08:00:00Z' : null,
    'total_cents': 250,
  };
}

class _Client extends ParkClient {
  var now = '2030-05-01T10:00:00Z';
  var offline = false;
  var reads = 0;
  final cancellations = <String>[];
  final bookings = [
    _entry(23),
    _entry(12, cancelled: true),
    _entry(11),
    _entry(10),
    _entry(9),
  ];

  @override
  Future<Json> lot() async => {'server_time': now};

  @override
  Future<List<Json>> history() async {
    reads++;
    if (offline) throw const ApiError('offline');
    return bookings;
  }

  @override
  Future<Json> cancel(String id) async {
    cancellations.add(id);
    final index = bookings.indexWhere((b) => b['id'] == id);
    return bookings[index] = {...bookings[index], 'cancelled_at': now};
  }
}

Future<void> _open(WidgetTester tester, _Client client) async {
  addTearDown(client.dispose);
  await tester.pumpWidget(MaterialApp(home: HistoryPage(client: client)));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String label) async {
  final button = find.text(label).first;
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('uses server time, sorts upcoming slots and groups by status', (
    tester,
  ) async {
    await _open(tester, _Client());
    expect(find.text('Last updated 2030-05-01 10:00 UTC'), findsOneWidget);
    expect(find.text('Until 2030-05-02 00:00 UTC'), findsOneWidget);
    expect(find.text(r'Booking total $2.50'), findsNWidgets(2));
    expect(
      tester.getTopLeft(find.text('PS-11')).dy,
      lessThan(tester.getTopLeft(find.text('PS-23')).dy),
    );
    for (final tab in {'Current': 10, 'Past': 9, 'Cancelled': 12}.entries) {
      await _tap(tester, tab.key);
      expect(find.text('PS-${tab.value}'), findsOneWidget);
      expect(find.text('Cancel booking'), findsNothing);
    }
  });

  testWidgets('cancels only on confirmation and reloads history', (
    tester,
  ) async {
    final client = _Client();
    await _open(tester, client);
    await _tap(tester, 'Cancel booking');
    await _tap(tester, 'Keep booking');
    expect(client.cancellations, isEmpty);
    await _tap(tester, 'Cancel booking');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(client.reads, 1);
    await _tap(tester, 'Confirm cancellation');
    expect(client.cancellations, ['11']);
    expect(client.reads, 2);
    expect(find.text('PS-11'), findsOneWidget);
    expect(find.text('Cancel booking'), findsNothing);
    await _tap(tester, 'Upcoming');
    expect(find.text('PS-11'), findsNothing);
  });

  testWidgets('retry and resume reload data after losing connectivity', (
    tester,
  ) async {
    final client = _Client()..offline = true;
    await _open(tester, client);
    expect(find.text(const ApiError('offline').message), findsOneWidget);
    client.offline = false;
    await _tap(tester, 'Retry');
    expect(find.text('PS-11'), findsOneWidget);
    client.now = '2030-05-02T00:00:00Z';
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('No upcoming bookings.'), findsOneWidget);
  });
}
