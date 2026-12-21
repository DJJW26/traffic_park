import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:traffic_park/client.dart';
import 'package:traffic_park/pages/reserve.dart';

class _Lot extends ParkClient {
  static const now = '2030-05-01T08:10:00Z';
  final windows = <(DateTime, int)>[];
  final submitted = <Json>[];
  bool loseSpaceSeven = false;
  bool cancelledOnRetry = false;

  @override
  Future<Json> lot() async => {
    'id': 'demo',
    'name': 'Park Smart',
    'timezone': 'UTC',
    'server_time': now,
    'open_hour': 0,
    'close_hour': 24,
    'currency': 'USD',
    'hourly_cents': 250,
    'rate_version': 4,
    'paused': false,
  };

  @override
  Future<Json> availability(DateTime start, int hours) async {
    windows.add((start, hours));
    return {
      'server_time': now,
      'paused': false,
      'spaces': [
        {'number': 7, 'status': submitted.isEmpty ? 'available' : 'reserved'},
        {'number': 8, 'status': 'available'},
        {'number': 9, 'status': 'closed'},
      ],
    };
  }

  @override
  Future<Json> quote(int space, DateTime start, int hours) async => {
    'space': space,
    'start': start.toIso8601String(),
    'end': start.add(Duration(hours: hours)).toIso8601String(),
    'hours': hours,
    'currency': 'USD',
    'hourly_cents': 250,
    'total_cents': 250 * hours,
    'rate_version': 4,
  };

  @override
  Future<Json> reserve(Json quote) async {
    submitted.add(quote);
    if (cancelledOnRetry && submitted.length == 1) {
      throw const ApiError('unknown_result');
    }
    if (loseSpaceSeven && quote['space'] == 7) {
      throw const ApiError('space_taken');
    }
    return {
      ...quote,
      'id': '1f4cea0e-3572-4df2-b0d2-4875717fd367',
      'request_key': '3df5d719-8b98-4e2b-8c5a-7ba7fcdd9895',
      'reference': 'PS-1F4CEA0E3572',
      'cancelled_at': cancelledOnRetry ? now : null,
    };
  }
}

Future<void> _tap(WidgetTester tester, String key) async {
  final button = find.byKey(Key(key));
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Future<void> _open(WidgetTester tester, _Lot client) async {
  addTearDown(client.dispose);
  await tester.pumpWidget(MaterialApp(home: ReservePage(client: client)));
  await tester.pumpAndSettle();
  expect(find.text('Space 7\nAvailable'), findsOneWidget);
}

void main() {
  testWidgets('a cancelled retry never shows a valid pass', (tester) async {
    await _open(tester, _Lot()..cancelledOnRetry = true);
    await _tap(tester, 'reserve-space-7');
    await _tap(tester, 'reserve-confirm');
    expect(find.text('Retry'), findsOneWidget);
    await _tap(tester, 'reserve-confirm');
    expect(find.text('Booking cancelled'), findsOneWidget);
    expect(find.text('Reservation confirmed'), findsNothing);
    expect(find.textContaining('pay on arrival'), findsNothing);
  });
  testWidgets('a quote is submitted only after driver confirmation', (
    tester,
  ) async {
    final client = _Lot();
    await _open(tester, client);
    await _tap(tester, 'reserve-space-7');
    expect(find.text('Space 7'), findsOneWidget);
    expect(client.submitted, isEmpty);

    await _tap(tester, 'reserve-confirm');
    expect(client.submitted.single['space'], 7);
    expect(client.submitted.single['rate_version'], 4);
    expect(find.text('Reservation confirmed'), findsOneWidget);
    expect(find.text('PS-1F4CEA0E3572'), findsOneWidget);
    expect(find.text('Space 7'), findsOneWidget);
  });

  testWidgets(
    'a conflict refreshes availability and preserves the time window',
    (tester) async {
      final client = _Lot()..loseSpaceSeven = true;
      await _open(tester, client);
      await _tap(tester, 'reserve-duration');
      await tester.tap(find.text('2 hours').last);
      await tester.pumpAndSettle();
      expect(client.windows.last.$2, 2);
      final original = client.windows.last;
      final loads = client.windows.length;
      await _tap(tester, 'reserve-space-7');
      await _tap(tester, 'reserve-confirm');
      expect(find.text('Reservation confirmed'), findsNothing);
      expect(client.windows.length, greaterThan(loads));
      expect(client.windows.last, original);
      final taken = find.byKey(const Key('reserve-space-7'));
      expect(tester.widget<FilledButton>(taken).onPressed, isNull);

      await _tap(tester, 'reserve-space-8');
      await _tap(tester, 'reserve-confirm');
      expect(client.submitted.last['space'], 8);
      expect(client.submitted.last['start'], client.submitted.first['start']);
      expect(client.submitted.last['hours'], client.submitted.first['hours']);
      expect(find.text('Reservation confirmed'), findsOneWidget);
    },
  );
}
