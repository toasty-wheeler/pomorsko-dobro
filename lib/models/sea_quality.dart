import 'package:latlong2/latlong.dart';

/// Bathing-water quality grade (Uredba o kakvoći mora za kupanje).
enum SeaGrade {
  excellent('Izvrsna'),
  good('Dobra'),
  sufficient('Zadovoljavajuća'),
  poor('Nezadovoljavajuća');

  const SeaGrade(this.label);
  final String label;

  /// IZOR codes grades 1 (izvrsna) to 4 (nezadovoljavajuća).
  static SeaGrade? fromCode(Object? v) => switch (v) {
    1 => excellent,
    2 => good,
    3 => sufficient,
    4 => poor,
    _ => null,
  };
}

/// One IZOR testing site: a named swimming spot sampled during the season.
class SeaSite {
  final int id;
  final String name;
  final String town;
  final String place;
  final String county;
  final LatLng point;
  final SeaGrade grade;

  const SeaSite({
    required this.id,
    required this.name,
    required this.town,
    required this.place,
    required this.county,
    required this.point,
    required this.grade,
  });

  String get subtitle =>
      [place, town, county].where((s) => s.isNotEmpty).toSet().join(', ');
}

class SeaQuality {
  /// Season the grades belong to.
  final int year;
  final List<SeaSite> sites;

  /// True when loaded live from IZOR, false for the bundled snapshot.
  final bool live;

  const SeaQuality({required this.year, required this.sites, this.live = false});

  static const empty = SeaQuality(year: 0, sites: []);

  /// IZOR county names (as in its "zup" list) kept by the app: the coast.
  static const coastalCounties = {
    'ISTARSKA ŽUPANIJA': 'Istarska',
    'PRIMORSKO - GORANSKA ŽUPANIJA': 'Primorsko-goranska',
    'LIČKO - SENJSKA ŽUPANIJA': 'Ličko-senjska',
    'ZADARSKA ŽUPANIJA': 'Zadarska',
    'ŠIBENSKO - KNINSKA ŽUPANIJA': 'Šibensko-kninska',
    'SPLITSKO - DALMATINSKA ŽUPANIJA': 'Splitsko-dalmatinska',
    'DUBROVAČKO - NERETVANSKA ŽUPANIJA': 'Dubrovačko-neretvanska',
  };

  /// The bundled snapshot written by tool/sources/sea_quality.py.
  factory SeaQuality.fromSnapshot(Map<String, dynamic> j) => SeaQuality(
    year: (j['year'] as num?)?.toInt() ?? 0,
    sites: [
      for (final s in (j['sites'] as List? ?? const []).whereType<Map>())
        if (SeaGrade.fromCode(s['grade']) case final g?)
          SeaSite(
            id: (s['id'] as num).toInt(),
            name: '${s['name'] ?? ''}',
            town: '${s['town'] ?? ''}',
            place: '${s['place'] ?? ''}',
            county: '${s['county'] ?? ''}',
            point: LatLng(
              (s['lat'] as num).toDouble(),
              (s['lng'] as num).toDouble(),
            ),
            grade: g,
          ),
    ],
  );

  /// IZOR's live `kakvoce_sve_json` response. Markers whose county is inland,
  /// or a later duplicate of a coastal county name (its lakes), are skipped.
  factory SeaQuality.fromIzor(Map<String, dynamic> j, {bool live = true}) {
    final zup = (j['zup'] as List? ?? const []).whereType<Map>().toList();
    final first = <String, int>{};
    for (var i = 0; i < zup.length; i++) {
      first.putIfAbsent('${zup[i]['ime']}', () => i);
    }
    final sites = <SeaSite>[];
    for (final m in (j['markers'] as List? ?? const []).whereType<Map>()) {
      final i = m['lzup'];
      if (i is! int || i < 0 || i >= zup.length) continue;
      final name = '${zup[i]['ime']}';
      final county = coastalCounties[name];
      final grade = SeaGrade.fromCode(m['locj']);
      if (county == null || first[name] != i || grade == null) continue;
      sites.add(
        SeaSite(
          id: (m['lsta'] as num).toInt(),
          name: '${m['lpla'] ?? ''}'.trim(),
          town: '${m['lgrad'] ?? ''}'.trim(),
          place: '${m['lpodr'] ?? ''}'.trim(),
          county: county,
          point: LatLng(
            (m['lat'] as num).toDouble(),
            (m['lng'] as num).toDouble(),
          ),
          grade: grade,
        ),
      );
    }
    return SeaQuality(
      year: int.tryParse('${j['god']}') ?? 0,
      sites: sites,
      live: live,
    );
  }

  /// Nearest testing site within [maxMetres] of [p], with its distance.
  (SeaSite, double)? nearest(LatLng p, {double maxMetres = 500}) {
    const d = Distance();
    (SeaSite, double)? best;
    for (final s in sites) {
      // Cheap reject before the real distance (0.01° ≈ 1 km).
      if ((s.point.latitude - p.latitude).abs() > 0.01 ||
          (s.point.longitude - p.longitude).abs() > 0.015) {
        continue;
      }
      final m = d.as(LengthUnit.Meter, p, s.point);
      if (m <= maxMetres && (best == null || m < best.$2)) best = (s, m);
    }
    return best;
  }
}
