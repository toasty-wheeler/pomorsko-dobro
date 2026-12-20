import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pomorsko_dobro/data/beach_repository.dart';
import 'package:pomorsko_dobro/models/beach.dart';
import 'package:pomorsko_dobro/models/sea_quality.dart';
import 'package:pomorsko_dobro/ui/beach_sheet.dart';

void main() {
  final snapshot = SeaQuality.fromSnapshot(
    jsonDecode(File('assets/data/sea_quality.json').readAsStringSync())
        as Map<String, dynamic>,
  );

  group('sea quality', () {
    test('bundled snapshot covers the coast with graded sites', () {
      expect(snapshot.year, greaterThanOrEqualTo(2026));
      expect(snapshot.sites.length, greaterThan(1000));
      expect(
        snapshot.sites.map((s) => s.county).toSet(),
        SeaQuality.coastalCounties.values.toSet(),
      );
      for (final s in snapshot.sites) {
        expect(s.point.longitude, inInclusiveRange(13.4, 18.6), reason: s.name);
        expect(s.point.latitude, inInclusiveRange(42.3, 45.6), reason: s.name);
      }
    });

    test('live IZOR format: coastal, graded, first copy of a county only', () {
      final q = SeaQuality.fromIzor({
        'god': '2026',
        'zup': [
          {'ime': 'ISTARSKA ŽUPANIJA'},
          {'ime': 'Grad Zagreb'},
          {'ime': 'ISTARSKA ŽUPANIJA'},
        ],
        'markers': [
          {'lat': 45.42, 'lng': 13.51, 'lsta': 7283, 'locj': 1, 'lpla': 'Kravlji rt', 'lgrad': 'Umag', 'lpodr': 'Umag', 'lzup': 0},
          {'lat': 45.78, 'lng': 15.92, 'lsta': 1, 'locj': 2, 'lpla': 'Jarun', 'lgrad': 'Zagreb', 'lpodr': '', 'lzup': 1},
          {'lat': 45.2, 'lng': 13.9, 'lsta': 2, 'locj': 3, 'lpla': 'Jezero', 'lgrad': 'X', 'lpodr': '', 'lzup': 2},
          {'lat': 45.42, 'lng': 13.51, 'lsta': 3, 'locj': 0, 'lpla': 'Bez ocjene', 'lgrad': 'Umag', 'lpodr': '', 'lzup': 0},
        ],
      });
      expect(q.year, 2026);
      expect(q.live, isTrue);
      expect(q.sites.single.id, 7283);
      expect(q.sites.single.grade, SeaGrade.excellent);
      expect(q.sites.single.county, 'Istarska');
    });

    test('nearest site within range', () {
      final s = snapshot.sites.first;
      final near = LatLng(s.point.latitude + 0.001, s.point.longitude);
      final hit = snapshot.nearest(near);
      expect(hit, isNotNull);
      expect(hit!.$2, lessThan(200));
      expect(snapshot.nearest(const LatLng(45.8, 15.97)), isNull); // Zagreb
    });
  });

  group('coast beaches', () {
    final beaches = BeachRepository.parse(
      File('assets/data/beaches.geojson').readAsStringSync(),
    );
    final unknown = beaches.where((b) => !b.hasStatus).toList();

    test('thousands of beaches without status alongside the known ones', () {
      expect(unknown.length, greaterThan(2500));
      expect(beaches.where((b) => b.hasStatus).length, 181);
      expect(unknown.where((b) => b.id.startsWith('osm-')), isNotEmpty);
      expect(unknown.where((b) => b.id.startsWith('izor-')), isNotEmpty);
    });

    test('a beach is never shown both with and without status', () {
      const d = Distance();
      final known = beaches.where((b) => b.hasStatus).toList();
      for (final u in unknown) {
        for (final k in known) {
          expect(
            d.as(LengthUnit.Meter, u.point, k.point),
            greaterThan(150),
            reason: '${u.id} duplicates ${k.id}',
          );
        }
      }
    });

    testWidgets('sheet for a beach without status explains it and shows '
        'sea quality', (tester) async {
      final site = snapshot.sites.first;
      final beach = Beach(
        id: 'osm-x',
        name: 'Test plaža',
        status: BeachStatus.unknown,
        point: LatLng(site.point.latitude, site.point.longitude + 0.001),
      );
      tester.view.physicalSize = const Size(1080, 6000);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BeachDetails(beach: beach, seaQuality: snapshot),
          ),
        ),
      );
      expect(find.text('Javno – opća upotreba'), findsOneWidget);
      expect(find.textContaining('nema koncesije ni dozvole'), findsOneWidget);
      expect(find.text('Kakvoća mora'), findsOneWidget);
      expect(find.text(site.grade.label), findsOneWidget);
      expect(find.textContaining(site.name), findsOneWidget);
    });
  });
}
