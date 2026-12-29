import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:karlstadgk/main.dart' show WeatherForecastCard;
import 'package:karlstadgk/weather_forecast.dart';

const _weatherChannel = MethodChannel('se.karlstadgk.kgkinfo/weather_location');

void main() {
  group('WeatherForecastParser', () {
    test('shows the current and upcoming fixed intervals', () {
      final forecast = WeatherForecastParser.parseForecast(
        jsonEncode({
          'properties': {
            'timeseries': [
              _sample(DateTime(2026, 6, 20, 6), 5, 'clearsky_day'),
              _sample(DateTime(2026, 6, 20, 9), 8, 'partlycloudy_day'),
              _sample(DateTime(2026, 6, 20, 10), 10, 'rain'),
              _sample(DateTime(2026, 6, 20, 13), 14, 'rain'),
              _sample(DateTime(2026, 6, 20, 14), 14, 'snow'),
              _sample(
                DateTime(2026, 6, 20, 17),
                17,
                'rain',
                windSpeed: 3.2,
                windGust: 6.1,
                precipitationMm: 0.4,
              ),
              _sample(
                DateTime(2026, 6, 20, 17, 30),
                17,
                'rain',
                windSpeed: 4.2,
                windGust: 8.1,
                precipitationMm: 0.85,
              ),
              _sample(DateTime(2026, 6, 20, 18), 18, 'clearsky_night'),
              _sample(DateTime(2026, 6, 20, 22), 22, 'rain'),
              _sample(DateTime(2026, 6, 21, 0), 24, 'rain'),
              _sample(DateTime(2026, 6, 21, 3), 26, 'snow'),
            ],
          },
        }),
        now: DateTime(2026, 6, 20, 15),
      );

      expect(forecast.periods.map((period) => period.label), [
        '14–18',
        '18–22',
        '22–02',
        '02–06',
      ]);
      expect(forecast.periods.map((period) => period.averageTemperatureC), [
        16,
        18,
        23,
        26,
      ]);
      expect(forecast.periods.map((period) => period.condition), [
        WeatherCondition.rain,
        WeatherCondition.clearNight,
        WeatherCondition.rain,
        WeatherCondition.snow,
      ]);
      expect(forecast.periods, hasLength(4));
      expect(forecast.periods[0].averageWindSpeedMps, 3.7);
      expect(forecast.periods[0].averageWindGustMps, 7.1);
      expect(forecast.periods[0].totalPrecipitationMm, 1.3);
      expect(forecast.periods[1].totalPrecipitationMm, isNull);
    });

    test('keeps exactly four rolling intervals at 07:00', () {
      final forecast = WeatherForecastParser.parseForecast(
        jsonEncode({
          'properties': {'timeseries': []},
        }),
        now: DateTime(2026, 6, 20, 7),
      );

      expect(forecast.periods.map((period) => period.label), [
        '06–10',
        '10–14',
        '14–18',
        '18–22',
      ]);
    });

    test('recognizes all MET/Yr weather symbol families', () {
      const symbols = [
        'clearsky',
        'fair',
        'partlycloudy',
        'cloudy',
        'fog',
        'lightrainshowers',
        'rainshowers',
        'heavyrainshowers',
        'lightrainshowersandthunder',
        'rainshowersandthunder',
        'heavyrainshowersandthunder',
        'lightsleetshowers',
        'sleetshowers',
        'heavysleetshowers',
        'lightsnowshowers',
        'snowshowers',
        'heavysnowshowers',
        'lightrain',
        'rain',
        'heavyrain',
        'lightrainandthunder',
        'rainandthunder',
        'heavyrainandthunder',
        'lightsleet',
        'sleet',
        'heavysleet',
        'lightsnow',
        'snow',
        'heavysnow',
        'snowandthunder',
        'snowshowersandthunder',
        'sleetshowersandthunder',
      ];

      for (final symbol in symbols) {
        for (final timeOfDay in ['day', 'night', 'polartwilight']) {
          final forecast = WeatherForecastParser.parseForecast(
            jsonEncode({
              'properties': {
                'timeseries': [
                  _sample(DateTime(2026, 6, 20, 6), 5, '${symbol}_$timeOfDay'),
                ],
              },
            }),
            now: DateTime(2026, 6, 20, 6),
          );

          expect(
            forecast.periods.first.condition,
            isNot(WeatherCondition.unknown),
            reason: 'MET symbol ${symbol}_$timeOfDay should be recognized',
          );
        }
      }
    });

    test('retains cached intervals by time window across midnight', () {
      final previous = WeatherForecast(
        periods: [
          WeatherPeriod(
            label: '14–18',
            averageTemperatureC: 8,
            condition: WeatherCondition.rain,
            startsAt: DateTime(2026, 6, 20, 14),
            totalPrecipitationMm: 2.4,
          ),
          WeatherPeriod(
            label: '18–22',
            averageTemperatureC: 12,
            condition: WeatherCondition.cloudy,
            startsAt: DateTime(2026, 6, 20, 18),
          ),
          WeatherPeriod(
            label: '22–02',
            averageTemperatureC: 16,
            condition: WeatherCondition.clear,
            startsAt: DateTime(2026, 6, 20, 22),
          ),
          WeatherPeriod(
            label: '02–06',
            averageTemperatureC: 14,
            condition: WeatherCondition.partlyCloudy,
            startsAt: DateTime(2026, 6, 21, 2),
          ),
        ],
        sunset: '21:42',
      );
      final latest = WeatherForecast(
        periods: [
          WeatherPeriod(
            label: '14–18',
            averageTemperatureC: null,
            condition: WeatherCondition.unknown,
            startsAt: DateTime(2026, 6, 20, 14),
          ),
          WeatherPeriod(
            label: '18–22',
            averageTemperatureC: 18,
            condition: WeatherCondition.rain,
            startsAt: DateTime(2026, 6, 20, 18),
          ),
          WeatherPeriod(
            label: '22–02',
            averageTemperatureC: null,
            condition: WeatherCondition.unknown,
            startsAt: DateTime(2026, 6, 20, 22),
          ),
          WeatherPeriod(
            label: '02–06',
            averageTemperatureC: null,
            condition: WeatherCondition.unknown,
            startsAt: DateTime(2026, 6, 21, 2),
          ),
        ],
        sunset: null,
      );
      final now = DateTime(2026, 6, 20, 17);

      final sameDay = WeatherForecastParser.mergeForDay(
        latest: latest,
        previous: previous,
        previousDate: DateTime(2026, 6, 20, 8),
        now: now,
      );
      expect(sameDay.periods.map((period) => period.averageTemperatureC), [
        8,
        18,
        16,
        14,
      ]);
      expect(sameDay.periods.map((period) => period.condition), [
        WeatherCondition.rain,
        WeatherCondition.rain,
        WeatherCondition.clear,
        WeatherCondition.partlyCloudy,
      ]);
      expect(sameDay.periods.first.totalPrecipitationMm, 2.4);
      expect(sameDay.sunset, '21:42');

      final nextDay = WeatherForecastParser.mergeForDay(
        latest: WeatherForecastParser.parseForecast(
          jsonEncode({
            'properties': {'timeseries': []},
          }),
          now: DateTime(2026, 6, 21, 1),
        ),
        previous: previous,
        previousDate: DateTime(2026, 6, 20, 8),
        now: DateTime(2026, 6, 21, 1),
      );
      expect(nextDay.periods.first.label, '22–02');
      expect(nextDay.periods.first.averageTemperatureC, 16);
      expect(nextDay.periods[1].label, '02–06');
      expect(nextDay.periods[1].averageTemperatureC, 14);
      expect(nextDay.sunset, isNull);
    });

    test('extracts the local sunset time', () {
      expect(
        WeatherForecastParser.parseSunset(
          '{"properties":{"sunset":{"time":"2026-06-20T21:42:00+02:00"}}}',
        ),
        '21:42',
      );
    });
  });

  test('service restores and persists same-day forecast history', () async {
    final previousStarts = [
      DateTime(2026, 6, 20, 14),
      DateTime(2026, 6, 20, 18),
      DateTime(2026, 6, 20, 22),
      DateTime(2026, 6, 21, 2),
    ];
    final previous = WeatherForecast(
      periods: [
        for (var index = 0; index < previousStarts.length; index++)
          WeatherPeriod(
            label: ['14–18', '18–22', '22–02', '02–06'][index],
            averageTemperatureC: 8 + index,
            condition: WeatherCondition.cloudy,
            startsAt: previousStarts[index],
          ),
      ],
      sunset: '21:00',
    );
    final savedHistory = <String?>[];
    final initialHistory = jsonEncode({
      'Karlstad GK': {
        'date': '2026-06-20',
        'sunset': previous.sunset,
        'periods': [
          for (final period in previous.periods)
            {
              'label': period.label,
              'temperature': period.averageTemperatureC,
              'condition': period.condition.name,
              'startsAt': period.startsAt!.toIso8601String(),
              'precipitation': 0.5,
            },
        ],
      },
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_weatherChannel, (call) async {
          if (call.method == 'loadWeatherForecastHistory') {
            return savedHistory.isEmpty ? initialHistory : savedHistory.last;
          }
          if (call.method == 'weatherLocationStatus') {
            return {'latitude': null, 'longitude': null};
          }
          if (call.method == 'saveWeatherForecastHistory') {
            savedHistory.add(
              (call.arguments as Map<Object?, Object?>)['history'] as String,
            );
            return null;
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_weatherChannel, null),
    );

    var requestsFail = false;
    final client = MockClient((request) async {
      if (requestsFail) return http.Response('', 503);
      if (request.url.path.endsWith('/complete')) {
        return http.Response(
          jsonEncode({
            'properties': {
              'timeseries': [
                _sample(
                  DateTime(2026, 6, 20, 14),
                  20,
                  'rain',
                  precipitationMm: 1.2,
                ),
              ],
            },
          }),
          200,
        );
      }
      return http.Response(
        '{"properties":{"sunset":{"time":"2026-06-20T21:42:00+02:00"}}}',
        200,
      );
    });
    addTearDown(client.close);
    final service = WeatherForecastService(
      client: client,
      locationChannel: _weatherChannel,
    );
    addTearDown(service.dispose);

    final bundle = await service.fetch(now: DateTime(2026, 6, 20, 17));

    expect(
      bundle.golfClub.forecast!.periods.map(
        (period) => period.averageTemperatureC,
      ),
      [20, 9, 10, 11],
    );
    expect(savedHistory, hasLength(1));
    final saved = jsonDecode(savedHistory.single!) as Map<String, dynamic>;
    final savedPeriods =
        (saved['Karlstad GK'] as Map<String, dynamic>)['periods']
            as List<dynamic>;
    expect(
      savedPeriods.map(
        (period) => (period as Map<String, dynamic>)['temperature'],
      ),
      [20, 9, 10, 11],
    );
    expect(
      savedPeriods.map(
        (period) => (period as Map<String, dynamic>)['precipitation'],
      ),
      [1.2, 0.5, 0.5, 0.5],
    );

    requestsFail = true;
    final offlineService = WeatherForecastService(
      client: client,
      locationChannel: _weatherChannel,
    );
    addTearDown(offlineService.dispose);
    final offlineBundle = await offlineService.fetch(
      now: DateTime(2026, 6, 20, 20),
    );
    expect(offlineBundle.golfClub.forecast!.periods[0].averageTemperatureC, 9);
    expect(
      offlineBundle.golfClub.errorMessage,
      contains('Kunde inte uppdatera'),
    );
  });

  test('service retries transient failures and succeeds', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_weatherChannel, (call) async {
          if (call.method == 'weatherLocationStatus') {
            return {'latitude': null, 'longitude': null};
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_weatherChannel, null),
    );

    var forecastAttempts = 0;
    var sunsetAttempts = 0;
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/complete')) {
        forecastAttempts += 1;
        if (forecastAttempts < 2) return http.Response('', 503);
        return http.Response(
          jsonEncode({
            'properties': {
              'timeseries': [_sample(DateTime(2026, 6, 20, 14), 12, 'rain')],
            },
          }),
          200,
        );
      }
      sunsetAttempts += 1;
      if (sunsetAttempts < 3) return http.Response('', 502);
      return http.Response(
        '{"properties":{"sunset":{"time":"2026-06-20T21:42:00+02:00"}}}',
        200,
      );
    });
    addTearDown(client.close);
    final service = WeatherForecastService(
      client: client,
      locationChannel: _weatherChannel,
      retryDelay: Duration.zero,
    );
    addTearDown(service.dispose);

    final bundle = await service.fetch(now: DateTime(2026, 6, 20, 15));

    expect(forecastAttempts, 2);
    expect(sunsetAttempts, 3);
    expect(bundle.golfClub.forecast!.periods[0].averageTemperatureC, 12);
    expect(bundle.golfClub.forecast!.sunset, '21:42');
    expect(bundle.golfClub.errorMessage, isNull);
  });

  test('service keeps forecast when sunset returns non-retryable error', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_weatherChannel, (call) async {
          if (call.method == 'weatherLocationStatus') {
            return {'latitude': null, 'longitude': null};
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_weatherChannel, null),
    );

    var sunsetAttempts = 0;
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/complete')) {
        return http.Response(
          jsonEncode({
            'properties': {
              'timeseries': [_sample(DateTime(2026, 6, 20, 14), 12, 'rain')],
            },
          }),
          200,
        );
      }
      sunsetAttempts += 1;
      return http.Response('', 404);
    });
    addTearDown(client.close);
    final service = WeatherForecastService(
      client: client,
      locationChannel: _weatherChannel,
      retryDelay: Duration.zero,
    );
    addTearDown(service.dispose);

    final bundle = await service.fetch(now: DateTime(2026, 6, 20, 15));

    expect(sunsetAttempts, 1);
    expect(bundle.golfClub.forecast!.periods[0].averageTemperatureC, 12);
    expect(bundle.golfClub.forecast!.sunset, isNull);
    expect(bundle.golfClub.errorMessage, isNull);
  });

  testWidgets('shows forecasts for the phone and Karlstad GK', (tester) async {
    final forecast = WeatherForecast(
      periods: [
        for (final label in WeatherForecastParser.intervalLabels.take(4))
          WeatherPeriod(
            label: label,
            averageTemperatureC: 18,
            condition: WeatherCondition.clear,
            averageWindSpeedMps: 3.4,
            averageWindGustMps: 6.7,
            totalPrecipitationMm: 1.2,
          ),
      ],
      sunset: '21:42',
    );
    final bundle = WeatherForecastBundle(
      phone: WeatherForecastResult(title: 'Din plats', forecast: forecast),
      golfClub: WeatherForecastResult(title: 'Karlstad GK', forecast: forecast),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(children: [WeatherForecastCard(bundle: bundle)]),
        ),
      ),
    );

    expect(find.text('Väderprognos'), findsOneWidget);
    expect(find.text('Din plats'), findsOneWidget);
    expect(find.text('Karlstad GK'), findsOneWidget);
    expect(find.text('06–10'), findsNWidgets(2));
    expect(find.text('Solnedgång 21:42'), findsNWidgets(2));
    expect(find.text('3.4(6.7) m/s'), findsNWidgets(8));
    expect(find.text('1.2 mm'), findsNWidgets(8));
    final windText = tester.widget<Text>(find.text('3.4(6.7) m/s').first);
    final precipitationText = tester.widget<Text>(find.text('1.2 mm').first);
    expect(windText.style?.fontSize, 9);
    expect(precipitationText.style?.fontSize, 9);
    final windTop = tester.getTopLeft(find.text('3.4(6.7) m/s').first).dy;
    final precipitationTop = tester.getTopLeft(find.text('1.2 mm').first).dy;
    expect(precipitationTop, greaterThan(windTop));
    expect(find.text('MET Norway'), findsNothing);
  });

  testWidgets('shows saved intervals when the latest forecast fails', (
    tester,
  ) async {
    final forecast = WeatherForecast(
      periods: [
        for (var index = 0; index < 4; index++)
          WeatherPeriod(
            label: WeatherForecastParser.intervalLabels[index],
            averageTemperatureC: 8 + index,
            condition: WeatherCondition.cloudy,
          ),
      ],
      sunset: '21:42',
    );
    final bundle = WeatherForecastBundle(
      phone: const WeatherForecastResult(
        title: 'Din plats',
        needsLocation: true,
      ),
      golfClub: WeatherForecastResult(
        title: 'Karlstad GK',
        forecast: forecast,
        errorMessage: 'Kunde inte uppdatera prognosen.',
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(children: [WeatherForecastCard(bundle: bundle)]),
        ),
      ),
    );

    expect(find.text('Kunde inte uppdatera prognosen.'), findsOneWidget);
    expect(find.text('8°C'), findsOneWidget);
    expect(find.text('Solnedgång 21:42'), findsOneWidget);
  });

  testWidgets('offers a location refresh when no phone position is saved', (
    tester,
  ) async {
    var requestedLocation = false;
    final bundle = WeatherForecastBundle(
      phone: const WeatherForecastResult(
        title: 'Din plats',
        needsLocation: true,
      ),
      golfClub: const WeatherForecastResult(title: 'Karlstad GK'),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              WeatherForecastCard(
                bundle: bundle,
                onRequestPhoneLocation: () => requestedLocation = true,
              ),
            ],
          ),
        ),
      ),
    );

    expect(
      find.text('Telefonens plats har inte sparats ännu.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Uppdatera telefonens plats'));
    expect(requestedLocation, isTrue);
  });
}

Map<String, Object> _sample(
  DateTime localTime,
  double temperature,
  String symbol, {
  double? windSpeed,
  double? windGust,
  double? precipitationMm,
}) => {
  'time': localTime.toUtc().toIso8601String(),
  'data': {
    'instant': {
      'details': {
        'air_temperature': temperature,
        'wind_speed': windSpeed,
        'wind_speed_of_gust': windGust,
      },
    },
    'next_1_hours': {
      'summary': {'symbol_code': symbol},
      if (precipitationMm != null)
        'details': {'precipitation_amount': precipitationMm},
    },
  },
};
