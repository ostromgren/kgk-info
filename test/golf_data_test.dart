import 'package:flutter_test/flutter_test.dart';
import 'package:karlstadgk/golf_data.dart';

void main() {
  group('GolfDataParser', () {
    test('parses daily course data and the full weekly shop schedule', () {
      const html = '''
        <p><strong>Öppettider shop &#038; reception:</strong>
          Mån, ons, fre 10:00–15:00. Lör &amp; sön 10:00-14:00.</p>
        <ul>
          <li><strong>Dagens bana</strong></li>
          <li><strong>Dagens 18-hålsslinga:</strong> Gul + Röd</li>
          <li><strong>Dagens 9-hålsslinga:</strong> Blå</li>
        </ul>
      ''';

      final data = GolfDataParser.parseHomepage(
        html,
        now: DateTime(2026, 12, 21),
      );

      expect(data.today18, 'Gul + Röd');
      expect(data.today9, 'Blå');
      expect(data.shopHours, '10:00–15:00');
      expect(data.weeklyShopHours, [
        '10:00–15:00',
        'Stängt',
        '10:00–15:00',
        'Stängt',
        '10:00–15:00',
        '10:00–14:00',
        '10:00–14:00',
      ]);
    });

    test('reports winter closure when every loop is listed closed', () {
      const html = '''
        <ul>
          <li><strong>Dagens bana</strong></li>
          <li><strong>Gul slinga</strong> Stängd</li>
          <li><strong>Blå slinga</strong> Stängd</li>
          <li><strong>Röd slinga</strong> Stängd</li>
          <li><strong>Solslingan</strong> Stängd</li>
        </ul>
        <p>Öppettider shop &amp; reception: Mån, ons, fre 10:00–15:00.
          Lör &amp; sön 10:00–15:00.</p>
      ''';

      final data = GolfDataParser.parseHomepage(
        html,
        now: DateTime(2026, 12, 20),
      );

      expect(data.today18, 'Vinterstängt');
      expect(data.today9, 'Vinterstängt');
      expect(data.shopHours, '10:00–15:00');
    });

    test('reports a weekday omitted from published hours as closed', () {
      const html = '''
        <p>Öppettider shop &amp; reception: Mån, ons, fre 10:00–15:00.
          Lör &amp; sön 10:00–15:00.</p>
      ''';

      final data = GolfDataParser.parseHomepage(
        html,
        now: DateTime(2026, 12, 22),
      );

      expect(data.shopHours, 'Stängt');
      expect(
        data.weeklyShopHours[DateTime.tuesday - DateTime.monday],
        'Stängt',
      );
    });

    test('does not infer daily loop combinations when the page omits them', () {
      const html = '''
        <ul><li>Gul slinga Öppen</li><li>Blå slinga Stängd</li></ul>
        <p>Öppettider shop &amp; reception: Mån 10:00–15:00.</p>
      ''';

      final data = GolfDataParser.parseHomepage(
        html,
        now: DateTime(2026, 12, 21),
      );

      expect(data.today18, 'Ej publicerat');
      expect(data.today9, 'Ej publicerat');
    });

    test('marks every weekday as unpublished when shop hours are absent', () {
      final data = GolfDataParser.parseHomepage(
        '<p>No opening hours listed</p>',
        now: DateTime(2026, 12, 21),
      );

      expect(data.weeklyShopHours, List.filled(7, 'Ej publicerat'));
    });
  });
}
