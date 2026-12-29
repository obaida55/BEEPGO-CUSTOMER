import 'package:beepgo_customer/connection/all_apis.dart';
import 'package:beepgo_customer/gui/widgets/journey_trip_card.dart';
import 'package:beepgo_customer/gui/widgets/live_tracking_card.dart';
import 'package:beepgo_customer/model/reservation.dart';
import 'package:beepgo_customer/model/route_details.dart';
import 'package:beepgo_customer/model/stop.dart';
import 'package:beepgo_customer/model/trip.dart';
import 'package:beepgo_customer/services/service_locator.dart';
import 'package:beepgo_customer/utils/auth.dart';
import 'package:beepgo_customer/utils/walking_directions.dart';
import 'package:beepgo_customer/view_models/this_application_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _Apis extends Fake implements AllApis {}

class _Auth extends Fake implements Auth {}

Stop _stop(int id, String name) => Stop(id: id, name: name, lat: '29.98', lng: '31.24');

Reservation _reservation({int rideStatus = 0, int paymentMethod = 1, bool isSubscription = false, String? startedAt}) =>
    Reservation(
      id: 5,
      rideStatus: rideStatus,
      paymentMethod: paymentMethod,
      isSubscription: isSubscription,
      reservationDate: '2099-01-01',
      firstStop: _stop(1, 'حلوان'),
      lastStop: _stop(2, 'المعادي'),
      trip: Trip(id: 7, routeId: 3, plannedDate: '2099-01-01', startedAt: startedAt),
      routeDetails: RouteDetails(stops: [], routeDirections: []),
    );

void main() {
  late ThisApplicationViewModel viewModel;

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    serviceLocator.registerSingleton<AllApis>(_Apis());
    serviceLocator.registerSingleton<Auth>(_Auth());
    viewModel = ThisApplicationViewModel();
    serviceLocator.registerSingleton<ThisApplicationViewModel>(viewModel);
  });

  tearDown(() async {
    await serviceLocator.reset();
    viewModel.dispose();
  });

  Future<void> show(WidgetTester tester, Widget child) async {
    await tester.binding.setSurfaceSize(const Size(1000, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ScreenUtilInit(
      // Flutter tests use Ahem, whose wide glyphs don't fit the scaled card.
      fontSizeResolver: (size, _) => size.toDouble(),
      designSize: const Size(1000, 2400),
      builder: (_, __) => ChangeNotifierProvider<ThisApplicationViewModel>.value(
        value: viewModel,
        child: MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(body: child),
        ),
      ),
    ));
    await tester.pump();
  }

  test('the walking link goes to the stop on foot, and only when it has a location', () {
    final uri = walkingDirectionsUri(_stop(1, 'حلوان'))!;
    expect(uri.host, 'www.google.com');
    expect(uri.queryParameters, {'api': '1', 'destination': '29.98,31.24', 'travelmode': 'walking'});
    expect(walkingDirectionsUri(null), isNull);
    expect(walkingDirectionsUri(Stop(id: 1, lat: '0', lng: '0')), isNull);
  });

  testWidgets('book again shows on past bookings only, never on subscription rides', (tester) async {
    await show(tester, SingleChildScrollView(child: JourneyTripCard(reservation: _reservation(rideStatus: 3))));
    expect(find.text('احجز مرة أخرى'), findsOneWidget);

    await show(tester, SingleChildScrollView(child: JourneyTripCard(reservation: _reservation())));
    expect(find.text('احجز مرة أخرى'), findsNothing);

    await show(tester, SingleChildScrollView(
        child: JourneyTripCard(reservation: _reservation(rideStatus: 3, paymentMethod: 2, isSubscription: true))));
    expect(find.text('احجز مرة أخرى'), findsNothing);
  });

  testWidgets('tracking shows the driver, my stop and my destination, with the way to my stop before boarding', (tester) async {
    await show(tester, LiveTrackingCard(
      reservation: _reservation(startedAt: '2099-01-01 08:00:00'),
      isTripStarted: true, busLat: 29.90, busLng: 31.30, isLiveLocationAvailable: true,
    ));
    expect(find.text('محطتك'), findsOneWidget);
    expect(find.text('وجهتك'), findsOneWidget);
    expect(find.text('الطريق إلى محطتي'), findsOneWidget);
    expect(find.text('المحطات حتى وجهتك'), findsNothing);

    await show(tester, LiveTrackingCard(
      reservation: _reservation(rideStatus: 1, startedAt: '2099-01-01 08:00:00'),
      isTripStarted: true, busLat: 29.90, busLng: 31.30, isLiveLocationAvailable: true,
    ));
    expect(find.text('الطريق إلى محطتي'), findsNothing);
  });
}
