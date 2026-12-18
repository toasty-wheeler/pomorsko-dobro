import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;

import '../config.dart';
import '../models/sea_quality.dart';

/// Bathing-water grades: live from IZOR, else the bundled snapshot.
class SeaQualityService {
  SeaQualityService({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;

  Future<SeaQuality> load({DateTime? now}) async {
    final year = (now ?? DateTime.now()).year;
    // Before the season's first samples the current year is empty, so fall
    // back to last season.
    for (final y in [year, year - 1]) {
      try {
        final res = await _client
            .get(AppConfig.seaQualityUri(y))
            .timeout(const Duration(seconds: 20));
        if (res.statusCode != 200) break;
        final q = SeaQuality.fromIzor(
          jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>,
        );
        if (q.sites.isNotEmpty) return q;
      } catch (_) {
        break;
      }
    }
    return SeaQuality.fromSnapshot(
      jsonDecode(await rootBundle.loadString(AppConfig.seaQualityAsset))
          as Map<String, dynamic>,
    );
  }
}
