import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/maritime.dart';

/// Below this zoom the areas are too small to see, so each is a dot.
const maritimeDotZoomBelow = 12.0;

/// Concessions, ports and maritime-domain boundaries from the state portal.
/// Beach concessions are left out: they are in the beach data already.
class MaritimeLayer extends StatelessWidget {
  const MaritimeLayer({super.key, required this.areas});
  final List<MaritimeArea> areas;

  @override
  Widget build(BuildContext context) {
    final zoom = MapCamera.of(context).zoom;
    if (zoom < maritimeDotZoomBelow) {
      return CircleLayer(
        circles: [
          for (final a in areas)
            CircleMarker(
              point: a.anchor,
              radius: a.kind == 'boundary' ? 3 : 4.5,
              color: a.category.color.withValues(alpha: 0.85),
              borderColor: Colors.white,
              borderStrokeWidth: 1,
            ),
        ],
      );
    }
    return Stack(
      children: [
        PolygonLayer(
          polygons: [
            for (final a in areas)
              for (final ring in a.polygons)
                Polygon(
                  points: ring,
                  color: a.category.color.withValues(alpha: 0.22),
                  borderColor: a.category.color,
                  borderStrokeWidth: 1.5,
                  pattern: a.kind == 'port'
                      ? StrokePattern.dashed(segments: const [8, 5])
                      : const StrokePattern.solid(),
                ),
          ],
        ),
        PolylineLayer(
          polylines: [
            for (final a in areas)
              for (final line in a.lines)
                Polyline(
                  points: line,
                  strokeWidth: 3,
                  color: a.category.color,
                ),
          ],
        ),
      ],
    );
  }
}

/// The portal feature under a tap at [p], if any: inside an area, on a
/// boundary line, or (zoomed out) on its dot.
MaritimeArea? maritimeAt(
  MapCamera camera,
  List<MaritimeArea> areas,
  LatLng p,
) {
  final tap = camera.latLngToScreenOffset(p);
  const reach = 16.0;
  MaritimeArea? best;
  var bestD = reach;
  if (camera.zoom < maritimeDotZoomBelow) {
    for (final a in areas) {
      final at = a.anchor;
      if ((at.latitude - p.latitude).abs() > 0.5) continue;
      final d = (camera.latLngToScreenOffset(at) - tap).distance;
      if (d <= bestD) {
        best = a;
        bestD = d;
      }
    }
    return best;
  }
  for (final a in areas) {
    if (a.contains(p)) return a;
  }
  for (final a in areas) {
    for (final line in a.lines) {
      for (var i = 1; i < line.length; i++) {
        final d = _segDist(
          tap,
          camera.latLngToScreenOffset(line[i - 1]),
          camera.latLngToScreenOffset(line[i]),
        );
        if (d <= bestD) {
          best = a;
          bestD = d;
        }
      }
    }
  }
  return best;
}

double _segDist(Offset p, Offset a, Offset b) {
  final ab = b - a;
  final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
  if (len2 == 0) return (p - a).distance;
  final t = (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / len2).clamp(0.0, 1.0);
  return (p - (a + ab * t)).distance;
}

Future<void> showMaritimeSheet(BuildContext context, MaritimeArea a) {
  final t = Theme.of(context).textTheme;
  String date(DateTime d) => '${d.day}. ${d.month}. ${d.year}.';
  Widget row(String label, String? value) => value == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: t.labelMedium),
              SelectableText(value, style: t.bodyMedium),
            ],
          ),
        );
  return showModalBottomSheet(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.75,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          children: [
            Row(
              children: [
                Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    color: a.category.color,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(a.category.label, style: t.labelLarge)),
              ],
            ),
            const SizedBox(height: 6),
            Text(a.name, style: t.headlineSmall),
            const SizedBox(height: 12),
            row('Koncesija', a.title),
            row('Namjena', a.purpose),
            row(
              a.kind == 'subconcession' ? 'Potkoncesionar' : 'Koncesionar',
              a.holder,
            ),
            row('Vrijedi do', a.validTo == null ? null : date(a.validTo!)),
            row('Klasa predmeta', a.file),
            row(
              'Grad/općina',
              [a.municipality, a.county].whereType<String>().join(', ').isEmpty
                  ? null
                  : [a.municipality, a.county].whereType<String>().join(', '),
            ),
            if (a.kind == 'boundary')
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'Granica pomorskog dobra ovdje je utvrđena rješenjem. '
                  'Pomorsko dobro je u općoj upotrebi osim gdje je dana '
                  'koncesija ili dozvola.',
                  style: t.bodySmall,
                ),
              ),
            for (final d in a.decisions)
              if (d.url.isNotEmpty)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: () => launchUrl(
                      Uri.parse(d.url),
                      mode: LaunchMode.externalApplication,
                    ),
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: Text(d.name, maxLines: 3),
                  ),
                ),
            const SizedBox(height: 4),
            Text(
              'Izvor: Ministarstvo mora, prometa i infrastrukture, '
              'pomorsko-dobro.mmpi.hr',
              style: t.bodySmall,
            ),
          ],
        ),
      ),
    ),
  );
}
