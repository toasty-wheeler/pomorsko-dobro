/// Forecast for one beach (Open-Meteo weather + marine models).
class DayForecast {
  final DateTime date;
  final int code;
  final double? tMax;
  final double? tMin;
  final int? rainChance;
  final double? windMax;
  final double? windDir;
  final double? uvMax;
  final double? waveMax;

  const DayForecast({
    required this.date,
    required this.code,
    this.tMax,
    this.tMin,
    this.rainChance,
    this.windMax,
    this.windDir,
    this.uvMax,
    this.waveMax,
  });
}

class BeachWeather {
  final double? temp;
  final int? code;
  final double? wind;
  final double? windDir;
  final double? seaTemp;
  final double? wave;
  final List<DayForecast> days;

  const BeachWeather({
    this.temp,
    this.code,
    this.wind,
    this.windDir,
    this.seaTemp,
    this.wave,
    this.days = const [],
  });

  /// [weather] is /v1/forecast, [marine] is /v1/marine (may be null: the
  /// marine model has no value for some sheltered spots).
  factory BeachWeather.fromOpenMeteo(
    Map<String, dynamic> weather, [
    Map<String, dynamic>? marine,
  ]) {
    final cur = (weather['current'] as Map?) ?? const {};
    final d = (weather['daily'] as Map?) ?? const {};
    final mCur = (marine?['current'] as Map?) ?? const {};
    final mDaily = (marine?['daily'] as Map?) ?? const {};
    final mDates = [for (final t in (mDaily['time'] as List?) ?? const []) '$t'];
    final waveMax = (mDaily['wave_height_max'] as List?) ?? const [];
    final times = (d['time'] as List?) ?? const [];
    T? at<T>(String key, int i, T? Function(num) conv) {
      final l = d[key];
      if (l is! List || i >= l.length || l[i] == null) return null;
      return conv(l[i] as num);
    }

    return BeachWeather(
      temp: _num(cur['temperature_2m']),
      code: _num(cur['weather_code'])?.toInt(),
      wind: _num(cur['wind_speed_10m']),
      windDir: _num(cur['wind_direction_10m']),
      seaTemp: _num(mCur['sea_surface_temperature']),
      wave: _num(mCur['wave_height']),
      days: [
        for (var i = 0; i < times.length; i++)
          DayForecast(
            date: DateTime.parse('${times[i]}'),
            code: at('weather_code', i, (n) => n.toInt()) ?? 0,
            tMax: at('temperature_2m_max', i, (n) => n.toDouble()),
            tMin: at('temperature_2m_min', i, (n) => n.toDouble()),
            rainChance: at('precipitation_probability_max', i, (n) => n.toInt()),
            windMax: at('wind_speed_10m_max', i, (n) => n.toDouble()),
            windDir: at('wind_direction_10m_dominant', i, (n) => n.toDouble()),
            uvMax: at('uv_index_max', i, (n) => n.toDouble()),
            waveMax: () {
              final j = mDates.indexOf('${times[i]}');
              return j >= 0 && j < waveMax.length
                  ? _num(waveMax[j])
                  : null;
            }(),
          ),
      ],
    );
  }

  static double? _num(Object? v) => v is num ? v.toDouble() : null;
}

/// WMO weather code -> short Croatian description.
String weatherLabel(int code) => switch (code) {
  0 => 'Vedro',
  1 => 'Pretežno vedro',
  2 => 'Djelomično oblačno',
  3 => 'Oblačno',
  45 || 48 => 'Magla',
  51 || 53 || 55 || 56 || 57 => 'Rosulja',
  61 || 63 || 66 => 'Kiša',
  65 || 67 => 'Jaka kiša',
  71 || 73 || 75 || 77 => 'Snijeg',
  80 || 81 => 'Pljuskovi',
  82 => 'Jaki pljuskovi',
  85 || 86 => 'Snježni pljuskovi',
  95 || 96 || 99 => 'Grmljavina',
  _ => 'Promjenjivo',
};

/// Adriatic wind name for the direction it blows FROM (degrees).
String windName(double deg) {
  const names = [
    'tramontana', // N
    'bura', // NE
    'levant', // E
    'jugo', // SE
    'oštro', // S
    'lebić', // SW
    'pulenat', // W
    'maestral', // NW
  ];
  return names[((deg % 360) / 45).round() % 8];
}
