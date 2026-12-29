import 'dart:async';

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'golf_data.dart';
import 'golf_data_service.dart';
import 'weather_forecast.dart';

const _forest = Color(0xFF004542);
const _weekdays = ['Mån', 'Tis', 'Ons', 'Tor', 'Fre', 'Lör', 'Sön'];
const _weatherLocationChannel = MethodChannel(
  'se.karlstadgk.kgkinfo/weather_location',
);

void main() {
  runApp(const KarlstadGolfApp());
}

class KarlstadGolfApp extends StatelessWidget {
  const KarlstadGolfApp({super.key});

  @override
  Widget build(BuildContext context) {
    return DynamicColorBuilder(
      builder: (lightDynamic, darkDynamic) {
        final lightScheme =
            lightDynamic ??
            ColorScheme.fromSeed(
              seedColor: _forest,
              brightness: Brightness.light,
            );
        final darkScheme =
            darkDynamic ??
            ColorScheme.fromSeed(
              seedColor: _forest,
              brightness: Brightness.dark,
            );
        return MaterialApp(
          title: 'KGK Info',
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            colorScheme: lightScheme,
            scaffoldBackgroundColor: lightScheme.surface,
            cardTheme: CardThemeData(
              color: lightScheme.surfaceContainerLow,
              elevation: 1,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
            ),
            appBarTheme: AppBarTheme(
              backgroundColor: lightScheme.surface,
              foregroundColor: lightScheme.onSurface,
            ),
            useMaterial3: true,
          ),
          darkTheme: ThemeData(
            colorScheme: darkScheme,
            scaffoldBackgroundColor: darkScheme.surface,
            cardTheme: CardThemeData(
              color: darkScheme.surfaceContainerLow,
              elevation: 1,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
            ),
            appBarTheme: AppBarTheme(
              backgroundColor: darkScheme.surface,
              foregroundColor: darkScheme.onSurface,
            ),
            useMaterial3: true,
          ),
          themeMode: ThemeMode.system,
          home: const GolfHomePage(),
        );
      },
    );
  }
}

class GolfHomePage extends StatefulWidget {
  const GolfHomePage({super.key});

  @override
  State<GolfHomePage> createState() => _GolfHomePageState();
}

