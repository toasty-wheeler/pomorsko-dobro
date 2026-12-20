import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

/// Keeps the map centre over Croatia: its land and its territorial sea, with
/// a small margin. A rectangle around Croatia would also take in Italy,
/// Bosnia and Hungary; this outline follows the country, so panning stops at
/// the border instead.
@immutable
class CroatiaConstraint extends CameraConstraint {
  const CroatiaConstraint();

  /// (lon, lat), clockwise from western Istria. Used as the allowed area for
  /// the camera centre, so it stays a little outside the actual border.
  static const outline = <(double, double)>[
    (13.15, 45.10), // off western Istria
    (13.30, 45.62), // Savudrija / Slovenian border
    (14.30, 45.62),
    (15.20, 45.95),
    (15.60, 46.20),
    (16.25, 46.62), // Međimurje
    (17.20, 46.25),
    (18.30, 45.90), // Baranja
    (19.10, 45.98),
    (19.55, 45.30), // Ilok
    (19.30, 44.85),
    (18.20, 44.95), // Sava, Slavonski Brod
    (17.00, 45.05),
    (16.00, 45.10), // Una
    (15.75, 44.75),
    (16.15, 44.15), // Knin
    (16.90, 43.70), // Sinj
    (17.70, 43.25), // Imotski / Vrgorac
    (18.20, 42.95),
    (18.65, 42.50), // Konavle
    (18.40, 42.30), // off Prevlaka
    (17.40, 42.55), // south of Mljet and Lastovo
    (16.10, 42.25), // Palagruža
    (15.40, 42.95), // off Vis and Jabuka
    (14.40, 43.75), // off Kornati
    (13.55, 44.45), // off Lošinj
  ];

  /// True when (lon, lat) is inside [outline].
  static bool contains(double lon, double lat) {
    var inside = false;
    for (var i = 0, j = outline.length - 1; i < outline.length; j = i++) {
      final (xi, yi) = outline[i];
      final (xj, yj) = outline[j];
      if ((yi > lat) != (yj > lat) &&
          lon < (xj - xi) * (lat - yi) / (yj - yi) + xi) {
        inside = !inside;
      }
    }
    return inside;
  }

  /// The nearest point of [outline] to (lon, lat), measured with longitude
  /// shrunk by cos(latitude) so distances are close to true ground distance.
  static (double, double) nearest(double lon, double lat) {
    final k = math.cos(lat * math.pi / 180);
    var best = outline.first;
    var bestD = double.infinity;
    for (var i = 0, j = outline.length - 1; i < outline.length; j = i++) {
      final (ax, ay) = outline[j];
      final (bx, by) = outline[i];
      final dx = (bx - ax) * k, dy = by - ay;
      final len2 = dx * dx + dy * dy;
      var t = len2 == 0
          ? 0.0
          : (((lon - ax) * k) * dx + (lat - ay) * dy) / len2;
      t = t.clamp(0.0, 1.0);
      final px = ax + (bx - ax) * t, py = ay + (by - ay) * t;
      final ex = (px - lon) * k, ey = py - lat;
      final d = ex * ex + ey * ey;
      if (d < bestD) {
        bestD = d;
        best = (px, py);
      }
    }
    return best;
  }

  @override
  MapCamera constrain(MapCamera camera) {
    final c = camera.center;
    if (contains(c.longitude, c.latitude)) return camera;
    final (lon, lat) = nearest(c.longitude, c.latitude);
    return camera.withPosition(center: LatLng(lat, lon));
  }

  @override
  bool operator ==(Object other) => other is CroatiaConstraint;

  @override
  int get hashCode => (CroatiaConstraint).hashCode;
}
