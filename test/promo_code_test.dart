import 'dart:convert';

import 'package:beepgo_customer/connection/all_apis.dart';
import 'package:beepgo_customer/connection/response/prepare_booking_response.dart';
import 'package:beepgo_customer/connection/round_trip_api.dart';
import 'package:beepgo_customer/connection/waitlist_api.dart';
import 'package:beepgo_customer/gui/screens/pay_for_trip_screen.dart';
import 'package:beepgo_customer/gui/screens/round_trip_checkout_screen.dart';
import 'package:beepgo_customer/gui/screens/waitlist_checkout_screen.dart';
import 'package:beepgo_customer/gui/widgets/promo_code_card.dart';
import 'package:beepgo_customer/model/place.dart';
import 'package:beepgo_customer/model/promo_code.dart';
import 'package:beepgo_customer/model/stop.dart';
import 'package:beepgo_customer/model/user.dart';
import 'package:beepgo_customer/model/waitlist.dart';
import 'package:beepgo_customer/services/service_locator.dart';
import 'package:beepgo_customer/services/trip_fare_service.dart';
import 'package:beepgo_customer/utils/auth.dart';
import 'package:beepgo_customer/view_models/this_application_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:overlay_support/overlay_support.dart';
import 'package:provider/provider.dart';

http.Response _json(Object body, {int status = 200}) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

http.Response _promo(double before, double discount) => _json({
  'success': true,
  'data': {
    'code': 'WELCOME20',
    'discount_type': 'percent',
    'discount_value': 20,
    'price_before': before,
    'discount': discount,
    'price_after': before - discount,
  },
});

http.Response _refused(String code) => _json({'success': false, 'code': code, 'message': 'رسالة الخادم'}, status: 422);

class _Auth extends Fake implements Auth {}

Widget _app(Widget home, {String language = 'ar'}) => ScreenUtilInit(
  designSize: const Size(800, 600),
  minTextAdapt: true,
  builder: (_, _) => OverlaySupport.global(
    child: MaterialApp(
      locale: Locale(language),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: home,
    ),
  ),
);

void _screen(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 1700);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

final _box = find.descendant(of: find.byType(PromoCodeCard), matching: find.byType(TextField));

Future<void> _apply(WidgetTester tester, String code) async {
  await tester.ensureVisible(find.byType(PromoCodeCard));
  await tester.enterText(_box, code);
  await tester.tap(find.descendant(of: find.byType(PromoCodeCard), matching: find.byType(ElevatedButton)));
  await tester.pumpAndSettle();
}

/// Lets the message banner leave the screen so no timer is left behind.
Future<void> _bannerGone(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 6));
  await tester.pumpAndSettle();
}

Widget _roundTrip(http.Client client, {bool subscription = false}) => _app(
  RoundTripCheckoutScreen(
    api: RoundTripApi('fake-token', client: client),
    outboundId: 3,
    returnId: 9,
    pickupId: 19,
    dropoffId: 24,
    pickupName: 'محطة الذهاب الأولى',
    dropoffName: 'محطة الذهاب الثانية',
    plannedDate: '2099-03-10',
    seats: 1,
    subscription: subscription,
  ),
);

http.Response _returnTrips() => _json({
  'success': true,
  'data': {
    'return_stops': {'pickup_stop_id': 72, 'dropoff_stop_id': 81},
    'eligible_return_trips': [
      {
        'planned_trip_id': 9,
        'planned_date': '2099-03-10',
        'departure_time': '20:30:00',
        'expected_arrival_at': '2099-03-10 21:30:00',
        'available_seats': 3,
        'total_fare': 50,
      },
    ],
  },
});