class _GolfHomePageState extends State<GolfHomePage> {
  final _service = GolfDataService();
  final _weatherService = WeatherForecastService();
  GolfData? _data;
  Object? _error;
  bool _isRefreshing = false;
  bool _isRequestingPhoneLocation = false;
  String? _phoneLocationError;
  late Future<WeatherForecastBundle> _weatherFuture;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  @override
  void dispose() {
    _weatherService.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_isRefreshing) return;
    setState(() {
      _isRefreshing = true;
      _error = null;
      _weatherFuture = _weatherService.fetch();
    });
    try {
      final data = await _service.fetch();
      if (mounted) setState(() => _data = data);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _isRefreshing = false);
    }
  }

  void _refreshWeather() {
    if (!mounted) return;
    setState(() => _weatherFuture = _weatherService.fetch());
  }

  Future<void> _requestPhoneLocation() async {
    if (_isRequestingPhoneLocation) return;
    setState(() {
      _isRequestingPhoneLocation = true;
      _phoneLocationError = null;
    });
    try {
      final enabled = await _weatherLocationChannel.invokeMethod<bool>(
        'enableWeatherLocation',
      );
      if (!mounted) return;
      if (enabled == true) {
        _refreshWeather();
      } else {
        setState(
          () => _phoneLocationError = 'Ingen plats kunde hämtas. Kontrollera att platstjänsterna är på.',
        );
      }
    } on MissingPluginException {
      if (mounted) {
        setState(
          () => _phoneLocationError =
              'Platsinställningar är bara tillgängliga på Android.',
        );
      }
    } on PlatformException catch (error) {
      if (mounted) {
        setState(
          () => _phoneLocationError =
              'Kunde inte uppdatera platsen: ${error.message}',
        );
      }
    } finally {
      if (mounted) setState(() => _isRequestingPhoneLocation = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return Scaffold(
      appBar: AppBar(
        title: const Text('KGK Info'),
        actions: [
          IconButton(
            onPressed: _isRefreshing ? null : _refresh,
            tooltip: 'Uppdatera',
            icon: _isRefreshing
                ? SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  )
                : const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (data != null) ...[
            Text(
              'Uppdaterad ${_formatTime(data.updatedAt)}',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            _WidgetPreview(data: data),
            if (_error != null) ...[
              const SizedBox(height: 12),
              _LoadError(message: _error.toString()),
            ],
          ] else if (_isRefreshing) ...[
            const SizedBox(height: 90),
            const Center(child: CircularProgressIndicator()),
            const SizedBox(height: 16),
            const Text(
              'Hämtar banstatus och shopens öppettider…',
              textAlign: TextAlign.center,
            ),
          ] else ...[
            _LoadError(message: _error?.toString() ?? 'Okänt fel'),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _refresh,
              icon: const Icon(Icons.refresh),
              label: const Text('Försök igen'),
            ),
          ],
          const SizedBox(height: 12),
          FutureBuilder<WeatherForecastBundle>(
            future: _weatherFuture,
            builder: (context, snapshot) => WeatherForecastCard(
              bundle: snapshot.data,
              loading:
                  snapshot.connectionState == ConnectionState.waiting &&
                  snapshot.data == null,
              errorMessage: snapshot.error?.toString(),
              phoneLocationError: _phoneLocationError,
              isRequestingPhoneLocation: _isRequestingPhoneLocation,
              onRequestPhoneLocation: _requestPhoneLocation,
            ),
          ),
          WeatherLocationCard(onLocationUpdated: _refreshWeather),
          const SizedBox(height: 28),
          const _WidgetInstructions(),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              'Licens: api.met.no/license_data.html',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

class WeatherForecastCard extends StatelessWidget {
  const WeatherForecastCard({
    super.key,
    this.bundle,
    this.loading = false,
    this.errorMessage,
    this.phoneLocationError,
    this.isRequestingPhoneLocation = false,
    this.onRequestPhoneLocation,
  });

  final WeatherForecastBundle? bundle;
  final bool loading;
  final String? errorMessage;
  final String? phoneLocationError;
  final bool isRequestingPhoneLocation;
  final VoidCallback? onRequestPhoneLocation;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.cloud_outlined,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  'Väderprognos',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (loading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: CircularProgressIndicator(),
                ),
              )
            else if (errorMessage != null)
              Text(
                'Kunde inte hämta väderprognosen: $errorMessage',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              )
            else if (bundle != null) ...[
              _WeatherLocationForecast(
                result: bundle!.phone,
                errorMessage: phoneLocationError,
                isRequestingLocation: isRequestingPhoneLocation,
                onRequestLocation: onRequestPhoneLocation,
              ),
              const Divider(height: 24),
              _WeatherLocationForecast(result: bundle!.golfClub),
            ],
          ],
        ),
      ),
    );
  }
}

class _WeatherLocationForecast extends StatelessWidget {
  const _WeatherLocationForecast({
    required this.result,
    this.errorMessage,
    this.isRequestingLocation = false,
    this.onRequestLocation,
  });

  final WeatherForecastResult result;
  final String? errorMessage;
  final bool isRequestingLocation;
  final VoidCallback? onRequestLocation;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final forecast = result.forecast;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(result.title, style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        if (result.needsLocation) ...[
          Text(
            errorMessage ?? 'Telefonens plats har inte sparats ännu.',
            style: theme.textTheme.bodySmall,
          ),
          if (onRequestLocation != null) ...[
            const SizedBox(height: 4),
            TextButton.icon(
              onPressed: isRequestingLocation ? null : onRequestLocation,
              icon: isRequestingLocation
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.my_location),
              label: Text(
                isRequestingLocation
                    ? 'Hämtar plats…'
                    : 'Uppdatera telefonens plats',
              ),
            ),
          ],
        ] else ...[
          if (result.errorMessage != null)
            Text(
              result.errorMessage!,
              style: TextStyle(color: theme.colorScheme.error),
            ),
          if (forecast != null) ...[
            if (result.errorMessage != null) const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, constraints) {
                final itemWidth = constraints.maxWidth / 4;
                return Wrap(
                  runSpacing: 8,
                  children: [
                    for (final period in forecast.periods.take(4))
                      SizedBox(
                        width: itemWidth,
                        child: _WeatherPeriodView(period: period),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.nights_stay_outlined, size: 18),
                const SizedBox(width: 6),
                Text('Solnedgång ${forecast.sunset ?? '–'}'),
              ],
            ),
          ],
        ],
      ],
    );
  }
}

