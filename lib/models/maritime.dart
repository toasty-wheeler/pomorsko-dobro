import 'package:flutter/painting.dart' show Color;
import 'package:latlong2/latlong.dart';

/// What a feature of the state maritime-domain portal is.
enum MaritimeCategory {
  beach('beach', 'Plaža pod koncesijom', Color(0xFFE8710A)),
  marina('marina', 'Marina (luka nautičkog turizma)', Color(0xFF1A73E8)),
  sportPort('sport_port', 'Sportska luka', Color(0xFF4285F4)),
  publicPort('public_port', 'Luka otvorena za javni promet', Color(0xFF3949AB)),
  industrialPort('industrial_port', 'Industrijska luka', Color(0xFF5F6368)),
  fishingPort('fishing_port', 'Ribarska luka', Color(0xFF00897B)),
  shipyard('shipyard', 'Brodogradilište', Color(0xFF795548)),
  aquaculture('aquaculture', 'Uzgoj ribe i školjaka', Color(0xFF00ACC1)),
  fuel('fuel', 'Benzinska postaja', Color(0xFFD93025)),
  infrastructure('infrastructure', 'Infrastruktura (kabeli, cjevovodi, mostovi…)', Color(0xFF8E24AA)),
  nonprofit('nonprofit', 'Neprofitna namjena (sidrišta, javne ustanove)', Color(0xFF7CB342)),
  other('other', 'Ostale gospodarske djelatnosti', Color(0xFF9E9E9E)),
  subconcession('subconcession', 'Potkoncesija', Color(0xFFAB47BC)),
  port('port', 'Lučko područje', Color(0xFF283593)),
  boundary('boundary', 'Utvrđena granica pomorskog dobra', Color(0xFF0B8043));

  const MaritimeCategory(this.code, this.label, this.color);
  final String code;
  final String label;
  final Color color;

  static MaritimeCategory parse(Object? c) {
    for (final v in values) {
      if (v.code == c) return v;
    }
    return other;
  }
}

class MaritimeDecision {
  final String name;
  final String url;
  const MaritimeDecision(this.name, this.url);
}

/// One concession area, port area or determined boundary from
/// pomorsko-dobro.mmpi.hr (tool/sources/mmpi_portal.py).
class MaritimeArea {
  final String id;
  final MaritimeCategory category;

  /// concession, subconcession, port or boundary.
  final String kind;
  final String name;
  final String? title;
  final String? purpose;
  final String? holder;
  final DateTime? validTo;
  final List<MaritimeDecision> decisions;
  final String? file;
  final String? municipality;
  final String? county;
  final List<List<LatLng>> polygons;
  final List<List<LatLng>> lines;

  const MaritimeArea({
    required this.id,
    required this.category,
    required this.kind,
    required this.name,
    this.title,
    this.purpose,
    this.holder,
    this.validTo,
    this.decisions = const [],
    this.file,
    this.municipality,
    this.county,
    this.polygons = const [],
    this.lines = const [],
  });

  /// A point on the feature, for markers at low zoom.
  LatLng get anchor {
    final pts = polygons.isNotEmpty ? polygons.first : lines.first;
    var lat = 0.0, lon = 0.0;
    for (final p in pts) {
      lat += p.latitude;
      lon += p.longitude;
    }
    return LatLng(lat / pts.length, lon / pts.length);
  }

  bool contains(LatLng p) {
    for (final ring in polygons) {
      var inside = false;
      for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
        final a = ring[i], b = ring[j];
        if ((a.latitude > p.latitude) != (b.latitude > p.latitude) &&
            p.longitude <
                (b.longitude - a.longitude) *
                        (p.latitude - a.latitude) /
                        (b.latitude - a.latitude) +
                    a.longitude) {
          inside = !inside;
        }
      }
      if (inside) return true;
    }
    return false;
  }

  static List<LatLng> _ring(List r) => [
    for (final c in r)
      LatLng(((c as List)[1] as num).toDouble(), (c[0] as num).toDouble()),
  ];

  static MaritimeArea? fromFeature(Map<String, dynamic> f) {
    final p = (f['properties'] as Map?)?.cast<String, dynamic>() ?? const {};
    final g = (f['geometry'] as Map?)?.cast<String, dynamic>();
    if (g == null) return null;
    final c = g['coordinates'] as List;
    final polygons = <List<LatLng>>[];
    final lines = <List<LatLng>>[];
    switch (g['type']) {
      case 'Polygon':
        polygons.add(_ring(c.first as List));
      case 'MultiPolygon':
        for (final poly in c) {
          polygons.add(_ring((poly as List).first as List));
        }
      case 'LineString':
        lines.add(_ring(c));
      case 'MultiLineString':
        for (final l in c) {
          lines.add(_ring(l as List));
        }
      default:
        return null;
    }
    if (polygons.isEmpty && lines.isEmpty) return null;
    String? s(String k) {
      final v = p[k];
      return v == null || '$v'.isEmpty ? null : '$v';
    }

    return MaritimeArea(
      id: '${p['id']}',
      category: MaritimeCategory.parse(p['category']),
      kind: s('kind') ?? 'concession',
      name: s('name') ?? 'Pomorsko dobro',
      title: s('title'),
      purpose: s('purpose'),
      holder: s('holder'),
      validTo: DateTime.tryParse(s('validTo') ?? ''),
      decisions: [
        for (final d in (p['decisions'] as List? ?? const []).whereType<Map>())
          MaritimeDecision('${d['name'] ?? ''}', '${d['url'] ?? ''}'),
      ],
      file: s('file'),
      municipality: s('municipality'),
      county: s('county'),
      polygons: polygons,
      lines: lines,
    );
  }

  static List<MaritimeArea> fromGeoJson(Map<String, dynamic> j) => [
    for (final f in (j['features'] as List? ?? const []).whereType<Map>())
      ?fromFeature(f.cast<String, dynamic>()),
  ];
}
