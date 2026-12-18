import 'package:latlong2/latlong.dart';

/// Legal status of a stretch of maritime domain (pomorsko dobro).
enum BeachStatus {
  /// Opća upotreba – common good, free for everyone to use.
  public,

  /// Posebna upotreba / gospodarsko korištenje – borrowed from the state
  /// under a concession.
  concession,

  /// Still general use, but the city/municipality issues permits here
  /// (dozvola na pomorskom dobru, formerly koncesijsko odobrenje) for
  /// services such as sunbed rental or a kiosk.
  permit,

  /// A beach (OpenStreetMap, IZOR testing site) with no concession or permit
  /// in the app's data. Only concessions and permits are registered; all other
  /// maritime domain is in general use by law, so it counts as public.
  unknown;

  static BeachStatus parse(Object? v) {
    switch ('$v'.toLowerCase()) {
      case 'concession':
      case 'koncesija':
        return BeachStatus.concession;
      case 'permit':
      case 'dozvola':
      case 'koncesijsko_odobrenje':
        return BeachStatus.permit;
      case 'unknown':
      case 'nepoznato':
        return BeachStatus.unknown;
      default:
        return BeachStatus.public;
    }
  }
}

/// Surface and amenities used by the filters (codes written by
/// tool/sources/coast_beaches.py from OpenStreetMap tags).
enum BeachFeature {
  sand('sand', 'Pijesak', surface: true),
  pebble('pebble', 'Šljunak', surface: true),
  rock('rock', 'Stijene', surface: true),
  paved('paved', 'Uređena obala', surface: true),
  naturist('naturist', 'Naturistička'),
  dogs('dogs', 'Za pse'),
  wheelchair('wheelchair', 'Pristupačna'),
  lifeguard('lifeguard', 'Spasilac'),
  shower('shower', 'Tuš');

  const BeachFeature(this.code, this.label, {this.surface = false});
  final String code;
  final String label;

  /// Surfaces are alternatives (pijesak OR šljunak); amenities add up.
  final bool surface;

  static BeachFeature? fromCode(Object? c) {
    for (final f in values) {
      if (f.code == c) return f;
    }
    return null;
  }
}

class CadastralRef {
  /// Katastarska općina, e.g. "Bol".
  final String municipality;

  /// Katastarska čestica, e.g. "1234/5".
  final String parcel;

  /// Only part of the parcel is covered ("dio k.č.").
  final bool part;

  const CadastralRef(this.municipality, this.parcel, {this.part = false});

  @override
  String toString() =>
      'k.o. $municipality, k.č. $parcel${part ? ' (dio)' : ''}';
}

class Concession {
  final String holder;
  final String? activity;
  final DateTime? validFrom;
  final DateTime? validTo;
  final double? areaM2;
  final String? decision;
  final String? grantor;
  final String? annualFee;

  const Concession({
    required this.holder,
    this.activity,
    this.validFrom,
    this.validTo,
    this.areaM2,
    this.decision,
    this.grantor,
    this.annualFee,
  });

  bool isExpired([DateTime? now]) =>
      validTo != null && validTo!.isBefore(now ?? DateTime.now());

  factory Concession.fromJson(Map<String, dynamic> j) => Concession(
    holder: (j['holder'] ?? 'Nepoznato') as String,
    activity: j['activity'] as String?,
    validFrom: _date(j['validFrom']),
    validTo: _date(j['validTo']),
    areaM2: (j['areaM2'] as num?)?.toDouble(),
    decision: j['decision'] as String?,
    grantor: j['grantor'] as String?,
    annualFee: j['annualFee']?.toString(),
  );

  static DateTime? _date(Object? v) =>
      v == null ? null : DateTime.tryParse('$v');
}

class Beach {
  final String id;
  final String name;
  final BeachStatus status;
  final String? place;
  final String? municipality;
  final String? county;
  final String? beachType;
  final List<String> facilities;

  /// Filterable surface/amenities (subset of what [facilities] describes).
  final Set<BeachFeature> features;

  /// Permitted activities, e.g. "suncobrani, ležaljke (120 kom, 5 godina)".
  final List<String> permits;

  /// Free-text caveats from the source (partial parcels, temporary permits…).
  final String? note;
  final Concession? concession;
  final List<CadastralRef> cadastre;
  final String? source;
  final DateTime? updated;

  /// Marker position (point geometry, or centroid of the polygon).
  final LatLng point;

  /// Outer rings of the concession / beach area (one per parcel or part),
  /// empty when the source only has a point.
  final List<List<LatLng>> areas;

  const Beach({
    required this.id,
    required this.name,
    required this.status,
    required this.point,
    this.areas = const [],
    this.place,
    this.municipality,
    this.county,
    this.beachType,
    this.facilities = const [],
    this.features = const {},
    this.permits = const [],
    this.note,
    this.concession,
    this.cadastre = const [],
    this.source,
    this.updated,
  });