class _WeatherPeriodView extends StatelessWidget {
  const _WeatherPeriodView({required this.period});

  final WeatherPeriod period;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final detailStyle = theme.textTheme.bodySmall?.copyWith(fontSize: 9);
    return Column(
      children: [
        Text(period.label, style: theme.textTheme.bodySmall),
        const SizedBox(height: 4),
        Icon(
          _weatherIcon(period.condition),
          size: 22,
          semanticLabel: _weatherConditionLabel(period.condition),
        ),
        const SizedBox(height: 2),
        Text(
          period.averageTemperatureC == null
              ? '–'
              : '${period.averageTemperatureC}°C',
          style: theme.textTheme.titleSmall,
        ),
        if (period.averageWindSpeedMps != null ||
            period.averageWindGustMps != null)
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '${period.averageWindSpeedMps?.toStringAsFixed(1) ?? '–'}'
              '(${period.averageWindGustMps?.toStringAsFixed(1) ?? '–'}) m/s',
              style: detailStyle,
              textAlign: TextAlign.center,
              maxLines: 1,
            ),
          ),
        if (period.totalPrecipitationMm != null) ...[
          if (period.averageWindSpeedMps != null ||
              period.averageWindGustMps != null)
            const SizedBox(height: 1),
          Text(
            '${period.totalPrecipitationMm!.toStringAsFixed(1)} mm',
            style: detailStyle,
            textAlign: TextAlign.center,
            maxLines: 1,
          ),
        ],
      ],
    );
  }
}

IconData _weatherIcon(WeatherCondition condition) => switch (condition) {
  WeatherCondition.unknown => Icons.help_outline,
  WeatherCondition.clear => Icons.wb_sunny_outlined,
  WeatherCondition.clearNight => Icons.nights_stay_outlined,
  WeatherCondition.partlyCloudy => Icons.wb_cloudy_outlined,
  WeatherCondition.cloudy => Icons.cloud_outlined,
  WeatherCondition.fog => Icons.blur_on,
  WeatherCondition.rain => Icons.umbrella_outlined,
  WeatherCondition.sleet => Icons.ac_unit,
  WeatherCondition.snow => Icons.ac_unit,
  WeatherCondition.thunder => Icons.flash_on,
};

String _weatherConditionLabel(WeatherCondition condition) =>
    switch (condition) {
      WeatherCondition.unknown => 'Okänt väder',
      WeatherCondition.clear => 'Klart',
      WeatherCondition.clearNight => 'Klart',
      WeatherCondition.partlyCloudy => 'Delvis molnigt',
      WeatherCondition.cloudy => 'Molnigt',
      WeatherCondition.fog => 'Dimma',
      WeatherCondition.rain => 'Regn',
      WeatherCondition.sleet => 'Slask',
      WeatherCondition.snow => 'Snö',
      WeatherCondition.thunder => 'Åska',
    };

class _WidgetPreview extends StatelessWidget {
  const _WidgetPreview({required this.data});

