import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

class WeatherCoordinates {
  const WeatherCoordinates(this.latitude, this.longitude);

  final double latitude;
  final double longitude;
}

enum WeatherCondition {
  unknown,
  clear,
  clearNight,
  partlyCloudy,
  cloudy,
  fog,
  rain,
  sleet,
  snow,
  thunder,
}

class WeatherPeriod {
  const WeatherPeriod({
    required this.label,
    required this.averageTemperatureC,
    required this.condition,
    this.startsAt,
    this.averageWindSpeedMps,
    this.averageWindGustMps,
    this.totalPrecipitationMm,
  });

  final String label;
  final int? averageTemperatureC;
  final WeatherCondition condition;
  final DateTime? startsAt;
  final double? averageWindSpeedMps;
  final double? averageWindGustMps;
  final double? totalPrecipitationMm;
}

class WeatherForecast {
  const WeatherForecast({required this.periods, required this.sunset});

  final List<WeatherPeriod> periods;
  final String? sunset;
}

class WeatherForecastResult {
  const WeatherForecastResult({
    required this.title,
    this.forecast,
    this.errorMessage,
    this.needsLocation = false,
  });

  final String title;
  final WeatherForecast? forecast;
  final String? errorMessage;
  final bool needsLocation;
}

class WeatherForecastBundle {
  const WeatherForecastBundle({required this.phone, required this.golfClub});

  final WeatherForecastResult phone;
  final WeatherForecastResult golfClub;
}

class WeatherForecastParser {
  static const intervalLabels = [
    '06–10',
    '10–14',
    '14–18',
    '18–22',
    '22–02',
    '02–06',
  ];

  static WeatherForecast mergeForDay({
    required WeatherForecast latest,
    required WeatherForecast? previous,
    required DateTime now,
    required DateTime? previousDate,
  }) {
    final previousByStart = {
      for (final period in previous?.periods ?? <WeatherPeriod>[])
        if (period.startsAt != null)
          period.startsAt!.millisecondsSinceEpoch: period,
    };
    return WeatherForecast(
      periods: latest.periods.map((currentPeriod) {
        final previousPeriod = currentPeriod.startsAt == null
            ? null
            : previousByStart[currentPeriod.startsAt!.millisecondsSinceEpoch];
        if (previousPeriod == null ||
            currentPeriod.averageTemperatureC == null) {
          return previousPeriod ?? currentPeriod;
        }
        return WeatherPeriod(
          label: currentPeriod.label,
          startsAt: currentPeriod.startsAt,
          averageTemperatureC: currentPeriod.averageTemperatureC,
          condition: currentPeriod.condition == WeatherCondition.unknown
              ? previousPeriod.condition
              : currentPeriod.condition,
          averageWindSpeedMps:
              currentPeriod.averageWindSpeedMps ??
              previousPeriod.averageWindSpeedMps,
          averageWindGustMps:
              currentPeriod.averageWindGustMps ??
              previousPeriod.averageWindGustMps,
          totalPrecipitationMm:
              currentPeriod.totalPrecipitationMm ??
              previousPeriod.totalPrecipitationMm,
        );
      }).toList(),
      sunset:
          latest.sunset ??
          (previousDate != null &&
                  previous != null &&
                  _sameLocalDate(previousDate, now)
              ? previous.sunset
              : null),
    );
  }

  static WeatherForecast emptyForecastFor(DateTime now) {
    final periods = _forecastWindows(now)
        .map(
          (window) => WeatherPeriod(
            label: _labelFor(window.startsAt),
            averageTemperatureC: null,
            condition: WeatherCondition.unknown,
            startsAt: window.startsAt,
          ),
        )
        .toList();
    return WeatherForecast(periods: periods, sunset: null);
  }

