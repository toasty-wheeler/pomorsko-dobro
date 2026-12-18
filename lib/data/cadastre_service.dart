import 'dart:convert';

import 'package:flutter_map/flutter_map.dart' show LatLngBounds;
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../config.dart';
import '../models/parcel.dart';

/// Reads cadastral parcels from Državna geodetska uprava's anonymous
/// INSPIRE WFS (the same parcels the OSS map at oss.uredjenazemlja.hr shows).
class CadastreService {
  CadastreService({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;

  Uri _url(LatLngBounds b, int count) {
    // WFS 2.0 + EPSG:4326 URN => bbox axis order is lat,lon.
    final bbox = [
      b.south,
      b.west,
      b.north,
      b.east,
    ].map((v) => v.toStringAsFixed(6)).join(',');
    return Uri.parse(AppConfig.cadastreWfsUrl).replace(
      queryParameters: {
        'service': 'WFS',
        'version': '2.0.0',
        'request': 'GetFeature',
        'typeNames': AppConfig.cadastreWfsType,
        'outputFormat': 'application/json',
        'srsName': 'EPSG:4326',
        'count': '$count',
        'bbox': '$bbox,urn:ogc:def:crs:EPSG::4326',
      },
    );
  }

  static List<Parcel> parse(String body) {
    final data = jsonDecode(body) as Map<String, dynamic>;
    return ((data['features'] as List?) ?? const [])
        .whereType<Map>()
        .map((f) => Parcel.fromFeature(f.cast<String, dynamic>()))
        .whereType<Parcel>()
        .toList();
  }

  Future<List<Parcel>> parcelsIn(LatLngBounds bounds, {int count = 400}) async {
    final res = await _client
        .get(_url(bounds, count))
        .timeout(const Duration(seconds: 45));
    if (res.statusCode != 200) {
      throw Exception('WFS ${res.statusCode}');
    }
    return parse(utf8.decode(res.bodyBytes));
  }

  /// The parcel under [p], or null.
  Future<Parcel?> parcelAt(LatLng p) async {
    const d = 0.0002; // ~20 m
    final found = await parcelsIn(
      LatLngBounds(
        LatLng(p.latitude - d, p.longitude - d),
        LatLng(p.latitude + d, p.longitude + d),
      ),
      count: 50,
    );
    for (final parcel in found) {
      if (parcel.contains(p)) return parcel;
    }
    return null;
  }
}