  final GolfData data;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 14, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'KARLSTAD GK',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: colors.primary,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                    ),
                  ),
                ),
                Text(
                  _swedishDate(data.updatedAt),
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _CourseRow(label: 'DAGENS 18', value: data.today18),
            const _WidgetDivider(),
            _CourseRow(label: 'DAGENS 9', value: data.today9),
            const _WidgetDivider(),
            const SizedBox(height: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.storefront_outlined,
                      color: colors.primary,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'SHOPENS ÖPPETTIDER',
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                for (var index = 0; index < _weekdays.length; index++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 1),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 42,
                          child: Text(
                            _weekdays[index],
                            style: TextStyle(
                              color: colors.onSurfaceVariant,
                              fontSize: 11,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            data.weeklyShopHours[index],
                            style: TextStyle(
                              color: colors.onSurface,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CourseRow extends StatelessWidget {
  const _CourseRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          SizedBox(
            width: 88,
            child: Text(
              label,
              style: TextStyle(
                color: colors.onSurfaceVariant,
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.onSurface,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WidgetDivider extends StatelessWidget {
  const _WidgetDivider();

  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 1,
      color: Theme.of(context).colorScheme.outlineVariant,
    );
  }
}

class _WidgetInstructions extends StatelessWidget {
  const _WidgetInstructions();

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Lägg till widgeten',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            const Text(
              'Håll in på hemskärmen, välj Widgetar och lägg till KGK Info. '
              'Vädret hämtas ungefär varje timme och kan uppdateras när telefonen flyttas cirka 1 km. '
              'Banstatus och shopens öppettider hämtas kl. 07 och 09.',
            ),
          ],
        ),
      ),
    );
  }
}

class WeatherLocationCard extends StatefulWidget {
  const WeatherLocationCard({super.key, required this.onLocationUpdated});

  final VoidCallback onLocationUpdated;

  @override
  State<WeatherLocationCard> createState() => _WeatherLocationCardState();
}

class _WeatherLocationCardState extends State<WeatherLocationCard>
    with WidgetsBindingObserver {
  bool _isLoading = false;
  bool _backgroundPermissionGranted = false;
  bool _fineLocationGranted = false;
  bool _hasSavedLocation = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_loadStatus());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_loadStatus());
  }

  Future<void> _loadStatus() async {
    try {
      final status = await _weatherLocationChannel
          .invokeMapMethod<String, dynamic>('weatherLocationStatus');
      if (!mounted) return;
      setState(() {
        _backgroundPermissionGranted = status?['backgroundGranted'] == true;
        _fineLocationGranted = status?['fineGranted'] == true;
        _hasSavedLocation = status?['hasSavedLocation'] == true;
        _message = _backgroundPermissionGranted
            ? _hasSavedLocation
                  ? _fineLocationGranted
                        ? 'Väderwidgeten använder exakt telefonplats.'
                        : 'Väderwidgeten använder ungefärlig plats. Välj om du vill byta till exakt plats.'
                  : 'Platsåtkomst är aktiverad. Uppdatera platsen för att hämta en prognos.'
            : _hasSavedLocation
            ? 'Widgeten använder senast sparade plats. Välj ”Tillåt hela tiden” för att den ska följa telefonens plats när appen är stängd.'
            : 'Välj exakt eller ungefärlig plats och ”Tillåt hela tiden” så widgeten kan följa telefonens plats i bakgrunden.';
      });
    } on MissingPluginException {
      if (mounted) {
        setState(
          () =>
              _message = 'Platsinställningar är bara tillgängliga på Android.',
        );
      }
    } on PlatformException catch (error) {
      if (mounted) {
        setState(
          () => _message = 'Kunde inte läsa platsbehörighet: ${error.message}',
        );
      }
    }
  }

  Future<void> _enableLocation() async {
    setState(() {
      _isLoading = true;
      _message = null;
    });
    try {
      final enabled = await _weatherLocationChannel.invokeMethod<bool>(
        'enableWeatherLocation',
      );
      await _loadStatus();
      if (!mounted) return;
      if (enabled != true) {
        setState(() {
          _message = 'Ingen plats kunde hämtas. Kontrollera behörigheten och att platstjänster är på.';
        });
      } else {
        widget.onLocationUpdated();
      }
    } on MissingPluginException {
      if (mounted) {
        setState(
          () =>
              _message = 'Platsinställningar är bara tillgängliga på Android.',
        );
      }
    } on PlatformException catch (error) {
      if (mounted) {
        setState(
          () => _message = 'Kunde inte uppdatera platsen: ${error.message}',
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_backgroundPermissionGranted && _fineLocationGranted) {
      return const SizedBox.shrink();
    }
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Väderplats', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            const Text(
              'Väderprognosen använder telefonens valda platsnoggrannhet. Välj exakt eller ungefärlig plats i Androids behörighetsdialog. För att widgeten ska kunna uppdatera platsen när appen är stängd behövs åtkomst hela tiden.',
            ),
            if (_message != null) ...[
              const SizedBox(height: 8),
              Text(_message!, style: Theme.of(context).textTheme.bodySmall),
            ],
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _isLoading ? null : _enableLocation,
              icon: _isLoading
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      _backgroundPermissionGranted
                          ? Icons.my_location
                          : Icons.location_on_outlined,
                    ),
              label: Text(
                _backgroundPermissionGranted
                    ? 'Välj platsnoggrannhet'
                    : 'Aktivera plats för widgeten',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          'Kunde inte hämta information från karlstadgk.se: $message',
        ),
      ),
    );
  }
}

String _swedishDate(DateTime date) {
  const weekdays = ['Mån', 'Tis', 'Ons', 'Tor', 'Fre', 'Lör', 'Sön'];
  return '${weekdays[date.weekday - 1]} ${date.day}/${date.month}';
}

String _formatTime(DateTime date) =>
    '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
