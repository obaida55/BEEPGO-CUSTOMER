import 'package:beepgo_customer/connection/all_apis.dart';
import 'package:beepgo_customer/gui/screens/subscription_discovery_screen.dart';
import 'package:beepgo_customer/gui/screens/subscription_selection.dart';
import 'package:beepgo_customer/gui/screens/subscription_start_occurrence_screen.dart';
import 'package:beepgo_customer/model/subscription_pass.dart';
import 'package:beepgo_customer/services/service_locator.dart';
import 'package:beepgo_customer/utils/auth.dart';
import 'package:beepgo_customer/view_models/this_application_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:provider/provider.dart';

class _Apis extends Fake implements AllApis {}
class _Auth extends Fake implements Auth {}
class _DiscoveryModel extends ThisApplicationViewModel {
  late void Function(List<SubscriptionRoute>) complete;
  late VoidCallback fail;

  @override
  void getAvailableSubscriptionTripsEndpoint({
    String? startAddress, String? destinationAddress, double? startLat, double? startLng,
    double? endLat, double? endLng, String? date, String? dateFrom, String? dateTo,
    String? startStopId, String? endStopId, void Function()? onFailure,
    void Function(List<SubscriptionRoute>)? onFinished, void Function(Map<String, dynamic>)? onDebugInfo,
  }) {
    complete = onFinished!;
    fail = onFailure!;
  }
}

void main() {
  test('a backend route without plans cannot create a selection', () {
    expect(initialSubscriptionState(route: SubscriptionRoute.fromJson({'id': '1', 'plans': []})), isNull);
  });

  test('plan details use the server values even for a recognized period', () {
    final plan = SubscriptionPlan.fromJson({'id': '7', 'period_type': 'weekly',
      'rides_limit': 6, 'duration_days': 5, 'name_en': 'Six rides', 'description_en': 'From the server'});
    expect(plan.effectiveRidesLimit, 6);
    expect(plan.effectiveDurationDays, 5);
    expect(plan.localizedName(false), 'Six rides');
    expect(plan.localizedDescription(false), 'From the server');
  });

  for (final failed in [false, true]) {
    testWidgets('discovery resolves loading to ${failed ? 'error' : 'empty'}', (tester) async {
      SharedPreferences.setMockInitialValues({});
      serviceLocator.registerSingleton<AllApis>(_Apis());
      serviceLocator.registerSingleton<Auth>(_Auth());
      final model = _DiscoveryModel();
      serviceLocator.registerSingleton<ThisApplicationViewModel>(model);
      addTearDown(() async { await serviceLocator.reset(); model.dispose(); });
      await tester.pumpWidget(ScreenUtilInit(
        builder: (_, child) => MaterialApp(home: child),
        child: ChangeNotifierProvider<ThisApplicationViewModel>.value(value: model, child: const SubscriptionDiscoveryScreen()),
      ));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      // the list loads once the saved location / GPS check finishes
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump();
      if (failed) { model.fail(); } else { model.complete([]); }
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text(failed ? 'Unable to load subscriptions' : 'لا توجد رحلات اشتراك متاحة حالياً'), findsOneWidget);
    });
  }

  // a Sunday - Thursday work line with trips left on only two dates of the coming week
  Map<String, dynamic> workLine(String tripId, List<int> weekdays, List<int> daysAhead) => {
    'id': tripId, 'trip_id': tripId, 'route_id': 9, 'from': 'A', 'to': 'B',
    'operating_weekdays': weekdays,
    'plans': [{'id': '1', 'period_type': 'weekly', 'rides_limit': 10, 'duration_days': 7}],
    'occurrences': [
      for (final d in daysAhead)
        {
          'planned_trip_id': int.parse(tripId) * 100 + d,
          'planned_date': DateTime.now().add(Duration(days: d)).toIso8601String().substring(0, 10),
          'start_time': '08:00',
        },
    ],
  };

  testWidgets('operating days are the weekly days set by route making, not the coming dates', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    serviceLocator.registerSingleton<AllApis>(_Apis());
    serviceLocator.registerSingleton<Auth>(_Auth());
    final model = _DiscoveryModel();
    serviceLocator.registerSingleton<ThisApplicationViewModel>(model);
    addTearDown(() async { await serviceLocator.reset(); model.dispose(); });
    await tester.pumpWidget(ScreenUtilInit(
      builder: (_, child) => MaterialApp(home: child),
      child: ChangeNotifierProvider<ThisApplicationViewModel>.value(value: model, child: const SubscriptionDiscoveryScreen()),
    ));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump();
    model.complete([SubscriptionRoute.fromJson(workLine('5', [1, 2, 3, 4, 7], [1, 2]))]);
    await tester.pumpAndSettle();
    expect(find.textContaining('Sun - Thu', findRichText: true), findsOneWidget);
  });

  testWidgets('subscription days follow the chosen trip', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final route = SubscriptionRoute.fromJson(workLine('5', [1, 2, 3, 4, 7], [1, 2]));
    final state = initialSubscriptionState(route: route)!;
    await tester.pumpWidget(ScreenUtilInit(
      builder: (_, child) => MaterialApp(
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: child,
      ),
      child: SubscriptionStartOccurrenceScreen(state: state),
    ));
    await tester.pumpAndSettle();
    for (final day in ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday']) {
      expect(find.text(day), findsOneWidget);
    }
    expect(find.text('Friday'), findsNothing);
    expect(find.text('Saturday'), findsNothing);
  });
}
