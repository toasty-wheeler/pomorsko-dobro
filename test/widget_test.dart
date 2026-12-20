import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:pomorsko_dobro/data/beach_repository.dart';
import 'package:pomorsko_dobro/data/cadastre_service.dart';
import 'package:pomorsko_dobro/data/sea_quality_service.dart';
import 'package:pomorsko_dobro/models/sea_quality.dart';
import 'package:pomorsko_dobro/models/beach.dart';
import 'package:pomorsko_dobro/ui/beach_sheet.dart';
import 'package:pomorsko_dobro/ui/map_screen.dart';

void main() {
  final sample = File('assets/data/beaches.sample.geojson').readAsStringSync();

  group('GeoJSON parsing', () {
    test('loads every demo feature with both statuses', () {
      final beaches = BeachRepository.parse(sample);
      expect(beaches.length, 16);
      expect(beaches.where((b) => b.isConcession), isNotEmpty);
      expect(beaches.where((b) => !b.isConcession), isNotEmpty);
      for (final b in beaches.where((b) => b.isConcession)) {
        expect(b.concession, isNotNull, reason: b.id);
      }
    });

    test('polygon gets a centroid and hit-testing works', () {
      final split = BeachRepository.parse(sample)
          .firstWhere((b) => b.areas.isNotEmpty);
      expect(split.areaContains(split.point), isTrue);
      expect(split.areaContains(const LatLng(45.8, 15.97)), isFalse);
    });

    test('expired concession counts as public use', () {
      final b = Beach(
        id: 'x',
        name: 'x',
        status: BeachStatus.concession,
        point: const LatLng(43, 16),
        concession: Concession(holder: 'h', validTo: DateTime(2020)),
      );
      expect(b.effectiveStatus(DateTime(2026)), BeachStatus.public);
      expect(b.effectiveStatus(DateTime(2019)), BeachStatus.concession);
    });

    test('ignores features without geometry', () {
      final out = BeachRepository.parse(
        '{"type":"FeatureCollection","features":[{"type":"Feature","properties":{}}]}',
      );
      expect(out, isEmpty);
    });
  });

  testWidgets('detail panel shows concession data', (tester) async {
    final beach = BeachRepository.parse(sample)
        .firstWhere((b) => b.isConcession && !b.concession!.isExpired());
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: BeachDetails(beach: beach)),
      ),
    );
    expect(find.text(beach.name), findsOneWidget);
    expect(find.text('Koncesija – posebna upotreba'), findsOneWidget);
    expect(find.text(beach.concession!.holder), findsOneWidget);
  });

  testWidgets('detail panel for a public beach has no concession block', (
    tester,
  ) async {
    final beach = BeachRepository.parse(sample)
        .firstWhere((b) => !b.isConcession);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: BeachDetails(beach: beach)),
      ),
    );
    expect(find.text('Javno – opća upotreba'), findsOneWidget);
    expect(find.text('Koncesionar'), findsNothing);
  });

  test('parses a real DGU WFS parcel response', () {
    final parcels = CadastreService.parse(
      File('test/fixtures/dgu_wfs_parcel_bol.json').readAsStringSync(),
    );
    expect(parcels, hasLength(1));
    final p = parcels.single;
    expect(p.label, '753/1');
    expect(p.municipalityCode, '301558');
    expect(p.areaM2, 22797);
    expect(p.ring.first.latitude, closeTo(43.2587, 0.001));
    expect(p.ring.first.longitude, closeTo(16.6314, 0.001));
  });

  test('reads importer output: multi-parcel concession + point beach', () {
    final beaches = BeachRepository.parse(
      File('test/fixtures/importer_output.geojson').readAsStringSync(),
    );
    expect(beaches, hasLength(2));
    final con = beaches.firstWhere((b) => b.isConcession);
    expect(con.areas, hasLength(2)); // k.č. 753/1 and 744/1
    // The importer's pin is inside a parcel, so the pin itself is tappable.
    expect(con.point, const LatLng(43.2568086, 16.6341383));
    expect(con.areaContains(con.point), isTrue);
    // A point inside each of the two parcels; and one in the sea nearby.
    expect(con.areaContains(const LatLng(43.2570737, 16.633664)), isTrue);
    expect(con.areaContains(const LatLng(43.2576285, 16.6345246)), isTrue);
    expect(con.areaContains(const LatLng(43.2540, 16.6340)), isFalse);
    expect(con.cadastre.map((c) => c.parcel), ['753/1', '744/1']);
    expect(con.concession!.validTo, DateTime(2033, 12, 31));
    final pub = beaches.firstWhere((b) => !b.isConcession);
    expect(pub.areas, isEmpty);
    expect(pub.point, const LatLng(43.364, 16.923));
  });

  test('explicit pin overrides the polygon centroid', () {
    final b = BeachRepository.parse('''
{"type":"FeatureCollection","features":[{"type":"Feature",
 "geometry":{"type":"MultiPolygon","coordinates":[[[[16.0,43.0],[16.01,43.0],[16.01,43.01],[16.0,43.0]]]]},
 "properties":{"name":"x","status":"public","pin":[16.5,43.5]}}]}
''').single;
    expect(b.point, const LatLng(43.5, 16.5));
  });

  group('bundled real data', () {
    final beaches = BeachRepository.parse(
      File('assets/data/beaches.geojson').readAsStringSync(),
    );
    final crikvenica = beaches.where((b) => b.id.startsWith('crikvenica-'));
    final istra = beaches.where((b) => b.id.startsWith('istra-'));

    test('Crikvenica: 35 spots, 1 concession, 34 with permits', () {
      expect(crikvenica, hasLength(35));
      final con = crikvenica.where((b) => b.isConcession).toList();
      expect(con.single.name, 'Plaža Kačjak');
      expect(con.single.concession!.validTo, DateTime(2028, 7, 13));
      expect(
        crikvenica.where((b) => b.status == BeachStatus.permit),
        hasLength(34),
      );
    });

    test('Istria: 50 beach concessions with named holders', () {
      expect(istra, hasLength(50));
      for (final b in istra) {
        expect(b.isConcession, isTrue, reason: b.id);
        expect(b.concession!.holder, isNot(contains('Nije navedeno')));
        expect(b.concession!.validTo, isNotNull, reason: b.id);
        expect(b.concession!.grantor, 'Istarska županija');
      }
      final lone = istra.firstWhere((b) => b.name.startsWith('uvala LONE'));
      expect(lone.concession!.holder, 'MAISTRA d.d. ROVINJ');
      expect(lone.cadastre.first.municipality, 'Rovinj');
    });

    test('Lika-Senj and Šibenik-Knin: located beach concessions', () {
      final byId = {for (final b in beaches) b.id: b};
      final zrce = byId['lsz-zrce']!;
      expect(zrce.concession!.holder, 'NAŠA IDEJA d.o.o.');
      expect(zrce.concession!.validTo, DateTime(2037, 4, 27));
      expect(zrce.areas, hasLength(2)); // surveyed land part + sea area
      expect(byId['lsz-strasko']!.concession!.holder, startsWith('HADRIA'));
      final spongiola = byId['skz-spongiola']!;
      expect(spongiola.concession!.validTo, DateTime(2027, 6, 13));
      expect(spongiola.cadastre.first.part, isTrue);
      expect(spongiola.point.latitude, closeTo(43.675, 0.01));
    });

    test('every spot has parcels and a pin inside its area, in its region', () {
      for (final b in beaches.where((b) => b.hasStatus)) {
        if (b.areas.isEmpty) {
          // Point-only spots (no parcels, or one too big to outline) say why.
          expect(
            b.note,
            anyOf(contains('ne navodi čestice'), contains('prikazana točkom')),
            reason: b.id,
          );
          continue;
        }
        expect(b.areaContains(b.point), isTrue, reason: b.id);
      }
      final vinjerac = beaches.where((b) => b.id.startsWith('posedarje-vinjerac-'));
      expect(vinjerac.map((b) => b.name), unorderedEquals(['Plaža Podmorje', 'Plaža Pištac']));
      for (final b in vinjerac) {
        expect(b.point.latitude, inInclusiveRange(44.25, 44.26), reason: b.id);
        expect(b.point.longitude, inInclusiveRange(15.45, 15.48), reason: b.id);
      }
      // Općina Posedarje: every beach of its 2025-2028 plan, permits only.
      final posedarje = beaches.where((b) => b.id.startsWith('posedarje-'));
      expect(posedarje.length, 10);
      for (final b in posedarje) {
        expect(b.status, BeachStatus.permit, reason: b.id);
        expect(b.permits, isNotEmpty, reason: b.id);
        expect(b.point.latitude, inInclusiveRange(44.18, 44.26), reason: b.id);
        expect(b.point.longitude, inInclusiveRange(15.41, 15.52), reason: b.id);
      }
      // Grad Novi Vinodolski: the beaches of its 2024-2028 draft plan.
      final novi = beaches.where((b) => b.id.startsWith('novi-vinodolski-'));
      expect(novi.length, 11);
      for (final b in novi) {
        expect(b.status, BeachStatus.permit, reason: b.id);
        expect(b.permits, isNotEmpty, reason: b.id);
        expect(b.point.latitude, inInclusiveRange(45.04, 45.14), reason: b.id);
        expect(b.point.longitude, inInclusiveRange(14.76, 14.90), reason: b.id);
      }
      // Općina Brela: plan 2024-2028, every beach drawn on k.o. Brela parcels.
      final brela = beaches.where((b) => b.id.startsWith('brela-'));
      expect(brela.length, 11);
      for (final b in brela) {
        expect(b.status, BeachStatus.permit, reason: b.id);
        expect(b.areas, isNotEmpty, reason: b.id);
        expect(b.point.latitude, inInclusiveRange(43.36, 43.39), reason: b.id);
        expect(b.point.longitude, inInclusiveRange(16.89, 16.94), reason: b.id);
      }
      // Grad Novalja: plan 2024-2028, from Lun to Metajna on Pag.
      final novalja = beaches.where((b) => b.id.startsWith('novalja-'));
      expect(novalja.length, 17);
      for (final b in novalja) {
        expect(b.status, BeachStatus.permit, reason: b.id);
        expect(b.permits, isNotEmpty, reason: b.id);
        expect(b.point.latitude, inInclusiveRange(44.49, 44.66), reason: b.id);
        expect(b.point.longitude, inInclusiveRange(14.76, 15.04), reason: b.id);
      }
      // Grad Zadar: adopted plan 2024-2028 (Glasnik 5/2024), beach spots only.
      final zadar = beaches.where((b) => b.id.startsWith('zadar-'));
      expect(zadar.length, 9);
      for (final b in zadar) {
        expect(b.status, BeachStatus.permit, reason: b.id);
        expect(b.permits, isNotEmpty, reason: b.id);
        expect(b.point.latitude, inInclusiveRange(44.10, 44.28), reason: b.id);
        expect(b.point.longitude, inInclusiveRange(14.76, 15.24), reason: b.id);
      }
      // Grad Dubrovnik: plan 2024-2028, mainland coast plus Elafiti.
      final dubrovnik = beaches.where((b) => b.id.startsWith('dubrovnik-'));
      expect(dubrovnik.length, 32);
      for (final b in dubrovnik) {
        expect(b.status, BeachStatus.permit, reason: b.id);
        expect(b.permits, isNotEmpty, reason: b.id);
        expect(b.point.latitude, inInclusiveRange(42.62, 42.75), reason: b.id);
        expect(b.point.longitude, inInclusiveRange(17.84, 18.14), reason: b.id);
      }
      // State concessions for beaches from pomorsko-dobro.mmpi.hr.
      final mmpi = {
        for (final b in beaches.where((b) => b.id.startsWith('mmpi-'))) b.name: b,
      };
      expect(mmpi.keys, unorderedEquals([
        'Plaža Žnjan', 'Plaža Kostabela', 'Plaža ispred hotela Medena',
      ]));
      expect(mmpi['Plaža Žnjan']!.concession!.holder, 'Žnjan d.o.o.');
      expect(mmpi['Plaža Kostabela']!.point.latitude, closeTo(45.34, 0.03));
      for (final b in mmpi.values) {
        expect(b.isConcession, isTrue, reason: b.id);
        expect(b.areas, isNotEmpty, reason: b.id);
      }
      for (final b in crikvenica) {
        expect(b.permits, isNotEmpty, reason: b.id);
        expect(b.point.latitude, inInclusiveRange(45.14, 45.24), reason: b.id);
        expect(b.point.longitude, inInclusiveRange(14.60, 14.73), reason: b.id);
      }
      for (final b in istra) {
        // Istrian coast: Savudrija to Medulin, Rabac on the east side.
        expect(b.point.latitude, inInclusiveRange(44.75, 45.52), reason: b.id);
        expect(b.point.longitude, inInclusiveRange(13.48, 14.20), reason: b.id);
      }
    });
  });

  testWidgets('permit beach panel lists planned permits and the note', (
    tester,
  ) async {
    final beach = BeachRepository.parse(
      File('assets/data/beaches.geojson').readAsStringSync(),
    ).firstWhere((b) => b.id == 'crikvenica-16');
    // Tall phone-like surface so the whole (lazily built) list is laid out.
    tester.view.physicalSize = const Size(1080, 6000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: BeachDetails(beach: beach)),
      ),
    );
    expect(find.text('Javno – s dozvolama za usluge'), findsOneWidget);
    expect(find.text('Planirane dozvole'), findsOneWidget);
    expect(
      find.text('suncobrani, ležaljke (150 kom, 2 godine)'),
      findsOneWidget,
    );
    expect(
      find.textContaining('do potpisivanja ugovora o koncesiji'),
      findsOneWidget,
    );
    expect(find.text('Koncesionar'), findsNothing);
  });

  testWidgets('tapping a pin shared by several spots opens a chooser', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final data = File('assets/data/beaches.geojson').readAsStringSync();
    await tester.pumpWidget(
      MaterialApp(
        home: MapScreen(
          repository: _StaticRepo(data),
          seaQuality: _NoSea(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Five Selce micro-locations share one parcel, hence one pin.
    final pin = find.bySemanticsLabel(
      RegExp(r'^Plaža Autokamp Selce \(mikrolokacija 1\)'),
    );
    expect(pin, findsOneWidget);
    // At the fitted zoom neighbouring pins overlap, so invoke this pin's own
    // handler rather than whatever is drawn on top at its centre.
    final onTap = tester
        .widget<GestureDetector>(
          find.descendant(of: pin, matching: find.byType(GestureDetector)),
        )
        .onTap!;
    onTap();
    await tester.pumpAndSettle();
    expect(find.text('5 mikrolokacije na ovom mjestu'), findsOneWidget);
    await tester.tap(find.text('Plaža Maslina'));
    await tester.pumpAndSettle();
    // The chooser closed and the picked spot's detail panel is open.
    expect(find.text('5 mikrolokacije na ovom mjestu'), findsNothing);
    expect(find.text('Plaža Maslina'), findsOneWidget);
    expect(find.text('Javno – s dozvolama za usluge'), findsOneWidget);
  });
  testWidgets('tapping a beach without status (a dot) opens its sheet', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final data = File('assets/data/beaches.geojson').readAsStringSync();
    final beaches = BeachRepository.parse(data);
    // A point-only beach (IZOR site) with a name no other beach shares.
    final target = beaches.firstWhere(
      (b) =>
          b.id.startsWith('izor-') &&
          beaches.where((o) => o.name == b.name).length == 1,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: MapScreen(repository: _StaticRepo(data), seaQuality: _NoSea()),
      ),
    );
    await tester.pumpAndSettle();
    // Search opens it once (and centres the map on it)...
    await tester.enterText(find.byType(TextField), target.name);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, target.name).first);
    await tester.pumpAndSettle();
    expect(find.textContaining('nema koncesije ni dozvole'), findsOneWidget);
    Navigator.of(tester.element(find.textContaining('nema koncesije ni dozvole'))).pop();
    await tester.pumpAndSettle();
    expect(find.textContaining('nema koncesije ni dozvole'), findsNothing);
    // ...then a tap on its dot in the middle of the map opens it again.
    final map = tester.getRect(find.byType(FlutterMap));
    await tester.tapAt(map.center);
    // flutter_map reports a single tap only after the double-tap timeout.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.textContaining('nema koncesije ni dozvole'), findsOneWidget);
    expect(find.text(target.name), findsWidgets);
  });
}

class _NoSea extends SeaQualityService {
  @override
  Future<SeaQuality> load({DateTime? now}) async => SeaQuality.empty;
}

class _StaticRepo extends BeachRepository {
  _StaticRepo(this.data);
  final String data;

  @override
  Future<BeachLoadResult> load() async =>
      BeachLoadResult(BeachRepository.parse(data));
}