  static WeatherForecast parseForecast(
    String responseBody, {
    required DateTime now,
  }) {
    final root = jsonDecode(responseBody) as Map<String, dynamic>;
    final properties = root['properties'] as Map<String, dynamic>;
    final timeseries = properties['timeseries'] as List<dynamic>;
    final windows = _forecastWindows(now);
    final samples = <_WeatherSample>[];

    for (final item in timeseries) {
      final entry = item as Map<String, dynamic>;
      final localTime = DateTime.parse(entry['time'] as String).toLocal();
      final periodIndex = windows.indexWhere(
        (window) =>
            !localTime.isBefore(window.startsAt) &&
            localTime.isBefore(window.endsAt),
      );
      if (periodIndex < 0) continue;

      final data = entry['data'] as Map<String, dynamic>;
      final instant = data['instant'] as Map<String, dynamic>?;
      final details = instant?['details'] as Map<String, dynamic>?;
      final temperature = details?['air_temperature'];
      if (temperature is! num) continue;
      final windSpeed = details?['wind_speed'];
      final windGust = details?['wind_speed_of_gust'];
      final next1Hours = data['next_1_hours'] as Map<String, dynamic>?;
      final next1HoursDetails = next1Hours?['details'] as Map<String, dynamic>?;
      final precipitation = next1HoursDetails?['precipitation_amount'];

      samples.add(
        _WeatherSample(
          periodIndex: periodIndex,
          temperatureC: temperature.toDouble(),
          condition: _conditionFor(_symbolCode(data)),
          windSpeedMps: windSpeed is num ? windSpeed.toDouble() : null,
          windGustMps: windGust is num ? windGust.toDouble() : null,
          precipitationMm: precipitation is num
              ? precipitation.toDouble()
              : null,
        ),
      );
    }

    final periods = List<WeatherPeriod>.generate(windows.length, (index) {
      final intervalSamples = samples
          .where((sample) => sample.periodIndex == index)
          .toList();
      final average = intervalSamples
          .map((sample) => sample.temperatureC)
          .average
          .roundOrNull;
      final condition = _mostCommonCondition(intervalSamples);
      final startsAt = windows[index].startsAt;
      final averageWindSpeed = intervalSamples
          .map((sample) => sample.windSpeedMps)
          .whereType<double>()
          .average;
      final averageWindGust = intervalSamples
          .map((sample) => sample.windGustMps)
          .whereType<double>()
          .average;
      final precipitationValues = intervalSamples
          .map((sample) => sample.precipitationMm)
          .whereType<double>()
          .toList();
      final totalPrecipitation = precipitationValues.isEmpty
          ? null
          : (precipitationValues.reduce((a, b) => a + b) * 10).round() / 10;
      return WeatherPeriod(
        label: _labelFor(startsAt),
        averageTemperatureC: average,
        condition: condition,
        startsAt: startsAt,
        averageWindSpeedMps: averageWindSpeed.isFinite
            ? (averageWindSpeed * 10).round() / 10
            : null,
        averageWindGustMps: averageWindGust.isFinite
            ? (averageWindGust * 10).round() / 10
            : null,
        totalPrecipitationMm: totalPrecipitation,
      );
    });

    return WeatherForecast(periods: periods, sunset: null);
  }

  static List<_WeatherWindow> _forecastWindows(DateTime now) {
    final start = switch (now.hour) {
      < 2 => DateTime(now.year, now.month, now.day - 1, 22),
      < 6 => DateTime(now.year, now.month, now.day, 2),
      < 10 => DateTime(now.year, now.month, now.day, 6),
      < 14 => DateTime(now.year, now.month, now.day, 10),
      < 18 => DateTime(now.year, now.month, now.day, 14),
      < 22 => DateTime(now.year, now.month, now.day, 18),
      _ => DateTime(now.year, now.month, now.day, 22),
    };
    final windows = <_WeatherWindow>[];
    var windowStart = start;
    for (var index = 0; index < 4; index++) {
      final windowEnd = DateTime(
        windowStart.year,
        windowStart.month,
        windowStart.day,
        windowStart.hour + 4,
      );
      windows.add(_WeatherWindow(windowStart, windowEnd));
      windowStart = windowEnd;
    }
    return windows;
  }

  static String _labelFor(DateTime start) {
    final endHour = (start.hour + 4) % 24;
    return '${start.hour.toString().padLeft(2, '0')}–'
        '${endHour.toString().padLeft(2, '0')}';
  }

  static String? parseSunset(String responseBody) {
    final root = jsonDecode(responseBody) as Map<String, dynamic>;
    final properties = root['properties'] as Map<String, dynamic>?;
    final sunset = properties?['sunset'] as Map<String, dynamic>?;
    final time = sunset?['time'] as String?;
    if (time == null) return null;
    final localTime = time.split('T').last;
    return localTime.length >= 5 ? localTime.substring(0, 5) : null;
  }

  static String? _symbolCode(Map<String, dynamic> data) {
    for (final period in ['next_1_hours', 'next_6_hours', 'next_12_hours']) {
      final summary =
          (data[period] as Map<String, dynamic>?)?['summary']
              as Map<String, dynamic>?;
      final symbol = summary?['symbol_code'] as String?;
      if (symbol != null && symbol.isNotEmpty) return symbol;
    }
    return null;
  }

