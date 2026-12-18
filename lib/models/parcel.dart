import 'package:latlong2/latlong.dart';

import 'beach.dart' show ringContains;

/// A cadastral parcel (katastarska čestica) from DGU's INSPIRE CP service.
class Parcel {
  final String id;

  /// Parcel number, e.g. "753/1".
  final String label;

  /// `<cadastral municipality code>-<parcel number>`, e.g. "301558-753/1".
  final String nationalRef;
  final double? areaM2;
  final List<LatLng> ring;

  const Parcel({
    required this.id,
    required this.label,
    required this.nationalRef,
    required this.ring,
    this.areaM2,
  });

  /// Matični broj katastarske općine.
  String get municipalityCode {
    final i = nationalRef.indexOf('-');
    return i > 0 ? nationalRef.substring(0, i) : '';
  }

  bool contains(LatLng p) => ringContains(ring, p);

  static Parcel? fromFeature(Map<String, dynamic> f) {
    final props = (f['properties'] as Map?)?.cast<String, dynamic>() ?? {};
    final geom = (f['geometry'] as Map?)?.cast<String, dynamic>();
    if (geom == null) return null;
    List? outer;
    if (geom['type'] == 'Polygon') {
      outer = (geom['coordinates'] as List).first as List;
    } else if (geom['type'] == 'MultiPolygon') {
      final polys = geom['coordinates'] as List;
      if (polys.isEmpty) return null;
      outer = (polys.first as List).first as List;
    }
    if (outer == null || outer.length < 3) return null;
    final ring = outer
        .map(
          (c) => LatLng(
            ((c as List)[1] as num).toDouble(),
            (c[0] as num).toDouble(),
          ),
        )
        .toList();
    final inspire = (props['inspireId'] as Map?) ?? const {};
    final area = (props['areaValue'] as Map?)?['value'];
    return Parcel(
      id: '${inspire['localId'] ?? f['id'] ?? props['nationalCadastralReference']}',
      label: '${props['label'] ?? '?'}',
      nationalRef: '${props['nationalCadastralReference'] ?? ''}',
      areaM2: area is num ? area.toDouble() : null,
      ring: ring,
    );
  }
}
