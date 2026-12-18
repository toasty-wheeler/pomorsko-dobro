import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;

import '../config.dart';
import '../models/beach.dart';

class BeachLoadResult {
  final List<Beach> beaches;
  final bool fromRemote;
  final String? warning;
  const BeachLoadResult(this.beaches, {this.fromRemote = false, this.warning});
}

class BeachRepository {
  BeachRepository({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;

  static List<Beach> parse(String geojson) {
    final data = jsonDecode(geojson) as Map<String, dynamic>;
    final features = (data['features'] as List?) ?? const [];
    final out = <Beach>[];
    for (var i = 0; i < features.length; i++) {
      final f = features[i];
      if (f is! Map) continue;
      final b = Beach.fromFeature(f.cast<String, dynamic>(), i);
      if (b != null) out.add(b);
    }
    return out;
  }

  Future<BeachLoadResult> load() async {
    String? warning;
    if (AppConfig.beachesUrl.isNotEmpty) {
      try {
        final res = await _client
            .get(Uri.parse(AppConfig.beachesUrl))
            .timeout(const Duration(seconds: 15));
        if (res.statusCode == 200) {
          return BeachLoadResult(
            parse(utf8.decode(res.bodyBytes)),
            fromRemote: true,
          );
        }
        warning = 'Poslužitelj je vratio ${res.statusCode}.';
      } catch (e) {
        warning = 'Podaci nisu dohvaćeni s poslužitelja.';
      }
    }
    final local = await rootBundle.loadString(AppConfig.beachesAsset);
    return BeachLoadResult(parse(local), warning: warning);
  }
}
