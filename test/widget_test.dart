import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:pawsos/app/app.dart';
import 'package:pawsos/core/api/api_client.dart';
import 'package:pawsos/core/api/authentication_error_message.dart';
import 'package:pawsos/core/configuration/app_configuration.dart';
import 'package:pawsos/core/location/current_location_service.dart';
import 'package:pawsos/core/models/location_selection.dart';
import 'package:pawsos/core/validation/form_validators.dart';
import 'package:pawsos/features/maps/presentation/rescue_map_screen.dart';
import 'package:pawsos/features/home/presentation/home_screen.dart';
import 'package:pawsos/features/rescues/presentation/my_rescues_screen.dart';
import 'package:pawsos/features/sos/presentation/sos_screen.dart';
import 'package:pawsos/features/services/presentation/feature_screens.dart';
import 'package:pawsos/features/shared/role_dashboard.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('input validation rejects invalid email and short passwords', () {
    expect(FormValidators.email('not-an-email'), isNotNull);
    expect(FormValidators.email('person@example.org'), isNull);
    expect(FormValidators.password('short'), isNotNull);
  });

  test('API client refuses requests until a backend URL is configured', () {
    final client = ApiClient(baseUri: null, tokenProvider: () async => null);
    expect(() => client.dio, throwsA(isA<BackendUnavailableException>()));
    expect(client.isConfigured, isFalse);
  });

  test('API configuration rejects missing and unsafe production URLs', () {
    final missing = AppConfiguration.fromValue(' ');
    expect(missing.apiBaseUri, isNull);
    expect(missing.apiConfigurationError, contains('PAWSOS_API_BASE_URL'));

    final insecure = AppConfiguration.fromValue('http://api.example.com');
    expect(insecure.apiBaseUri, isNull);
    expect(insecure.apiConfigurationError, contains('HTTPS'));

    final valid = AppConfiguration.fromValue('https://api.example.com/');
    expect(valid.apiBaseUri, Uri.parse('https://api.example.com/'));
    expect(valid.apiConfigurationError, isNull);
  });

  test('unreachable backend errors are actionable', () {
    final error = DioException(
      requestOptions: RequestOptions(path: '/health'),
      type: DioExceptionType.connectionError,
    );

    expect(
      backendErrorMessage(error),
      contains('PawSOS server could not be reached'),
    );
  });

  test(
    'authentication errors explain Firebase token verification failures',
    () {
      final request = RequestOptions(path: '/api/v1/auth/firebase/sync');
      final error = DioException(
        requestOptions: request,
        response: Response(requestOptions: request, statusCode: 401),
        type: DioExceptionType.badResponse,
      );

      expect(
        authenticationErrorMessage(error),
        contains('same Firebase project'),
      );
      expect(
        authenticationErrorMessage(error),
        isNot(contains('DioException')),
      );
    },
  );

  testWidgets('PawSOS starts at sign-in on web and home on native', (
    tester,
  ) async {
    await tester.pumpWidget(const PawSOSApp());
    await tester.pumpAndSettle();
    if (kIsWeb) {
      expect(find.text('PawSOS Citizen login'), findsOneWidget);
      expect(
        find.widgetWithText(FilledButton, 'Log in as Citizen'),
        findsOneWidget,
      );
    } else {
      expect(find.text('Animal emergency?'), findsOneWidget);
      expect(find.text('Quick actions'), findsOneWidget);
    }
  });

  testWidgets('role dashboard renders database-style metrics and sections', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: RolePage(
          title: 'Volunteer dashboard',
          subtitle: 'Controlled role test',
          cards: [
            MetricCard('Assigned', '3', Icons.assignment_outlined, Colors.teal),
            MetricCard(
              'Available',
              'Yes',
              Icons.check_circle_outline,
              Colors.green,
            ),
          ],
          sections: [
            ('Current tasks', ['Controlled rescue 1', 'Controlled rescue 2']),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Volunteer dashboard'), findsOneWidget);
    expect(find.text('Controlled rescue 1'), findsOneWidget);
  });

  testWidgets('role selection exposes all role cards', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: RoleSelectionScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Citizen'), findsOneWidget);
    expect(find.text('Volunteer'), findsOneWidget);
    expect(find.text('Organization / NGO'), findsOneWidget);
    expect(find.text('Veterinarian'), findsOneWidget);
    expect(find.text('Hospital'), findsOneWidget);
    expect(find.text('Administrator'), findsOneWidget);
  });

  testWidgets('role cards open corresponding login workflow', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: RoleSelectionScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Organization / NGO'));
    await tester.pumpAndSettle();
    expect(find.text('PawSOS Organization / NGO login'), findsOneWidget);
    expect(find.text('Change Role'), findsOneWidget);
  });

  testWidgets('guest support screen explains sign-in requirement', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: SupportScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Support'), findsOneWidget);
    expect(find.text('Sign in to submit a support ticket'), findsOneWidget);
    expect(find.text('Submit ticket'), findsNothing);
    expect(find.text('Sign in to view submitted tickets'), findsOneWidget);
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Citizen'), findsOneWidget);
  });

  testWidgets('login distinguishes admin mode without offering admin signup', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: LoginScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Citizen'), findsOneWidget);
    expect(find.text('Administrator'), findsOneWidget);
    await tester.tap(find.text('Administrator'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Administrator registration is restricted. Login only for an existing provisioned administrator account.',
      ),
      findsOneWidget,
    );
    await tester.drag(find.byType(ListView), const Offset(0, -350));
    await tester.pumpAndSettle();
    expect(find.text('Log in as Admin'), findsOneWidget);

    await tester.drag(find.byType(ListView), const Offset(0, 350));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create account').first);
    await tester.pumpAndSettle();
    expect(find.text('Administrator'), findsOneWidget);
    expect(find.text('Create account'), findsWidgets);
  });

  testWidgets('account creation offers every non-admin role', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: LoginScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create account').first);
    await tester.pumpAndSettle();

    for (final role in const [
      'Citizen',
      'Volunteer',
      'Organization / NGO',
      'Veterinarian',
      'Hospital',
    ]) {
      await tester.tap(find.text(role).first);
      await tester.pumpAndSettle();
      expect(
        find.text('Full name'),
        findsOneWidget,
        reason: '$role should expose the registration form',
      );
    }
  });

  testWidgets('home Choose location shows the actual device coordinates', (
    tester,
  ) async {
    const location = LocationSelection(
      label: 'Current location',
      latitude: 12.9716,
      longitude: 77.5946,
    );
    await tester.pumpWidget(
      MaterialApp(home: CitizenHome(locationProvider: () async => location)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Choose location'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Use this location'), findsOneWidget);
    await tester.tap(find.text('Use this location'));
    await tester.pumpAndSettle();
    expect(find.text('Current location · 12.97160, 77.59460'), findsOneWidget);
  });

  testWidgets('home location chooser opens a searchable picker with back nav', (
    tester,
  ) async {
    var locationAttempts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CitizenHome(
            locationProvider: () async {
              locationAttempts++;
              throw const CurrentLocationException(
                LocationProblem.permissionDenied,
                'Test location permission denied',
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose location'));
    await tester.pumpAndSettle();

    expect(find.text('Choose a location'), findsOneWidget);
    expect(find.text('Search address or place'), findsOneWidget);
    expect(find.byType(BackButton), findsOneWidget);
    expect(find.text('Use this location'), findsNothing);
    expect(find.text('Retry GPS'), findsOneWidget);
    expect(locationAttempts, 1);

    await tester.tap(find.text('Retry GPS'));
    await tester.pumpAndSettle();
    expect(locationAttempts, 2);
  });

  testWidgets(
    'location picker supports selecting a point directly on the map',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      LocationSelection? selectedLocation;
      await tester.pumpWidget(
        MaterialApp(
          home: RescueMapScreen(
            selectLocation: true,
            locationProvider: () async => throw const CurrentLocationException(
              LocationProblem.permissionDenied,
              'Location permission was not granted. The fallback map is not '
              'your current location.',
            ),
            onLocationSelected: (location) => selectedLocation = location,
          ),
        ),
      );
      await tester.pump();

      final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
      expect(map.options.initialCenter, const LatLng(0, 0));
      expect(
        find.textContaining('fallback map is not your current location'),
        findsOneWidget,
      );
      expect(find.text('Retry GPS'), findsOneWidget);
      expect(find.text('Open settings'), findsOneWidget);

      await tester.tapAt(tester.getCenter(find.byType(FlutterMap)));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Use this location'), findsOneWidget);
      await tester.tap(find.text('Use this location'));
      expect(selectedLocation?.label, startsWith('Map location ('));
      expect(selectedLocation?.latitude, isNot(20.5937));
      expect(selectedLocation?.longitude, isNot(78.9629));
    },
  );

  testWidgets('location picker automatically uses GPS when opened', (
    tester,
  ) async {
    const location = LocationSelection(
      label: 'Current location',
      latitude: 12.9716,
      longitude: 77.5946,
    );
    LocationSelection? selectedLocation;
    await tester.pumpWidget(
      MaterialApp(
        home: RescueMapScreen(
          selectLocation: true,
          locationProvider: () async => location,
          onLocationSelected: (value) => selectedLocation = value,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Use this location'), findsOneWidget);
    await tester.tap(find.text('Use this location'));
    expect(selectedLocation?.latitude, location.latitude);
    expect(selectedLocation?.longitude, location.longitude);
    final markerLayer = tester.widget<MarkerLayer>(find.byType(MarkerLayer));
    expect(
      markerLayer.markers.any(
        (marker) => marker.point == const LatLng(12.9716, 77.5946),
      ),
      isTrue,
    );
  });

  testWidgets('rescue history refreshes automatically every 30 seconds', (
    tester,
  ) async {
    var loads = 0;
    Future<List<Map<String, dynamic>>> loadRescues() async {
      loads++;
      return [
        {
          'public_id': 'PS-TEST-1',
          'animal': 'Dog',
          'emergency': 'Injury',
          'status': 'SUBMITTED',
          'location_text': 'Test location',
        },
      ];
    }

    await tester.pumpWidget(
      MaterialApp(home: MyRescuesScreen(rescueLoader: loadRescues)),
    );
    await tester.pumpAndSettle();
    expect(loads, 1);
    expect(find.textContaining('SUBMITTED'), findsOneWidget);

    await tester.pump(const Duration(seconds: 30));
    await tester.pump();
    expect(loads, 2);
  });

  testWidgets('home rescue updates poll and preserve their readable status', (
    tester,
  ) async {
    var loads = 0;
    Future<List<Map<String, dynamic>>> loadRescues() async {
      loads++;
      return [
        {'public_id': 'PS-HOME-1', 'animal': 'Cat', 'status': 'EN_ROUTE'},
      ];
    }

    await tester.pumpWidget(
      MaterialApp(home: CitizenHome(rescueLoader: loadRescues)),
    );
    await tester.pumpAndSettle();
    expect(loads, 1);
    expect(find.textContaining('PS-HOME-1 • Cat • EN_ROUTE'), findsOneWidget);

    await tester.pump(const Duration(seconds: 30));
    await tester.pump();
    expect(loads, 2);
  });

  testWidgets('rescue history explains when the API URL is missing', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: MyRescuesScreen()));
    await tester.pumpAndSettle();

    expect(find.textContaining('PAWSOS_API_BASE_URL'), findsOneWidget);
    expect(find.textContaining('DioException'), findsNothing);
  });

  testWidgets('desktop PawSOS search opens the matching map section', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(
      PawSOSApp(
        locationProvider: () async =>
            throw StateError('Test location permission denied'),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'map');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('Rescue map'), findsOneWidget);

    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('rescue map shows live tiles and place search', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpWidget(
      MaterialApp(
        home: RescueMapScreen(
          locationProvider: () async =>
              throw StateError('Test location permission denied'),
        ),
      ),
    );
    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.text('Search address or place'), findsOneWidget);
    expect(find.text('© OpenStreetMap contributors'), findsOneWidget);
    expect(find.text('Map provider not configured'), findsNothing);
    await tester.tap(find.text('List'));
    await tester.pump();
    expect(find.byType(FlutterMap), findsNothing);
    expect(find.text('Search address or place'), findsNothing);
    await tester.tap(find.text('Map'));
    await tester.pump();
    expect(find.byType(FlutterMap), findsOneWidget);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  testWidgets('donations show UPI payment details', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: DonationsScreen()));
    expect(find.text('Donations'), findsOneWidget);
    expect(find.text('UPI donation'), findsOneWidget);
    expect(find.textContaining('9949881730-2@ybl'), findsOneWidget);
    expect(find.text('Donation history'), findsOneWidget);
  });

  testWidgets('Emergency report opens and moves between steps', (tester) async {
    await tester.pumpWidget(const PawSOSApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Report SOS'));
    await tester.pumpAndSettle();
    expect(find.text('What animal needs help?'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pump();
    expect(find.text('What is the emergency?'), findsOneWidget);
    expect(find.text('Select the emergency type to continue.'), findsOneWidget);
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Road accident'))
          .selected,
      isFalse,
    );
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Continue'))
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('Visible injury'));
    await tester.pump();
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Continue'))
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.text('Continue'));
    await tester.pump();
    expect(find.text('Location and evidence'), findsOneWidget);
  });

  testWidgets('SOS report uses the shared current location', (tester) async {
    const location = LocationSelection(
      label: 'Current location',
      latitude: 12.9716,
      longitude: 77.5946,
    );
    await tester.pumpWidget(
      const MaterialApp(home: SOSScreen(initialLocation: location)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Continue'));
    await tester.pump();
    await tester.tap(find.text('Visible injury'));
    await tester.pump();
    await tester.tap(find.text('Continue'));
    await tester.pump();

    final locationField = tester.widget<TextField>(find.byType(TextField));
    expect(locationField.controller?.text, location.displayLabel);
    await tester.tap(find.text('Continue'));
    await tester.pump();
    expect(
      find.textContaining('Location: ${location.displayLabel}'),
      findsOneWidget,
    );
  });

  testWidgets('quick actions preselect the matching emergency type', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      SOSScreen.draftStorageKey,
      jsonEncode({'animal': 'Dog', 'emergency': 'Road accident'}),
    );
    await tester.pumpWidget(const MaterialApp(home: CitizenHome()));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Injured animal'));
    await tester.tap(find.text('Injured animal'));
    await tester.pumpAndSettle();
    expect(find.text('Report type: Visible injury'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pump();
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Visible injury'))
          .selected,
      isTrue,
    );

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Abandoned animal'));
    await tester.tap(find.text('Abandoned animal'));
    await tester.pumpAndSettle();
    expect(find.text('Report type: Abandoned'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pump();
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Abandoned'))
          .selected,
      isTrue,
    );
  });

  testWidgets('SOS report restores a draft without a quick action', (
    tester,
  ) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      SOSScreen.draftStorageKey,
      jsonEncode({'animal': 'Cat', 'emergency': 'Abandoned'}),
    );
    await tester.pumpWidget(const MaterialApp(home: SOSScreen()));
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Cat'))
          .selected,
      isTrue,
    );
    await tester.tap(find.text('Continue'));
    await tester.pump();
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Abandoned'))
          .selected,
      isTrue,
    );
  });

  testWidgets('SOS draft stays explicitly unsent without a backend', (
    tester,
  ) async {
    await tester.pumpWidget(const PawSOSApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Report SOS'));
    await tester.pumpAndSettle();
    for (var step = 0; step < 3; step++) {
      if (step == 1) {
        await tester.tap(find.text('Road accident'));
        await tester.pump();
      }
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Submit emergency'));
    await tester.pumpAndSettle();
    expect(find.text('Not sent'), findsOneWidget);
    expect(
      find.textContaining('no rescue team has been notified'),
      findsOneWidget,
    );
  });

  testWidgets('SOS draft saves only non-location details locally', (
    tester,
  ) async {
    await tester.pumpWidget(const PawSOSApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Report SOS'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cat'));
    await tester.tap(find.text('Save draft'));
    await tester.pumpAndSettle();
    final preferences = await SharedPreferences.getInstance();
    final saved = preferences.getString('pawsos.sos.draft.v1');
    expect(saved, contains('Cat'));
    expect(saved, isNot(contains('location')));
    expect(find.text('Draft saved on this device • Not Sent'), findsOneWidget);
  });

  testWidgets('home layout has no rendering exceptions at supported widths', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    for (final width in [
      320.0,
      360.0,
      390.0,
      430.0,
      768.0,
      1024.0,
      1440.0,
      1920.0,
    ]) {
      final flutterErrors = <FlutterErrorDetails>[];
      final priorHandler = FlutterError.onError;
      FlutterError.onError = (details) {
        flutterErrors.add(details);
        priorHandler?.call(details);
      };
      tester.view.physicalSize = Size(width, 900);
      await tester.pumpWidget(PawSOSApp(key: ValueKey(width)));
      await tester.pumpAndSettle();
      FlutterError.onError = priorHandler;
      final exception = tester.takeException();
      final logicalSize = MediaQuery.sizeOf(
        tester.element(find.byType(PawShell)),
      );
      expect(
        exception,
        isNull,
        reason:
            'Viewport width $width, MediaQuery $logicalSize: ${flutterErrors.map((e) => e.toString()).join('\n')}',
      );
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}
