import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:karlstadgk/main.dart';

void main() {
  testWidgets('app shows its name and follows system theme', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const KarlstadGolfApp());
    expect(find.text('KGK Info'), findsOneWidget);
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.themeMode, ThemeMode.system);
    expect(
      app.theme!.cardTheme.color,
      app.theme!.colorScheme.surfaceContainerLow,
    );
    expect(
      app.darkTheme!.cardTheme.color,
      app.darkTheme!.colorScheme.surfaceContainerLow,
    );
  });
}