  bool get isConcession => status == BeachStatus.concession;

  bool get hasStatus => status != BeachStatus.unknown;

  /// A concession whose term has ended returns to general (public) use.
  BeachStatus effectiveStatus([DateTime? now]) =>
      status == BeachStatus.unknown ||
          (isConcession && (concession?.isExpired(now) ?? false))
      ? BeachStatus.public
      : status;

  String get subtitle =>
      [place, municipality, county].whereType<String>().toSet().join(', ');

  /// Parses one GeoJSON Feature. Returns null for unsupported geometry.
  static Beach? fromFeature(Map<String, dynamic> f, int index) {
    final props = (f['properties'] as Map?)?.cast<String, dynamic>() ?? {};
    final geom = (f['geometry'] as Map?)?.cast<String, dynamic>();
    if (geom == null) return null;

    LatLng? point;
    var rings = <List<LatLng>>[];
    final coords = geom['coordinates'];
    switch (geom['type']) {
      case 'Point':
        point = _ll(coords as List);
      case 'Polygon':
        rings = [_ring((coords as List).first as List)];
      case 'MultiPolygon':
        rings = (coords as List)
            .map((p) => _ring((p as List).first as List))
            .toList();
    }
    rings = rings.where((r) => r.length >= 3).toList();
    // Optional explicit pin position (e.g. the beach entrance), else the
    // centroid of the largest part.
    final pin = props['pin'];
    if (pin is List && pin.length >= 2) point ??= _ll(pin);
    if (point == null && rings.isNotEmpty) {
      point = _centroid(
        rings.reduce((a, b) => _bboxArea(a) >= _bboxArea(b) ? a : b),
      );
    }
    if (point == null) return null;

    final concessionJson = props['concession'];
    return Beach(
      id: '${props['id'] ?? f['id'] ?? 'beach-$index'}',
      name: (props['name'] ?? 'Plaža bez imena') as String,
      status: BeachStatus.parse(props['status']),
      point: point,
      areas: rings,
      place: props['place'] as String?,
      municipality: props['municipality'] as String?,
      county: props['county'] as String?,
      beachType: props['beachType'] as String?,
      facilities: ((props['facilities'] as List?) ?? const [])
          .map((e) => '$e')
          .toList(),
      features: {
        for (final c in (props['features'] as List?) ?? const [])
          ?BeachFeature.fromCode(c),
      },
      concession: concessionJson is Map
          ? Concession.fromJson(concessionJson.cast<String, dynamic>())
          : null,
      cadastre: ((props['cadastre'] as List?) ?? const [])
          .whereType<Map>()
          .map(
            (c) => CadastralRef(
              '${c['ko'] ?? ''}',
              '${c['kc'] ?? ''}',
              part: c['part'] == true,
            ),
          )
          .toList(),
      permits: ((props['permits'] as List?) ?? const [])
          .map((e) => '$e')
          .toList(),
      note: props['note'] as String?,
      source: props['source'] as String?,
      updated: props['updated'] == null
          ? null
          : DateTime.tryParse('${props['updated']}'),
    );
  }

  static LatLng _ll(List c) =>
      LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble());

  static List<LatLng> _ring(List c) => c.map((p) => _ll(p as List)).toList();

  static double _bboxArea(List<LatLng> r) {
    var minLat = 90.0, maxLat = -90.0, minLng = 180.0, maxLng = -180.0;
    for (final p in r) {
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
      if (p.longitude < minLng) minLng = p.longitude;
      if (p.longitude > maxLng) maxLng = p.longitude;
    }
    return (maxLat - minLat) * (maxLng - minLng);
  }

  static LatLng _centroid(List<LatLng> ring) {
    var lat = 0.0, lng = 0.0;
    for (final p in ring) {
      lat += p.latitude;
      lng += p.longitude;
    }
    return LatLng(lat / ring.length, lng / ring.length);
  }

  /// True when [p] lies inside the drawn area (used for taps on polygons).
  bool areaContains(LatLng p) => areas.any((r) => ringContains(r, p));
}

/// Ray-casting point-in-polygon test.
bool ringContains(List<LatLng> r, LatLng p) {
  var inside = false;
  for (var i = 0, j = r.length - 1; i < r.length; j = i++) {
    final a = r[i], b = r[j];
    if ((a.latitude > p.latitude) != (b.latitude > p.latitude) &&
        p.longitude <
            (b.longitude - a.longitude) *
                    (p.latitude - a.latitude) /
                    (b.latitude - a.latitude) +
                a.longitude) {
      inside = !inside;
    }
  }
  return inside;
}
