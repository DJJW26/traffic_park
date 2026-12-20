import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:traffic_park/client.dart';
import 'package:traffic_park/pages/driver_home.dart';
import 'package:traffic_park/pages/staff.dart';

Json _booking(int space, int hour, String status) {
  final start = DateTime.utc(2030, 5, 1, hour);
  return {
    'id': 'b$space',
    'reference': const {7: 'PS-LOTA', 8: 'PS-LOTB', 9: 'PS-LOTC'}[space],
    'space': space,
    'start': start.toIso8601String(),
    'end': start.add(const Duration(hours: 1)).toIso8601String(),
    'total_cents': 250,
    'status': status,
  };
}

class _Client extends ParkClient {
  static const now = '2030-05-01T10:30:00Z';
  bool staff = true;
  bool paused = false;
  int reads = 0;
  ApiError? rosterError;
  final bookings = <Json>[];
  final closures = <Json>[];
  final events = <String>[];

  @override
  bool get isStaff => staff;

  @override
  String get username => staff ? 'attendant' : 'driver';

  @override
  Future<Json?> pending() async => null;

  @override
  Future<List<Json>> history() async => [];

  @override
  Future<Json> lot() async => {
    'name': 'Test lot',
    'server_time': now,
    'open_hour': 0,
    'close_hour': 24,
    'hourly_cents': 250,
    'paused': paused,
  };

  @override
  Future<Json> roster() async {
    reads++;
    if (rosterError case final error?) throw error;
    return {
      'server_time': now,
      'paused': paused,
      'spaces': [7, 8, 9],
      'bookings': List.of(bookings),
      'closures': List.of(closures),
    };
  }

  @override
  Future<void> visit(String id, String event) async {
    events.add('$id $event');
    final index = bookings.indexWhere((b) => b['id'] == id);
    bookings[index] = {
      ...bookings[index],
      'status': switch (event) {
        'check_in' => 'present',
        'check_out' => 'departed',
        'no_show' => 'no_show',
        _ => throw StateError(event),
      },
    };
  }

  @override
  Future<void> setPaused(bool paused, String reason) async {
    events.add('$paused $reason');
    this.paused = paused;
  }

  @override
  Future<void> closeSpace(
    int space,
    DateTime? start,
    DateTime end,
    String reason,
  ) async {
    events.add('close $space $reason');
    closures.add({
      'id': 'c1',
      'space': space,
      'start': start?.toIso8601String() ?? now,
      'end': end.toIso8601String(),
      'reason': reason,
    });
  }

  @override
  Future<void> reopen(String id, String reason) async {
    events.add('reopen $id $reason');
    closures.removeWhere((item) => item['id'] == id);
  }

  @override
  Future<List<Json>> audit() async => [
    {
      'actor': username,
      'action': 'check_in',
      'at': now,
      'space': 7,
      'reference': 'PS-ARRIVED',
      'reason': null,
    },
  ];
}

Future<void> _open(WidgetTester tester, _Client client) async {
  addTearDown(client.dispose);
  await tester.pumpWidget(MaterialApp(home: StaffPage(client: client)));
  await tester.pumpAndSettle();
}

Finder _control(String name) => find.byKey(Key('staff-$name'));