void main() {
  test('every refusal has its own text in both languages', () {
    for (final code in [
      'PROMO_INVALID', 'PROMO_NOT_STARTED', 'PROMO_EXPIRED', 'PROMO_TRIPS_ONLY', 'PROMO_SUBSCRIPTIONS_ONLY',
      'PROMO_MIN_AMOUNT', 'PROMO_ALREADY_USED', 'PROMO_USED_UP', 'PROMO_NOT_APPLICABLE', 'PROMO_UNAVAILABLE',
      'PROMO_CHANGED',
    ]) {
      final error = PromoCodeError(422, code, 'رسالة الخادم');
      expect(error.text(true), matches(RegExp(r'[\u0600-\u06FF]')), reason: code);
      expect(error.text(false), isNot(matches(RegExp(r'[\u0600-\u06FF]'))), reason: code);
    }
    // a server that does not have promo codes yet
    expect(const PromoCodeError(404, null, 'The route api/promo-codes/check could not be found.').text(false),
        'Promo codes are not available right now.');
  });

  testWidgets('round trip: the code lowers the total, is sent with the booking, and a refusal restores the price', (tester) async {
    _screen(tester);
    final checks = <Map<String, dynamic>>[];
    final bookings = <Map<String, dynamic>>[];
    await tester.pumpWidget(_roundTrip(MockClient((request) async {
      if (request.method == 'GET') return _returnTrips();
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      if (request.url.path.endsWith('promo-codes/check')) {
        checks.add(body);
        return _promo(100, 20);
      }
      if (request.url.path.endsWith('/quote')) {
        return _json({
          'success': true,
          'data': {
            'quote_token': 'RTQ-1',
            'return': {'start_stop_id': 72, 'end_stop_id': 81},
            'pricing': {'outbound_total_fare': 50, 'return_total_fare': 50, 'total_fare': 100, 'currency': 'EGP'},
          },
        });
      }
      bookings.add(body);
      return _refused('PROMO_USED_UP');
    })));
    await tester.pumpAndSettle();

    await _apply(tester, 'welcome20');
    expect(checks.first, {'coupon_code': 'welcome20', 'kind': 'round_trip', 'quote_token': 'RTQ-1'});
    expect(find.text('80.00 ج.م'), findsNWidgets(2)); // price card + pay bar
    expect(find.text('كود الخصم (WELCOME20)'), findsOneWidget);
    expect(find.text('وفرت 20.00 ج.م'), findsOneWidget);

    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(find.text('تأكيد الحجز'));
    await tester.pumpAndSettle();
    expect(checks, hasLength(2)); // asked again right before paying
    expect(bookings.single['coupon_code'], 'WELCOME20');
    expect(find.text('80.00 ج.م'), findsNothing);
    expect(find.text('100.00 ج.م'), findsNWidgets(2));
    // once as a banner, once under the box
    expect(find.text('اكتمل عدد مرات استخدام كود الخصم.'), findsNWidgets(2));

    // the refused code stays in the box but does not block paying the full price
    await tester.tap(find.text('تأكيد الحجز'));
    await tester.pumpAndSettle();
    expect(bookings, hasLength(2));
    expect(bookings.last, isNot(contains('coupon_code')));
    await _bannerGone(tester);
  });

  testWidgets('a code that expired after it was applied stops the payment before anything is sent', (tester) async {
    _screen(tester);
    var checks = 0;
    var bookings = 0;
    await tester.pumpWidget(_roundTrip(MockClient((request) async {
      if (request.method == 'GET') return _returnTrips();
      if (request.url.path.endsWith('promo-codes/check')) {
        return ++checks == 1 ? _promo(100, 20) : _refused('PROMO_EXPIRED');
      }
      if (request.url.path.endsWith('/quote')) {
        return _json({
          'success': true,
          'data': {
            'quote_token': 'RTQ-1',
            'return': {'start_stop_id': 72, 'end_stop_id': 81},
            'pricing': {'outbound_total_fare': 50, 'return_total_fare': 50, 'total_fare': 100, 'currency': 'EGP'},
          },
        });
      }
      bookings++;
      return _json({'message': 'تعذر الاتصال'}, status: 503);
    })));
    await tester.pumpAndSettle();
    await _apply(tester, 'WELCOME20');
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(find.text('تأكيد الحجز'));
    await tester.pumpAndSettle();
    expect(bookings, 0);
    expect(find.text('انتهت صلاحية كود الخصم.'), findsNWidgets(2));
    expect(find.text('100.00 ج.م'), findsNWidgets(2));
    await _bannerGone(tester);
  });

  testWidgets('retrying a payment whose answer was lost keeps the code and does not check it again', (tester) async {
    _screen(tester);
    var checks = 0;
    final bookings = <Map<String, dynamic>>[];
    await tester.pumpWidget(_roundTrip(MockClient((request) async {
      if (request.method == 'GET') return _returnTrips();
      if (request.url.path.endsWith('promo-codes/check')) {
        checks++;
        return _promo(100, 20);
      }
      if (request.url.path.endsWith('/quote')) {
        return _json({
          'success': true,
          'data': {
            'quote_token': 'RTQ-1',
            'return': {'start_stop_id': 72, 'end_stop_id': 81},
            'pricing': {'outbound_total_fare': 50, 'return_total_fare': 50, 'total_fare': 100, 'currency': 'EGP'},
          },
        });
      }
      bookings.add(jsonDecode(request.body) as Map<String, dynamic>);
      return _json({'message': 'تعذر الاتصال'}, status: 503);
    })));
    await tester.pumpAndSettle();
    await _apply(tester, 'WELCOME20');
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('تأكيد الحجز'));
      await tester.pumpAndSettle();
    }
    expect(checks, 2); // applied + first payment only
    expect(bookings, hasLength(2));
    expect(bookings.first, bookings.last);
  });

  testWidgets('a typed code is applied before paying, and changing the plan prices it again', (tester) async {
    _screen(tester);
    final checks = <Map<String, dynamic>>[];
    var purchases = 0;
    await tester.pumpWidget(_roundTrip(subscription: true, MockClient((request) async {
      if (request.method == 'GET') return _returnTrips();
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final weekly = body['period_type'] == 'weekly';
      if (request.url.path.endsWith('promo-codes/check')) {
        checks.add(body);
        return _promo(weekly ? 200 : 700, weekly ? 40 : 140);
      }
      if (request.url.path.endsWith('/purchase')) purchases++;
      return _json({
        'success': true,
        'data': {
          'allowances': {'outbound_rides_limit': 5, 'return_rides_limit': 5},
          'pricing': {'subtotal_price': weekly ? 220 : 770, 'discount_percent': 10, 'discount_amount': weekly ? 20 : 70, 'total_price': weekly ? 200 : 700},
        },
      });
    })));
    await tester.pumpAndSettle();

    await tester.enterText(_box, 'WELCOME20');
    await tester.tap(find.descendant(of: find.byType(Scaffold), matching: find.byIcon(Icons.check_circle_outline_rounded)));
    await tester.pumpAndSettle();
    expect(purchases, 0);
    expect(checks.single['period_type'], 'weekly');
    expect(find.text('160.00 ج.م'), findsNWidgets(2));

    await tester.tap(find.text('اشتراك شهري'));
    await tester.pumpAndSettle();
    expect(checks.last['period_type'], 'monthly');
    expect(find.text('560.00 ج.م'), findsNWidgets(2));

    await tester.ensureVisible(find.text('إزالة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إزالة'));
    await tester.pumpAndSettle();
    expect(find.text('560.00 ج.م'), findsNothing);
    expect(_box, findsOneWidget);
  });

  testWidgets('waitlist checkout: the server prices the subscription with the code', (tester) async {
    _screen(tester);
    final checkouts = <Map<String, dynamic>>[];
    final api = WaitlistApi('fake-token', client: MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      if (request.url.path.endsWith('promo-codes/check')) {
        expect(body, {'coupon_code': 'WELCOME20', 'kind': 'subscription', 'waitlist_request_id': 7});
        return _promo(300, 60);
      }
      checkouts.add(body);
      final promo = body['coupon_code'] != null;
      return _json({
        'success': true,
        'data': {
          'pass': {
            'id': 55, 'subtotal_price': 330, 'discount_amount': 30, 'total_price': promo ? 240 : 300,
            'promo_code': promo ? 'WELCOME20' : null, 'promo_discount': promo ? 60 : 0,
          },
        },
      });
    }));
    await tester.pumpWidget(_app(WaitlistCheckoutScreen(
      api: api,
      request: WaitlistRequest.fromJson({
        'id': 7,
        'hold_expires_at': DateTime.now().add(const Duration(hours: 2)).toIso8601String(),
      }),
    )));
    await tester.pumpAndSettle();
    expect(find.text('300.00 ج.م'), findsNWidgets(2));

    await _apply(tester, 'WELCOME20');
    expect(find.text('240.00 ج.م'), findsNWidgets(2));
    expect(find.text('- 60.00 ج.م'), findsOneWidget);

    await tester.ensureVisible(find.text('إزالة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إزالة'));
    await tester.pumpAndSettle();
    expect(find.text('300.00 ج.م'), findsNWidgets(2));
    expect(checkouts, [<String, dynamic>{}, {'coupon_code': 'WELCOME20'}, <String, dynamic>{}]);
    await tester.pumpWidget(const SizedBox());
  });

  for (final language in ['ar', 'en']) {
    testWidgets('one-way trip ($language): refused code explains why, accepted code is sent when paying', (tester) async {
      _screen(tester);
      const connectivity = MethodChannel('dev.fluttercommunity.plus/connectivity');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(connectivity, (_) async => ['wifi']);
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(connectivity, null));
      final payments = <Map<String, dynamic>>[];
      final client = MockClient((request) async {
        if (request.url.path.endsWith('promo-codes/check')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['kind'], 'trip');
          expect(body['trip_search_result_id'], 11);
          expect(body['planned_trip_id'], 22);
          expect(body['seats_count'], 2);
          return body['coupon_code'] == 'WELCOME20' ? _promo(100, 20) : _refused('PROMO_EXPIRED');
        }
        if (request.url.path.endsWith('trips/pay')) {
          payments.add(jsonDecode(request.body) as Map<String, dynamic>);
          return _refused('PROMO_ALREADY_USED');
        }
        return _json({'message': 'unexpected'}, status: 404);
      });
      await http.runWithClient(() async {
        serviceLocator.registerSingleton<AllApis>(AllApis());
        serviceLocator.registerSingleton<Auth>(_Auth());
        serviceLocator.registerSingleton<TripFareService>(TripFareService());
        final model = ThisApplicationViewModel()
          ..apiToken = 'fake-token'
          ..isLoggedIn = true
          ..currentUser = DbUser.fromJson({'id': 1, 'name': 'Test', 'wallet': 0});
        serviceLocator.registerSingleton<ThisApplicationViewModel>(model);
        addTearDown(() async {
          await serviceLocator.reset();
          model.dispose();
        });
        final from = Stop(id: 1, name: 'A', lat: '30.0', lng: '31.0');
        final to = Stop(id: 2, name: 'B', lat: '30.1', lng: '31.1');
        await tester.pumpWidget(ChangeNotifierProvider<ThisApplicationViewModel>.value(
          value: model,
          child: _app(
            language: language,
            PayForTripScreen(
              isDirectBooking: true,
              seatsCount: 2,
              startPlace: Place(id: 1, name: 'A'),
              destinationPlace: Place(id: 2, name: 'B'),
              prepareBookingResponse: PrepareBookingResponse(
                success: true, tripSearchResultId: 11, plannedTripId: 22, startStop: from, endStop: to,
                price: 50, availableSeats: 5, plannedStartDate: '2099-03-10', plannedStartTime: '08:00:00',
              ),
            ),
          ),
        ));
        await tester.pumpAndSettle();

        await _apply(tester, 'OLD10');
        expect(find.text(language == 'ar' ? 'انتهت صلاحية كود الخصم.' : 'This promo code has expired.'), findsNWidgets(2));
        await _bannerGone(tester);
        // the banner left, the reason stays under the box
        expect(find.text(language == 'ar' ? 'انتهت صلاحية كود الخصم.' : 'This promo code has expired.'), findsOneWidget);

        await _apply(tester, 'WELCOME20');
        expect(find.textContaining('(WELCOME20)'), findsOneWidget);
        expect(find.textContaining('80'), findsWidgets);

        await tester.tap(find.byType(Checkbox).last);
        await tester.pump();
        await tester.tap(find.byIcon(Icons.check_circle_outline_rounded).last);
        await tester.pumpAndSettle();
        await tester.tap(find.descendant(of: find.byType(Dialog), matching: find.byType(ElevatedButton)));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
        await tester.pumpAndSettle();
        expect(payments.single['coupon_code'], 'WELCOME20');
        expect(find.textContaining('(WELCOME20)'), findsNothing);
        expect(find.text(language == 'ar' ? 'استخدمت كود الخصم هذا من قبل.' : 'You have already used this promo code.'),
            findsNWidgets(2));
        await _bannerGone(tester);
      }, () => client);
    });
  }
}