  static WeatherCondition _conditionFor(String? symbol) {
    final code = symbol?.toLowerCase();
    if (code == null) return WeatherCondition.unknown;
    if (code.contains('thunder')) return WeatherCondition.thunder;
    if (code.contains('snow')) return WeatherCondition.snow;
    if (code.contains('sleet')) return WeatherCondition.sleet;
    if (code.contains('rain')) return WeatherCondition.rain;
    if (code.contains('fog')) return WeatherCondition.fog;
    if (code.contains('partlycloudy')) return WeatherCondition.partlyCloudy;
    if (code.contains('cloudy')) return WeatherCondition.cloudy;
    if (code.contains('clearsky') && code.contains('night')) {
      return WeatherCondition.clearNight;
    }
    if (code.contains('clearsky')) return WeatherCondition.clear;
    if (code.contains('fair')) return WeatherCondition.partlyCloudy;
    return WeatherCondition.unknown;
  }

  static WeatherCondition _mostCommonCondition(List<_WeatherSample> samples) {
    final counts = <WeatherCondition, int>{};
    for (final sample in samples) {
      counts.update(sample.condition, (count) => count + 1, ifAbsent: () => 1);
    }
    var mostCommon = WeatherCondition.unknown;
    var highestCount = 0;
    for (final entry in counts.entries) {
      if (entry.value > highestCount ||
          (entry.value == highestCount &&
              _severity(entry.key) > _severity(mostCommon))) {
        mostCommon = entry.key;
        highestCount = entry.value;
      }
    }
    return mostCommon;
  }

  static int _severity(WeatherCondition condition) => switch (condition) {
    WeatherCondition.unknown => 0,
    WeatherCondition.clear => 1,
    WeatherCondition.clearNight => 1,
    WeatherCondition.partlyCloudy => 2,
    WeatherCondition.cloudy => 3,
    WeatherCondition.fog => 4,
    WeatherCondition.rain => 5,
    WeatherCondition.sleet => 6,
    WeatherCondition.snow => 7,
    WeatherCondition.thunder => 8,
  };
}

