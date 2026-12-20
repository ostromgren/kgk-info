import 'package:http/http.dart' as http;

import 'golf_data.dart';

class GolfDataService {
  GolfDataService({http.Client? client}) : _client = client ?? http.Client();

  static final _homepage = Uri.parse('https://karlstadgk.se/');
  final http.Client _client;

  Future<GolfData> fetch({DateTime? now}) async {
    final response = await _client
        .get(_homepage, headers: const {'User-Agent': 'KarlstadGKWidget/1.0'})
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw http.ClientException(
        'Karlstad GK svarade med HTTP ${response.statusCode}.',
        _homepage,
      );
    }
    return GolfDataParser.parseHomepage(
      response.body,
      now: now ?? DateTime.now(),
    );
  }
}
