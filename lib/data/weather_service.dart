import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../config.dart';
import '../models/weather.dart';

/// Open-Meteo forecast + marine data for a beach, cached for 30 minutes.
class WeatherService {
  WeatherService({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;
  final _cache = <String, (DateTime, BeachWeather)>{};

  static const _daily =
      'weather_code,temperature_2m_max,temperature_2m_min,'
      'precipitation_probability_max,wind_speed_10m_max,'
      'wind_direction_10m_dominant,uv_index_max';

  Future<BeachWeather> forecast(LatLng p) async {
    // ~1 km grid: neighbouring beaches share one request.
    final key =
        '${p.latitude.toStringAsFixed(2)},${p.longitude.toStringAsFixed(2)}';
    final hit = _cache[key];
    if (hit != null && DateTime.now().difference(hit.$1).inMinutes < 30) {
      return hit.$2;
    }
    final common = {
      'latitude': p.latitude.toStringAsFixed(4),
      'longitude': p.longitude.toStringAsFixed(4),
      'timezone': 'Europe/Zagreb',
      'forecast_days': '5',
    };
    final weatherReq = _get(
      Uri.parse(AppConfig.weatherUrl).replace(
        queryParameters: {
          ...common,
          'current': 'temperature_2m,weather_code,wind_speed_10m,'
              'wind_direction_10m',
          'daily': _daily,
        },
      ),
    );
    final marineReq = _get(
      Uri.parse(AppConfig.marineUrl).replace(
        queryParameters: {
          ...common,
          'current': 'sea_surface_temperature,wave_height',
          'daily': 'wave_height_max',
        },
      ),
    ).then<Map<String, dynamic>?>((m) => m, onError: (_) => null);
    final w = BeachWeather.fromOpenMeteo(await weatherReq, await marineReq);
    _cache[key] = (DateTime.now(), w);
    return w;
  }

  Future<Map<String, dynamic>> _get(Uri uri) async {
    final res = await _client.get(uri).timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
    return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
  }
}