Future<void> _tap(WidgetTester tester, String name) async {
  final button = _control(name);
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Future<void> _reason(WidgetTester tester, String reason) async {
  await tester.enterText(_control('reason'), reason);
  await tester.pumpAndSettle();
  await _tap(tester, 'confirm');
}

void main() {
  testWidgets('only staff can open the roster from the driver home', (
    tester,
  ) async {
    final client = _Client()..staff = false;
    addTearDown(client.dispose);
    await tester.pumpWidget(MaterialApp(home: DriverHome(client: client)));
    await tester.pumpAndSettle();
    final staff = find.byKey(const Key('staff'));
    expect(staff, findsNothing);
    expect(client.reads, 0);

    client.staff = true;
    await tester.pumpWidget(MaterialApp(home: DriverHome(client: client)));
    await tester.pumpAndSettle();
    await tester.ensureVisible(staff);
    await tester.tap(staff);
    await tester.pumpAndSettle();
    expect(find.byType(StaffPage), findsOneWidget);
    expect(client.reads, 1);
  });

  testWidgets(
    'today includes unresolved overstays and filters by reference and space',
    (tester) async {
      final client = _Client();
      client.bookings.addAll([
        _booking(7, -2, 'overdue'),
        _booking(8, 10, 'due'),
        _booking(9, 32, 'upcoming'),
      ]);
      await _open(tester, client);
      expect(find.text('PS-LOTA'), findsOneWidget);
      expect(find.text('PS-LOTB'), findsOneWidget);
      expect(find.text('PS-LOTC'), findsNothing);
      await _tap(tester, 'all-days');
      expect(find.text('PS-LOTC'), findsOneWidget);
      expect(_control('check_in-b9'), findsNothing);
      expect(_control('no_show-b9'), findsNothing);
      await tester.enterText(_control('filter'), 'ps-lotb');
      await tester.pumpAndSettle();
      expect(find.text('PS-LOTB'), findsOneWidget);
      expect(find.text('PS-LOTA'), findsNothing);
      await tester.enterText(_control('filter'), '7');
      await tester.pumpAndSettle();
      expect(find.text('PS-LOTA'), findsOneWidget);
      expect(find.text('PS-LOTB'), findsNothing);
    },
  );

  testWidgets(
    'visit actions require confirmation and follow the refreshed status',
    (tester) async {
      final client = _Client();
      client.bookings.add(_booking(7, 10, 'due'));
      await _open(tester, client);
      expect(_control('check_out-b7'), findsNothing);
      await _tap(tester, 'check_in-b7');
      expect(client.events, isEmpty);
      await _tap(tester, 'confirm');
      expect(client.events, ['b7 check_in']);
      expect(_control('check_in-b7'), findsNothing);
      expect(_control('no_show-b7'), findsNothing);
      await _tap(tester, 'check_out-b7');
      await _tap(tester, 'confirm');
      expect(client.events, ['b7 check_in', 'b7 check_out']);
      expect(_control('check_out-b7'), findsNothing);
    },
  );

  testWidgets(
    'refresh replaces stale controls and allows a missed visit to be marked',
    (tester) async {
      final client = _Client();
      client.bookings.add(_booking(7, 9, 'overdue'));
      await _open(tester, client);
      expect(find.text('Overdue'), findsOneWidget);
      expect(_control('check_out-b7'), findsOneWidget);
      expect(_control('no_show-b7'), findsNothing);
      client.bookings[0] = _booking(8, 9, 'missed');
      await _tap(tester, 'refresh');
      expect(client.reads, 2);
      expect(_control('check_out-b7'), findsNothing);
      expect(_control('check_in-b8'), findsNothing);
      await _tap(tester, 'no_show-b8');
      await _tap(tester, 'confirm');
      expect(client.events, ['b8 no_show']);
      expect(_control('no_show-b8'), findsNothing);
    },
  );

  testWidgets('retry refreshes stale data without resending the visit', (
    tester,
  ) async {
    final client = _Client();
    client.bookings.add(_booking(7, 10, 'due'));
    await _open(tester, client);
    await _tap(tester, 'check_in-b7');
    client.rosterError = const ApiError('offline');
    await _tap(tester, 'confirm');
    expect(find.text('Retry'), findsOneWidget);
    expect(
      tester.widget<ButtonStyleButton>(_control('check_in-b7')).onPressed,
      isNull,
    );
    client.rosterError = null;
    await _tap(tester, 'refresh');
    expect(client.events, ['b7 check_in']);
    expect(_control('check_out-b7'), findsOneWidget);
    client.rosterError = const ApiError('forbidden');
    await _tap(tester, 'refresh');
    expect(find.text('PS-LOTA'), findsNothing);
    expect(_control('pause'), findsNothing);
  });

  testWidgets('pause requires a reason and refreshes the resume action', (
    tester,
  ) async {
    final client = _Client();
    await _open(tester, client);
    await _tap(tester, 'pause');
    await tester.enterText(_control('reason'), '   ');
    await tester.pumpAndSettle();
    expect(
      tester.widget<ButtonStyleButton>(_control('confirm')).onPressed,
      isNull,
    );
    await _reason(tester, 'Flooding');
    await _tap(tester, 'pause');
    await _reason(tester, 'Safe again');
    expect(client.events, ['true Flooding', 'false Safe again']);
  });

  testWidgets('closing and reopening a space reloads the closure list', (
    tester,
  ) async {
    final client = _Client();
    await _open(tester, client);
    await _tap(tester, 'closures');
    await _tap(tester, 'close');
    await _reason(tester, 'Resurfacing');
    expect(client.events, ['close 7 Resurfacing']);
    await _tap(tester, 'reopen-c1');
    await _reason(tester, 'Inspected');
    expect(client.events.last, 'reopen c1 Inspected');
    expect(_control('reopen-c1'), findsNothing);
  });

  testWidgets('roster, closures and audit fit a narrow phone with large text', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final client = _Client();
    client.bookings.add(_booking(7, 10, 'due'));
    await _open(tester, client);
    await _tap(tester, 'closures');
    await _tap(tester, 'audit');
    expect(find.textContaining('PS-ARRIVED'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
