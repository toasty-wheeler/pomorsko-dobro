import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:pomorsko_dobro/data/overview_tiles.dart';
import 'package:pomorsko_dobro/models/maritime.dart';
import 'package:pomorsko_dobro/ui/map_limits.dart';

void main() {
  group('maritime layer (pomorsko-dobro.mmpi.hr)', () {
    final areas = MaritimeArea.fromGeoJson(
      jsonDecode(File('assets/data/maritime.geojson').readAsStringSync())
          as Map<String, dynamic>,
    );

    test('has concessions, ports, sub-concessions and boundaries', () {
      int n(MaritimeCategory c) => areas.where((a) => a.category == c).length;
      expect(areas.length, greaterThan(800));
      expect(n(MaritimeCategory.marina), greaterThan(30));
      expect(n(MaritimeCategory.aquaculture), greaterThan(10));
      expect(n(MaritimeCategory.port), greaterThan(40));
      expect(n(MaritimeCategory.boundary), greaterThan(400));
      expect(n(MaritimeCategory.subconcession), greaterThan(0));
      expect(n(MaritimeCategory.other), lessThan(10));
    });

    test('concessions carry holder, end date and decisions', () {
      final kornati = areas.firstWhere(
        (a) => a.name.startsWith('Sidreni sustav NP Kornati'),
      );
      expect(kornati.holder, contains('NACIONALNI PARK KORNATI'));
      expect(kornati.validTo, DateTime(2038, 3, 13));
      expect(kornati.decisions.first.url, startsWith('https://narodne-novine'));
      expect(kornati.contains(kornati.anchor) || kornati.polygons.isNotEmpty, isTrue);
    });

    test('every feature is on the Croatian coast', () {
      for (final a in areas) {
        expect(a.anchor.latitude, inInclusiveRange(42.0, 46.0), reason: a.id);
        expect(a.anchor.longitude, inInclusiveRange(13.0, 19.6), reason: a.id);
      }
    });
  });

  group('pan limit', () {
    test('Croatian cities are inside, Italy and Bosnia are not', () {
      for (final (lon, lat) in [
        (15.98, 45.81), // Zagreb
        (14.44, 45.33), // Rijeka
        (13.85, 44.87), // Pula
        (16.44, 43.51), // Split
        (18.09, 42.65), // Dubrovnik
        (16.25, 42.39), // Palagruža
        (19.00, 45.35), // Vukovar
      ]) {
        expect(CroatiaConstraint.contains(lon, lat), isTrue, reason: '$lon $lat');
      }
      for (final (lon, lat) in [
        (12.33, 45.44), // Venice
        (13.52, 43.62), // Ancona
        (14.21, 42.46), // Pescara
        (17.19, 44.77), // Banja Luka
        (18.41, 43.86), // Sarajevo
        (19.04, 47.50), // Budapest
      ]) {
        expect(CroatiaConstraint.contains(lon, lat), isFalse, reason: '$lon $lat');
      }
    });

    test('a centre outside is pulled back to the outline', () {
      final (lon, lat) = CroatiaConstraint.nearest(12.33, 45.44); // Venice
      expect(lon, greaterThan(13.0));
      expect(lat, inInclusiveRange(44.9, 45.7));
    });
  });

  test('bundled overview tiles match their index', () {
    final index = jsonDecode(File('assets/tiles/index.json').readAsStringSync())
        as Map<String, dynamic>;
    final ranges = index['ranges'] as Map<String, dynamic>;
    var count = 0;
    for (final e in ranges.entries) {
      final [x0, x1, y0, y1] = [for (final v in e.value as List) v as int];
      for (var x = x0; x <= x1; x++) {
        for (var y = y0; y <= y1; y++) {
          expect(File('assets/tiles/${e.key}_${x}_$y.png').existsSync(), isTrue);
          count++;
        }
      }
    }
    expect(count, greaterThan(100));
    // Not yet loaded: falls back to the network.
    expect(OverviewTileProvider.bundledPath(const TileCoordinates(70, 45, 7)), isNull);
    expect(LatLng(0, 0), isNotNull);
  });
}
