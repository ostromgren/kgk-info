import 'dart:async';

import 'package:flutter/material.dart';

import 'golf_data.dart';
import 'golf_data_service.dart';

const _forest = Color(0xFF004542);
const _mint = Color(0xFF9FD9BC);
const _widgetBackground = Color(0xFF1F2937);
const _weekdays = ['Mån', 'Tis', 'Ons', 'Tor', 'Fre', 'Lör', 'Sön'];

void main() {
  runApp(const KarlstadGolfApp());
}

class KarlstadGolfApp extends StatelessWidget {
  const KarlstadGolfApp({super.key});

  @override
  Widget build(BuildContext context) {
    final lightScheme = ColorScheme.fromSeed(
      seedColor: _forest,
      brightness: Brightness.light,
    );
    final darkScheme = ColorScheme.fromSeed(
      seedColor: _forest,
      brightness: Brightness.dark,
    );
    return MaterialApp(
      title: 'KGK Info',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: lightScheme,
        scaffoldBackgroundColor: lightScheme.surface,
        appBarTheme: AppBarTheme(
          backgroundColor: lightScheme.surface,
          foregroundColor: lightScheme.onSurface,
        ),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: darkScheme,
        scaffoldBackgroundColor: darkScheme.surface,
        appBarTheme: AppBarTheme(
          backgroundColor: darkScheme.surface,
          foregroundColor: darkScheme.onSurface,
        ),
        useMaterial3: true,
      ),
      themeMode: ThemeMode.system,
      home: const GolfHomePage(),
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
  GolfData? _data;
  Object? _error;
  bool _isRefreshing = false;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    if (_isRefreshing) return;
    setState(() {
      _isRefreshing = true;
      _error = null;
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
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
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
            _WidgetPreview(data: data),
            if (_error != null) ...[
              const SizedBox(height: 12),
              _LoadError(message: _error.toString()),
            ],
            const SizedBox(height: 20),
            Text(
              'Uppdaterad ${_formatTime(data.updatedAt)}',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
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
          const SizedBox(height: 28),
          const _WidgetInstructions(),
        ],
      ),
    );
  }
}

class _WidgetPreview extends StatelessWidget {
  const _WidgetPreview({required this.data});

  final GolfData data;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: _widgetBackground,
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
            color: Color(0x26000000),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(18, 14, 14, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'KARLSTAD GK',
                  style: TextStyle(
                    color: _mint,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.1,
                  ),
                ),
              ),
              Text(
                _swedishDate(data.updatedAt),
                style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 11),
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
                  const Icon(Icons.storefront_outlined, color: _mint, size: 18),
                  const SizedBox(width: 8),
                  const Text(
                    'SHOPENS ÖPPETTIDER',
                    style: TextStyle(
                      color: Color(0xCCFFFFFF),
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
                          style: const TextStyle(
                            color: Color(0xCCFFFFFF),
                            fontSize: 11,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          data.weeklyShopHours[index],
                          style: const TextStyle(
                            color: Colors.white,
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
    );
  }
}

class _CourseRow extends StatelessWidget {
  const _CourseRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          SizedBox(
            width: 88,
            child: Text(
              label,
              style: const TextStyle(
                color: Color(0xCCFFFFFF),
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
              style: const TextStyle(
                color: Colors.white,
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
    return const Divider(height: 1, color: Color(0x33FFFFFF));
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
              'Widgeten uppdateras automatiskt ungefär kl. 06 och 10.',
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
