import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../data/weather_service.dart';
import '../models/weather.dart';

IconData weatherIcon(int code) => switch (code) {
  0 || 1 => Icons.wb_sunny,
  2 => Icons.wb_cloudy_outlined,
  3 => Icons.cloud,
  45 || 48 => Icons.foggy,
  >= 95 => Icons.thunderstorm,
  >= 71 && <= 86 && != 80 && != 81 && != 82 => Icons.ac_unit,
  _ => Icons.water_drop_outlined,
};

const _days = ['pon', 'uto', 'sri', 'čet', 'pet', 'sub', 'ned'];

String _deg(double? v) => v == null ? '–' : '${v.round()}°';
String _m(double v) => '${v.toStringAsFixed(1).replaceAll('.', ',')} m';

/// "Vrijeme i more" block of the beach panel: now + 5 days.
class WeatherSection extends StatefulWidget {
  const WeatherSection({super.key, required this.service, required this.point});
  final WeatherService service;
  final LatLng point;

  @override
  State<WeatherSection> createState() => _WeatherSectionState();
}

class _WeatherSectionState extends State<WeatherSection> {
  late Future<BeachWeather> _future = widget.service.forecast(widget.point);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return FutureBuilder<BeachWeather>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: LinearProgressIndicator(),
          );
        }
        final w = snap.data;
        if (w == null) {
          return Row(
            children: [
              const Icon(Icons.cloud_off, size: 18),
              const SizedBox(width: 8),
              const Expanded(
                child: Text('Prognoza nije dostupna (nema interneta?).'),
              ),
              TextButton(
                onPressed: () => setState(() {
                  _future = widget.service.forecast(widget.point);
                }),
                child: const Text('Pokušaj ponovo'),
              ),
            ],
          );
        }
        final now = [
          if (w.code != null) weatherLabel(w.code!),
          if (w.temp != null) 'zrak ${_deg(w.temp)}',
          if (w.seaTemp != null) 'more ${_deg(w.seaTemp)}',
        ].join(' · ');
        final wind = [
          if (w.wind != null)
            '${w.windDir == null ? 'vjetar' : windName(w.windDir!)} '
                '${w.wind!.round()} km/h',
          if (w.wave != null) 'valovi ${_m(w.wave!)}',
        ].join(' · ');
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(weatherIcon(w.code ?? 0), size: 36),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(now, style: t.titleMedium),
                      if (wind.isNotEmpty) Text(wind, style: t.bodyMedium),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [for (final d in w.days) _DayTile(day: d)],
              ),
            ),
            const SizedBox(height: 4),
            Text('Prognoza: Open-Meteo.com', style: t.bodySmall),
          ],
        );
      },
    );
  }
}

class _DayTile extends StatelessWidget {
  const _DayTile({required this.day});
  final DayForecast day;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final small = t.bodySmall;
    return Container(
      width: 86,
      margin: const EdgeInsets.only(right: 8),
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        children: [
          Text(
            '${_days[day.date.weekday - 1]} ${day.date.day}.${day.date.month}.',
            style: t.labelMedium,
          ),
          const SizedBox(height: 4),
          Icon(weatherIcon(day.code), size: 26),
          Text('${_deg(day.tMax)} / ${_deg(day.tMin)}', style: t.labelLarge),
          if (day.rainChance != null)
            Text('kiša ${day.rainChance}%', style: small),
          if (day.windMax != null)
            Text(
              '${day.windDir == null ? '' : '${windName(day.windDir!)} '}'
              '${day.windMax!.round()}',
              style: small,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          if (day.waveMax != null) Text('val ${_m(day.waveMax!)}', style: small),
          if (day.uvMax != null) Text('UV ${day.uvMax!.round()}', style: small),
        ],
      ),
    );
  }
}
