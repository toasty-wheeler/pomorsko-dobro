import 'package:latlong2/latlong.dart';

/// Croatian compass word for a bearing in degrees (0 = north, clockwise).
String directionWord(double bearing) {
  const words = [
    'sjeverno',
    'sjeveroistočno',
    'istočno',
    'jugoistočno',
    'južno',
    'jugozapadno',
    'zapadno',
    'sjeverozapadno',
  ];
  final b = (bearing % 360 + 360) % 360;
  return words[((b + 22.5) ~/ 45) % 8];
}

/// "350 m" below a kilometre, else "2,4 km" (Croatian decimal comma).
String formatDistance(double metres) {
  if (metres < 1000) return '${(metres / 10).round() * 10} m';
  final km = metres / 1000;
  return '${km.toStringAsFixed(km < 10 ? 1 : 0).replaceAll('.', ',')} km';
}

/// Where the beach is from [me]: straight-line distance and direction.
({double metres, double bearing}) guideTo(LatLng me, LatLng target) {
  const d = Distance();
  return (
    metres: d.as(LengthUnit.Meter, me, target),
    bearing: d.bearing(me, target),
  );
}

/// Closer than this counts as having arrived.
const arrivedMetres = 40.0;
