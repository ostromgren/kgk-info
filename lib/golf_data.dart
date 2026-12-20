class GolfData {
  const GolfData({
    required this.today18,
    required this.today9,
    required this.shopHours,
    required this.weeklyShopHours,
    required this.updatedAt,
  });

  final String today18;
  final String today9;
  final String shopHours;
  final List<String> weeklyShopHours;
  final DateTime updatedAt;
}

class GolfDataParser {
  static const _weekdayNumbers = {
    'mån': DateTime.monday,
    'tis': DateTime.tuesday,
    'ons': DateTime.wednesday,
    'tor': DateTime.thursday,
    'tors': DateTime.thursday,
    'fre': DateTime.friday,
    'lör': DateTime.saturday,
    'sön': DateTime.sunday,
  };

  static GolfData parseHomepage(String html, {required DateTime now}) {
    final listItems = RegExp(
      r'<li\b[^>]*>(.*?)</li>',
      caseSensitive: false,
      dotAll: true,
    ).allMatches(html).map((match) => _plainText(match.group(1)!)).toList();

    final allText = _plainText(html);
    final today18 = _courseValue(listItems, 18);
    final today9 = _courseValue(listItems, 9);
    final allLoopsClosed = _allLoopsClosed(listItems);
    final shopSchedule = _shopSchedule(allText);
    final weeklyShopHours = List<String>.generate(DateTime.daysPerWeek, (
      index,
    ) {
      if (shopSchedule == null) return 'Ej publicerat';
      return shopSchedule[index + DateTime.monday] ?? 'Stängt';
    });

    return GolfData(
      today18: allLoopsClosed ? 'Vinterstängt' : today18,
      today9: allLoopsClosed ? 'Vinterstängt' : today9,
      shopHours: weeklyShopHours[now.weekday - DateTime.monday],
      weeklyShopHours: weeklyShopHours,
      updatedAt: now,
    );
  }

  static String _courseValue(List<String> items, int holes) {
    final pattern = RegExp(
      holes == 18
          ? r'^(?:dagens\s*)?(?:18(?:\s*[-–]?\s*h[åa]l(?:s)?(?:slinga|bana)?)?|18\s*hål)\s*[:\-–]?\s*(.+)$'
          : r'^(?:dagens\s*)?(?:9(?:\s*[-–]?\s*h[åa]l(?:s)?(?:slinga|bana)?)?|9\s*hål)\s*[:\-–]?\s*(.+)$',
      caseSensitive: false,
    );
    for (final item in items) {
      final match = pattern.firstMatch(item.trim());
      final value = match?.group(1)?.trim();
      if (value != null && value.isNotEmpty) return value;
    }
    return 'Ej publicerat';
  }

  static bool _allLoopsClosed(List<String> items) {
    const loops = ['gul slinga', 'blå slinga', 'röd slinga', 'solslingan'];
    final found = <String, bool>{};
    for (final item in items) {
      final normalized = item.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      for (final loop in loops) {
        if (normalized.startsWith(loop)) {
          found[loop] =
              normalized.contains('stängd') || normalized.contains('stängt');
        }
      }
    }
    return found.length == loops.length &&
        found.values.every((closed) => closed);
  }

  static Map<int, String>? _shopSchedule(String text) {
    final hoursText = RegExp(
      r'öppettider\s+shop\s*&\s*reception\s*:?\s*(.{0,200})',
      caseSensitive: false,
    ).firstMatch(text)?.group(1);
    if (hoursText == null) return null;

    final schedule = <int, String>{};
    final groups = RegExp(
      r'((?:mån|tis|ons|tors|tor|fre|lör|sön)(?:\s*(?:,|&|och)\s*(?:mån|tis|ons|tors|tor|fre|lör|sön))*)\s*(\d{1,2}:\d{2}\s*[-–]\s*\d{1,2}:\d{2})',
      caseSensitive: false,
    );
    for (final match in groups.allMatches(hoursText)) {
      final range = match.group(2)!.replaceAll(RegExp(r'\s+'), '');
      for (final day in RegExp(
        r'\b(mån|tis|ons|tors|tor|fre|lör|sön)\b',
        caseSensitive: false,
      ).allMatches(match.group(1)!)) {
        final dayName = day.group(1)!.toLowerCase();
        final number = _weekdayNumbers[dayName];
        if (number != null) schedule[number] = range.replaceAll('-', '–');
      }
    }
    return schedule;
  }

  static String _plainText(String html) {
    final withoutScripts = html
        .replaceAll(
          RegExp(
            r'<script\b[^>]*>.*?</script>',
            caseSensitive: false,
            dotAll: true,
          ),
          ' ',
        )
        .replaceAll(
          RegExp(
            r'<style\b[^>]*>.*?</style>',
            caseSensitive: false,
            dotAll: true,
          ),
          ' ',
        );
    final text = withoutScripts.replaceAll(RegExp(r'<[^>]+>'), ' ');
    return _decodeEntities(text).replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String _decodeEntities(String text) {
    const namedEntities = {
      '&amp;': '&',
      '&nbsp;': ' ',
      '&#160;': ' ',
      '&ndash;': '–',
      '&mdash;': '—',
      '&#8211;': '–',
      '&#8212;': '—',
      '&auml;': 'ä',
      '&ouml;': 'ö',
      '&aring;': 'å',
      '&Auml;': 'Ä',
      '&Ouml;': 'Ö',
      '&Aring;': 'Å',
    };
    var decoded = text;
    for (final entry in namedEntities.entries) {
      decoded = decoded.replaceAll(entry.key, entry.value);
    }
    return decoded.replaceAllMapped(
      RegExp(r'&#(?:x([0-9a-f]+)|([0-9]+));', caseSensitive: false),
      (match) {
        final hex = match.group(1);
        final decimal = match.group(2);
        final codePoint = int.tryParse(
          hex ?? decimal!,
          radix: hex == null ? 10 : 16,
        );
        return codePoint == null
            ? match.group(0)!
            : String.fromCharCode(codePoint);
      },
    );
  }
}
