import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:karlstadgk/main.dart' show WeatherLocationCard;

const _locationChannel = MethodChannel(
  'se.karlstadgk.kgkinfo/weather_location',
);

void main() {
  testWidgets('hides the location card after background access is granted', (
    tester,
  ) async {
    var backgroundGranted = false;
    var fineGranted = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_locationChannel, (call) async {
          if (call.method == 'weatherLocationStatus') {
            return {
              'foregroundGranted': backgroundGranted,
              'fineGranted': fineGranted,
              'backgroundGranted': backgroundGranted,
              'hasSavedLocation': false,
            };
          }
          if (call.method == 'enableWeatherLocation') {
            backgroundGranted = true;
            fineGranted = true;
            return true;
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_locationChannel, null),
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: WeatherLocationCard(onLocationUpdated: _onLocationUpdated),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Väderplats'), findsOneWidget);

    await tester.tap(find.text('Aktivera plats för widgeten'));
    await tester.pumpAndSettle();

    expect(find.text('Väderplats'), findsNothing);
  });

  testWidgets('offers exact location when only approximate access is granted', (
    tester,
  ) async {
    var fineGranted = false;
    var requestedPrecision = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_locationChannel, (call) async {
          if (call.method == 'weatherLocationStatus') {
            return {
              'foregroundGranted': true,
              'fineGranted': fineGranted,
              'backgroundGranted': true,
              'hasSavedLocation': true,
            };
          }
          if (call.method == 'enableWeatherLocation') {
            requestedPrecision = true;
            fineGranted = true;
            return true;
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_locationChannel, null),
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: WeatherLocationCard(onLocationUpdated: _onLocationUpdated),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Väderwidgeten använder ungefärlig plats. Välj om du vill byta till exakt plats.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Välj platsnoggrannhet'));
    await tester.pumpAndSettle();

    expect(requestedPrecision, isTrue);
    expect(find.text('Väderplats'), findsNothing);
  });
}

void _onLocationUpdated() {}