class WeatherForecastService {
  WeatherForecastService({
    http.Client? client,
    MethodChannel? locationChannel,
    int maxAttempts = 3,
    this._retryDelay = const Duration(milliseconds: 300),
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null,
       _locationChannel =
           locationChannel ??
           const MethodChannel('se.karlstadgk.kgkinfo/weather_location'),
       _maxAttempts = maxAttempts < 1 ? 1 : maxAttempts;

  static const _golfClubCoordinates = WeatherCoordinates(59.4145, 13.4471);
  static const _userAgent = 'KGKInfo/1.0 github.com/ostromgren/kgk-info';
  static const _requestTimeout = Duration(seconds: 8);
  static const _cacheDuration = Duration(hours: 1);

  final http.Client _client;
  final bool _ownsClient;
  final MethodChannel _locationChannel;
  final int _maxAttempts;
  final Duration _retryDelay;
  final Map<Uri, ({String body, DateTime expiresAt})> _cache = {};
  final Map<String, ({DateTime date, WeatherForecast forecast})>
  _dailyForecasts = {};
  Future<void>? _historyLoad;

  Future<WeatherForecastBundle> fetch({DateTime? now}) async {
    final requestedAt = now ?? DateTime.now();
    await (_historyLoad ??= _loadForecastHistory());
    final results = await Future.wait([
      _fetchPhoneLocation(requestedAt),
      _fetchLocation('Karlstad GK', _golfClubCoordinates, requestedAt),
    ]);
    return WeatherForecastBundle(phone: results[0], golfClub: results[1]);
  }

  void dispose() {
    if (_ownsClient) _client.close();
  }

  Future<void> _loadForecastHistory() async {
    try {
      final encoded = await _locationChannel.invokeMethod<String>(
        'loadWeatherForecastHistory',
      );
      if (encoded == null) return;
      final decoded = jsonDecode(encoded);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Weather history must be a JSON object.');
      }
      for (final entry in decoded.entries) {
        final value = entry.value;
        if (value is! Map<String, dynamic>) continue;
        final date = DateTime.tryParse(value['date'] as String? ?? '');
        final periodsJson = value['periods'];
        if (date == null || periodsJson is! List<dynamic>) continue;
        final periods = periodsJson
            .whereType<Map<String, dynamic>>()
            .where(
              (period) =>
                  DateTime.tryParse(period['startsAt'] as String? ?? '') !=
                  null,
            )
            .map(
              (period) => WeatherPeriod(
                label: period['label'] as String,
                averageTemperatureC: period['temperature'] as int?,
                condition: WeatherCondition.values.firstWhere(
                  (condition) => condition.name == period['condition'],
                  orElse: () => WeatherCondition.unknown,
                ),
                startsAt: DateTime.parse(period['startsAt'] as String),
                averageWindSpeedMps: (period['windSpeed'] as num?)?.toDouble(),
                averageWindGustMps: (period['windGust'] as num?)?.toDouble(),
                totalPrecipitationMm: (period['precipitation'] as num?)
                    ?.toDouble(),
              ),
            )
            .toList();
        if (periods.isEmpty) continue;
        _dailyForecasts[entry.key] = (
          date: date,
          forecast: WeatherForecast(
            periods: periods,
            sunset: value['sunset'] as String?,
          ),
        );
      }
    } on MissingPluginException {
      debugPrint('Weather history storage is not available on this platform.');
    } on PlatformException catch (error) {
      debugPrint('Could not load saved weather history: ${error.message}');
    } on FormatException catch (error) {
      debugPrint('Saved weather history is invalid: $error');
    } on TypeError catch (error) {
      debugPrint('Saved weather history has invalid fields: $error');
    }
  }

  Future<void> _saveForecastHistory() async {
    final history = jsonEncode({
      for (final entry in _dailyForecasts.entries)
        entry.key: {
          'date':
              '${entry.value.date.year.toString().padLeft(4, '0')}-'
              '${entry.value.date.month.toString().padLeft(2, '0')}-'
              '${entry.value.date.day.toString().padLeft(2, '0')}',
          'sunset': entry.value.forecast.sunset,
          'periods': [
            for (final period in entry.value.forecast.periods)
              {
                'label': period.label,
                'temperature': period.averageTemperatureC,
                'condition': period.condition.name,
                'startsAt': period.startsAt?.toIso8601String(),
                'windSpeed': period.averageWindSpeedMps,
                'windGust': period.averageWindGustMps,
                'precipitation': period.totalPrecipitationMm,
              },
          ],
        },
    });
    try {
      await _locationChannel.invokeMethod<void>('saveWeatherForecastHistory', {
        'history': history,
      });
    } on MissingPluginException {
      debugPrint('Weather history storage is not available on this platform.');
    } on PlatformException catch (error) {
      debugPrint('Could not save weather history: ${error.message}');
    }
  }

  Future<WeatherForecastResult> _fetchPhoneLocation(DateTime now) async {
    try {
      final status = await _locationChannel.invokeMapMethod<String, dynamic>(
        'weatherLocationStatus',
      );
      final latitude = (status?['latitude'] as num?)?.toDouble();
      final longitude = (status?['longitude'] as num?)?.toDouble();
      if (latitude == null || longitude == null) {
        return const WeatherForecastResult(
          title: 'Din plats',
          needsLocation: true,
        );
      }
      return await _fetchLocation(
        'Din plats',
        WeatherCoordinates(latitude, longitude),
        now,
      );
    } on Exception catch (error) {
      return WeatherForecastResult(
        title: 'Din plats',
        errorMessage: 'Kunde inte läsa telefonens plats: $error',
      );
    }
  }

  Future<WeatherForecastResult> _fetchLocation(
    String title,
    WeatherCoordinates coordinates,
    DateTime now,
  ) async {
    try {
      final forecastUri = _forecastUri(coordinates);
      final sunsetUri = _sunsetUri(coordinates, now);
      String? forecastBody;
      String? sunsetBody;
      Object? forecastError;
      Object? sunsetError;
      await Future.wait([
        _getJson(forecastUri)
            .then<void>((value) => forecastBody = value)
            .catchError((Object error) {
              forecastError = error;
            }),
        _getJson(sunsetUri)
            .then<void>((value) => sunsetBody = value)
            .catchError((Object error) {
              sunsetError = error;
            }),
      ]);
      if (forecastBody == null && sunsetBody == null) {
        throw forecastError ??
            sunsetError ??
            Exception('Kunde inte hämta väderdata.');
      }
      final parsed = forecastBody != null
          ? WeatherForecastParser.parseForecast(forecastBody!, now: now)
          : WeatherForecastParser.emptyForecastFor(now);
      final sunset = sunsetBody != null
          ? WeatherForecastParser.parseSunset(sunsetBody!)
          : null;
      final cached = _dailyForecasts[title];
      final forecast = WeatherForecastParser.mergeForDay(
        latest: WeatherForecast(periods: parsed.periods, sunset: sunset),
        previous: cached?.forecast,
        previousDate: cached?.date,
        now: now,
      );
      _dailyForecasts[title] = (date: now, forecast: forecast);
      await _saveForecastHistory();
      return WeatherForecastResult(
        title: title,
        forecast: forecast,
        errorMessage: forecastError != null
            ? 'Kunde inte uppdatera prognosen: $forecastError'
            : null,
      );
    } on Exception catch (error) {
      final cached = _dailyForecasts[title];
      if (cached != null) {
        final forecast = WeatherForecastParser.mergeForDay(
          latest: WeatherForecastParser.emptyForecastFor(now),
          previous: cached.forecast,
          previousDate: cached.date,
          now: now,
        );
        return WeatherForecastResult(
          title: title,
          forecast: forecast,
          errorMessage: 'Kunde inte uppdatera prognosen: $error',
        );
      }
      return WeatherForecastResult(
        title: title,
        errorMessage: 'Kunde inte hämta prognosen: $error',
      );
    }
  }

  Future<String> _getJson(Uri uri) async {
    final now = DateTime.now();
    final cached = _cache[uri];
    if (cached != null && now.isBefore(cached.expiresAt)) return cached.body;

    Object? lastError;
    for (var attempt = 1; attempt <= _maxAttempts; attempt++) {
      http.Response response;
      try {
        response = await _client
            .get(
              uri,
              headers: const {
                'User-Agent': _userAgent,
                'Accept': 'application/json',
              },
            )
            .timeout(_requestTimeout);
      } on TimeoutException catch (error) {
        if (attempt >= _maxAttempts) rethrow;
        lastError = error;
        if (_retryDelay > Duration.zero) {
          await Future<void>.delayed(_retryDelay * attempt);
        }
        continue;
      } on http.ClientException catch (error) {
        if (attempt >= _maxAttempts) rethrow;
        lastError = error;
        if (_retryDelay > Duration.zero) {
          await Future<void>.delayed(_retryDelay * attempt);
        }
        continue;
      }
      if (response.statusCode == 200 || response.statusCode == 203) {
        _cache[uri] = (
          body: response.body,
          expiresAt: DateTime.now().add(_cacheDuration),
        );
        return response.body;
      }
      final error = http.ClientException(
        'MET Norway svarade med HTTP ${response.statusCode}.',
        uri,
      );
      if (!_isRetryableStatus(response.statusCode) || attempt >= _maxAttempts) {
        throw error;
      }
      lastError = error;
      if (_retryDelay > Duration.zero) {
        await Future<void>.delayed(_retryDelay * attempt);
      }
    }
    throw lastError!;
  }

  static bool _isRetryableStatus(int statusCode) =>
      statusCode == 408 ||
      statusCode == 429 ||
      (statusCode >= 500 && statusCode <= 504);

  static Uri _forecastUri(WeatherCoordinates coordinates) =>
      Uri.https('api.met.no', '/weatherapi/locationforecast/2.0/complete', {
        'lat': coordinates.latitude.toStringAsFixed(4),
        'lon': coordinates.longitude.toStringAsFixed(4),
      });

  static Uri _sunsetUri(WeatherCoordinates coordinates, DateTime now) {
    final localNoon = DateTime(now.year, now.month, now.day, 12);
    final offset = localNoon.timeZoneOffset;
    final offsetText =
        '${offset.isNegative ? '-' : '+'}'
        '${offset.inHours.abs().toString().padLeft(2, '0')}:'
        '${(offset.inMinutes.abs() % 60).toString().padLeft(2, '0')}';
    final date =
        '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
    return Uri.https('api.met.no', '/weatherapi/sunrise/3.0/sun', {
      'lat': coordinates.latitude.toStringAsFixed(4),
      'lon': coordinates.longitude.toStringAsFixed(4),
      'date': date,
      'offset': offsetText,
    });
  }
}

class _WeatherWindow {
  const _WeatherWindow(this.startsAt, this.endsAt);

  final DateTime startsAt;
  final DateTime endsAt;
}

class _WeatherSample {
  const _WeatherSample({
    required this.periodIndex,
    required this.temperatureC,
    required this.condition,
    required this.windSpeedMps,
    required this.windGustMps,
    required this.precipitationMm,
  });

  final int periodIndex;
  final double temperatureC;
  final WeatherCondition condition;
  final double? windSpeedMps;
  final double? windGustMps;
  final double? precipitationMm;
}

bool _sameLocalDate(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

extension on Iterable<double> {
  double get average {
    final values = toList();
    if (values.isEmpty) return double.nan;
    return values.reduce((a, b) => a + b) / values.length;
  }
}

extension on double {
  int? get roundOrNull => isFinite ? round() : null;
}
