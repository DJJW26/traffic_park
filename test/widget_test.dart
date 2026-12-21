import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:traffic_park/main.dart';
import 'package:traffic_park/util/demo_lot.dart';

Future<void> tapVisible(WidgetTester tester, String key) async {
  final target = find.byKey(Key(key));
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  test('formats whole and fractional dollar amounts', () {
    expect(formatUsd(100), r'$1.00');
    expect(formatUsd(305), r'$3.05');
  });

  testWidgets('space and duration drive the estimate', (tester) async {
    await tester.pumpWidget(const ParkSmartApp());
    await tapVisible(tester, 'book');
    expect(find.textContaining('Space '), findsNWidgets(20));
    await tapVisible(tester, 'space-7');
    expect(find.text('Parking estimate'), findsOneWidget);
    expect(find.text('Space 7'), findsOneWidget);
    expect(find.text(r'$1.00'), findsOneWidget);

    final minus = find.byKey(const Key('remove-hour'));
    expect(tester.widget<IconButton>(minus).onPressed, isNull);
    for (var hour = 2; hour <= 8; hour++) {
      await tapVisible(tester, 'add-hour');
    }
    final plus = find.byKey(const Key('add-hour'));
    expect(tester.widget<IconButton>(plus).onPressed, isNull);
    expect(find.text(r'$8.00'), findsOneWidget);
    await tapVisible(tester, 'remove-hour');
    expect(find.text(r'$7.00'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Space 20'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Demo lot'), findsOneWidget);
  });

  testWidgets('traffic is a sample and supports back', (tester) async {
    await tester.pumpWidget(const ParkSmartApp());
    await tapVisible(tester, 'traffic');
    expect(find.text('Sample schedule'), findsOneWidget);
    expect(find.text('Heavy'), findsNWidgets(2));
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Demo lot'), findsOneWidget);
  });

  testWidgets('small phone with large text', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(const ParkSmartApp());
    await tapVisible(tester, 'book');
    await tapVisible(tester, 'space-20');
    await tapVisible(tester, 'add-hour');
    expect(find.text('Space 20'), findsOneWidget);
    expect(find.text(r'$2.00'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
