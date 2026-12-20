import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:karlstadgk/main.dart';

void main() {
  testWidgets('app shows its name and follows system theme', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const KarlstadGolfApp());
    expect(find.text('KGK Info'), findsOneWidget);
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.themeMode, ThemeMode.system);
  });
}
