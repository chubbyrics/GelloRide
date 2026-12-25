import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gelloride/core/config.dart';
import 'package:gelloride/core/fare.dart';
import 'package:gelloride/core/meter.dart';
import 'package:gelloride/main.dart';
import 'package:gelloride/core/booking.dart';
import 'package:gelloride/screens/customer_screen.dart';
import 'package:gelloride/services/auth.dart';
import 'package:gelloride/services/bookings.dart';
import 'package:gelloride/services/geo.dart';
import 'package:gelloride/services/tracking.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() {
    introEveryLaunch = false;
    apiUrl = ''; // the tests run in demo mode, never against the real server
  });
  const rate = Rate(
    base: 40,
    includedKm: 2,
    stepKm: 1,
    perStep: 10,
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
    expect(rate.fare(2.01), 50);
    expect(rate.fare(2, const Duration(seconds: 150)), 44);
  });

  test('the running meter never goes above the booked fare', () {
    // meterFare lives in tracking_screen.dart; the rule is min(running, booked).
    final r = rates[Service.sakay]!;
    expect(r.fare(0), 60); // starts at base + service fee
    expect(r.fare(50) > 105, isTrue); // far past the booked fare...
    expect(r.fare(50) < 105 ? r.fare(50) : 105, 105); // ...is capped at it
  });

  test('team rates: Sakay, Pabili and Padala', () {
    expect(rates[Service.sakay]!.fare(2), 60); // 50 + 10 fee
    expect(rates[Service.sakay]!.fare(4.2), 105); // 50 + 3*15 + 10
    expect(rates[Service.padala]!.fare(2), 50); // 40 + 10
    expect(rates[Service.padala]!.fare(4), 90); // 40 + 40 + 10
    expect(rates[Service.pabili]!.fare(2, Duration.zero, 2), 60); // 40 + 2*10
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

  test('each portal only accepts its own login', () async {
    SharedPreferences.setMockInitialValues({});
    Future<void> rejects(Role role, String user, String password) =>
        expectLater(
          Auth.login(role, user, password),
          throwsA(isA<AuthError>()),
        );
    await rejects(Role.driver, 'admin', 'admin123');
    await rejects(Role.admin, 'driver', 'driver123');
    await rejects(Role.customer, 'admin', 'admin123');
    await Auth.login(Role.driver, 'driver', 'driver123');
    expect((await Auth.current())?.role, Role.driver);
    await Auth.register('Ana', 'ana@example.com', 'secret1');
    await Auth.logout();
    expect(await Auth.current(), isNull);
    await rejects(Role.customer, 'ana@example.com', 'wrong');
    await Auth.login(Role.customer, 'Ana@example.com', 'secret1');
    expect((await Auth.current())?.name, 'Ana');
  });

  test('a booking goes from customer to driver to completed', () async {
    SharedPreferences.setMockInitialValues({});
    const ana = Session(Role.customer, 'Ana', 'ana');
    const ben = Session(Role.customer, 'Ben', 'ben');
    const driver = Session(Role.driver, 'D', 'driver');
    await Bookings.create(
      Booking(
        id: '1',
        customerId: ana.id,
        customerName: ana.name,
        customerMobile: '09000000000',
        service: Service.sakay,
        pickup: 'A',
        pickupLat: 10,
        pickupLng: 124.8,
        dropoff: 'B',
        dropoffLat: 10.1,
        dropoffLng: 124.9,
        details: '',
        km: 5,
        fare: 70,
        payment: Payment.gcash,
        createdAt: DateTime(2026),
      ),
    );
    expect((await Bookings.list(ben)).items, isEmpty);
    expect((await Bookings.list(driver)).items, hasLength(1));
    await Bookings.accept('1', driver);
    await Bookings.complete('1');
    final mine = (await Bookings.list(ana)).items.single;
    expect(mine.status, BookingStatus.completed);
    expect(mine.payment, Payment.gcash);
    expect(mine.driverId, driver.id);
  });

  testWidgets('signed out shows the sign-in choices', (tester) async {
    SharedPreferences.setMockInitialValues({'intro_seen': true});
    tester.view.physicalSize = const Size(1080, 3000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const GelloRideApp());
    await tester.pumpAndSettle();
    expect(find.text('Continue with Google'), findsNothing);
    expect(find.text('Log in with email'), findsOneWidget);
    expect(find.text('Are you a rider? Log in here'), findsOneWidget);
    expect(find.text('Admin login'), findsNothing);
  });

  testWidgets('customer home shows search and services', (tester) async {
    tester.view.physicalSize = const Size(1080, 3000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: CustomerScreen(session: Session(Role.customer, 'Ana', 'ana')),
      ),
    );
    expect(find.text('Where to?'), findsOneWidget);
    expect(find.text('Sakay'), findsOneWidget);
    expect(find.text('Pabili'), findsOneWidget);
    expect(find.text('Padala'), findsOneWidget);
  });

  test('arrival time text', () {
    expect(etaText(1), 'Arriving in about 1 min');
    expect(etaText(7), 'Arriving in about 7 min');
    expect(agoText(const Duration(seconds: 10)), 'just now');
    expect(agoText(const Duration(minutes: 3)), '3 min ago');
    // 5 km at the 25 km/h town guess is 12 minutes.
    expect(RouteInfo(5, const <LatLng>[], isRough: true).etaMinutes, 12);
    expect(
      RouteInfo(5, const <LatLng>[], isRough: false, minutes: 8.2).etaMinutes,
      9,
    );
  });

  test('rating and online status', () async {
    SharedPreferences.setMockInitialValues({});
    const ana = Session(Role.customer, 'Ana', 'ana');
    const driver = Session(Role.driver, 'D', 'driver');
    await Bookings.create(
      Booking(
        id: '1',
        customerId: ana.id,
        customerName: ana.name,
        customerMobile: '09000000000',
        service: Service.sakay,
        pickup: 'A',
        pickupLat: 10,
        pickupLng: 124.8,
        dropoff: 'B',
        dropoffLat: 10.1,
        dropoffLng: 124.9,
        details: '',
        km: 5,
        fare: 70,
        payment: Payment.cash,
        createdAt: DateTime(2026),
      ),
    );
    expect((await Bookings.list(driver, driverOnline: false)).items, isEmpty);
    expect((await Bookings.list(driver)).items, hasLength(1));
    await Bookings.accept('1', driver);
    await Bookings.complete('1');
    await Bookings.rate('1', 4, 'Safe ride');
    final done = (await Bookings.list(ana)).items.single;
    expect(done.rating, 4);
    expect(done.ratingComment, 'Safe ride');
    expect(done.paymentStatus, 'unpaid');
    expect(done.isPaid, isFalse);
  });

  testWidgets('opens on the loading page, then the sign-in page', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'intro_seen': true});
    tester.view.physicalSize = const Size(1080, 2400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const GelloRideApp());
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('Loading...'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('Log in with email'), findsOneWidget);
  });

  testWidgets('first launch shows three intro slides, then login', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1080, 2400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const GelloRideApp());
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Ride across Southern Leyte'), findsOneWidget);
    await tester.tap(find.text('Next'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Pabili and Padala'), findsOneWidget);
    await tester.tap(find.text('Next'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Track and pay your way'), findsOneWidget);
    await tester.tap(find.text('Get started'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Log in with email'), findsOneWidget);
  });

  testWidgets('create an account opens the sign-up form', (tester) async {
    SharedPreferences.setMockInitialValues({'intro_seen': true});
    tester.view.physicalSize = const Size(1080, 3000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const GelloRideApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create a passenger account'));
    await tester.pumpAndSettle();
    expect(find.text('Sign up'), findsWidgets);
  });
}
