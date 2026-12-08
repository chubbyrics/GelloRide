import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gelloride/core/fare.dart';
import 'package:gelloride/core/meter.dart';
import 'package:gelloride/main.dart';

void main() {
  const rate = Rate(
    base: 40,
    includedKm: 2,
    perKm: 10,
    perWaitMin: 2,
    serviceFee: 0,
  );
  final start = DateTime(2026);
  // 0.0001 degree of latitude is about 11.1 m.
  Fix fix(double steps, int seconds, [double accuracy = 5]) => Fix(
    10 + steps * 0.0001,
    124.8,
    accuracy,
    start.add(Duration(seconds: seconds)),
  );

  test('fare covers base distance, extra km and waiting', () {
    expect(rate.fare(0), 40);
    expect(rate.fare(2), 40);
    expect(rate.fare(5), 70);
    expect(rate.fare(2.01), 41);
    expect(rate.fare(2, const Duration(seconds: 150)), 44);
  });

  test('meter adds real movement', () {
    final m = TripMeter();
    for (var i = 0; i <= 10; i++) {
      m.add(fix(i.toDouble(), i * 2));
    }
    expect(m.meters, closeTo(111.2, 1));
    expect(m.waiting, Duration.zero);
  });

  test('meter ignores jitter, weak signal and GPS jumps', () {
    final m = TripMeter()
      ..add(fix(0, 0))
      ..add(fix(0.5, 2))
      ..add(fix(20, 4, 80))
      ..add(fix(1000, 6));
    expect(m.meters, 0);
  });

  test('meter counts waiting while stopped, once', () {
    final m = TripMeter()
      ..add(fix(0, 0))
      ..add(fix(0, 60));
    expect(m.waiting, const Duration(seconds: 60));
    m.add(fix(1, 62));
    expect(m.waiting, const Duration(seconds: 62));
  });

  testWidgets('home shows the three services', (tester) async {
    tester.view.physicalSize = const Size(1080, 3000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const GelloRideApp());
    expect(find.text('Sakay'), findsOneWidget);
    expect(find.text('Pabili'), findsOneWidget);
    expect(find.text('Padala'), findsOneWidget);
  });
}
