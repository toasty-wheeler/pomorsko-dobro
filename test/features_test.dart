import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pomorsko_dobro/data/beach_repository.dart';
import 'package:pomorsko_dobro/data/sea_quality_service.dart';
import 'package:pomorsko_dobro/data/weather_service.dart';
import 'package:pomorsko_dobro/models/beach.dart';
import 'package:pomorsko_dobro/models/guide.dart';
import 'package:pomorsko_dobro/models/sea_quality.dart';
import 'package:pomorsko_dobro/models/weather.dart';
import 'package:pomorsko_dobro/ui/filter_sheet.dart';
import 'package:pomorsko_dobro/ui/map_screen.dart';
import 'package:pomorsko_dobro/ui/weather_view.dart';

const _weather = {
  'current': {
    'temperature_2m': 24.6,
    'weather_code': 1,
    'wind_speed_10m': 18.2,
    'wind_direction_10m': 40,
  },
  'daily': {
    'time': ['2026-07-01', '2026-07-02'],
    'weather_code': [0, 95],
    'temperature_2m_max': [29.1, 26.0],
    'temperature_2m_min': [21.0, null],
    'precipitation_probability_max': [0, 80],
    'wind_speed_10m_max': [20.0, 35.5],
    'wind_direction_10m_dominant': [135, 315],
    'uv_index_max': [8.2, 5.0],
  },
};

const _marine = {
  'current': {'sea_surface_temperature': 23.4, 'wave_height': 0.42},
  'daily': {
    'time': ['2026-07-02'],
    'wave_height_max': [1.3],
  },
};

Beach _b(Set<BeachFeature> f) => Beach(
  id: 'x',
  name: 'x',
  status: BeachStatus.unknown,
  point: const LatLng(43, 16),
  features: f,
);

void main() {
  group('filters', () {
    test('surfaces are alternatives, amenities are all required', () {
      const sandOrPebble = BeachFilters(
        features: {BeachFeature.sand, BeachFeature.pebble},
      );
      expect(sandOrPebble.matches(_b({BeachFeature.pebble}), hasExcellentSea: false), isTrue);
      expect(sandOrPebble.matches(_b({BeachFeature.rock}), hasExcellentSea: false), isFalse);
      expect(sandOrPebble.matches(_b({}), hasExcellentSea: false), isFalse);

      const dogsAndShower = BeachFilters(
        features: {BeachFeature.dogs, BeachFeature.shower},
      );
      expect(dogsAndShower.matches(_b({BeachFeature.dogs}), hasExcellentSea: false), isFalse);
      expect(
        dogsAndShower.matches(_b({BeachFeature.dogs, BeachFeature.shower}), hasExcellentSea: false),
        isTrue,
      );
      expect(dogsAndShower.count, 2);
    });

    test('excellent sea needs a nearby excellent site', () {
      const f = BeachFilters(excellentSea: true);
      expect(f.matches(_b({}), hasExcellentSea: true), isTrue);
      expect(f.matches(_b({}), hasExcellentSea: false), isFalse);
      expect(const BeachFilters().isEmpty, isTrue);
    });

    test('bundled data carries feature codes', () {
      final beaches = BeachRepository.parse(
        File('assets/data/beaches.geojson').readAsStringSync(),
      );
      int n(BeachFeature f) => beaches.where((b) => b.features.contains(f)).length;
      expect(n(BeachFeature.pebble), greaterThan(500));
      expect(n(BeachFeature.sand), greaterThan(50));
      expect(n(BeachFeature.naturist), greaterThan(50));
      // Known-status beaches inherit amenities from overlapping OSM beaches.
      expect(beaches.where((b) => b.hasStatus && b.features.isNotEmpty), isNotEmpty);
    });
  });

  test('a beach with no concession or permit registered is public', () {
    expect(_b({}).effectiveStatus(), BeachStatus.public);
    expect(_b({}).hasStatus, isFalse); // still drawn as a dot, not a pin
  });

  group('weather', () {
    test('parses Open-Meteo forecast and marine responses', () {
      final w = BeachWeather.fromOpenMeteo(_weather, _marine);
      expect(w.temp, 24.6);
      expect(w.code, 1);
      expect(w.seaTemp, 23.4);
      expect(w.wave, 0.42);
      expect(w.days, hasLength(2));
      expect(w.days[0].date, DateTime(2026, 7, 1));
      expect(w.days[0].waveMax, isNull); // marine has no 1 July
      expect(w.days[1].waveMax, 1.3);
      expect(w.days[1].tMin, isNull);
      expect(w.days[1].rainChance, 80);
      expect(weatherLabel(w.days[1].code), contains('Grmljavina'));
    });

    test('works without marine data', () {
      final w = BeachWeather.fromOpenMeteo(_weather);
      expect(w.seaTemp, isNull);
      expect(w.days.every((d) => d.waveMax == null), isTrue);
    });

    test('Adriatic wind names', () {
      expect(windName(40), 'bura'); // NE
      expect(windName(135), 'jugo'); // SE
      expect(windName(315), 'maestral'); // NW
      expect(windName(0), 'tramontana');
      expect(windName(359), 'tramontana');
    });

    test('service caches and survives a marine failure', () async {
      var calls = 0;
      final svc = WeatherService(
        client: MockClient((req) async {
          calls++;
          if (req.url.host.startsWith('marine')) return http.Response('', 500);
          return http.Response(jsonEncode(_weather), 200);
        }),
      );
      final w = await svc.forecast(const LatLng(43.5081, 16.4402));
      expect(w.temp, 24.6);
      expect(w.seaTemp, isNull);
      await svc.forecast(const LatLng(43.5079, 16.4399)); // same ~1 km cell
      expect(calls, 2);
    });
  });

  group('guide', () {
    test('direction words and distances', () {
      expect(directionWord(0), 'sjeverno');
      expect(directionWord(-45), 'sjeverozapadno');
      expect(directionWord(100), 'istočno');
      expect(directionWord(200), 'južno');
      expect(formatDistance(347), '350 m');
      expect(formatDistance(2440), '2,4 km');
      expect(formatDistance(15400), '15 km');
      final g = guideTo(const LatLng(43.0, 16.0), const LatLng(43.01, 16.0));
      expect(g.metres, closeTo(1112, 5));
      expect(directionWord(g.bearing), 'sjeverno');
    });
  });

  testWidgets('weather section shows now, days and retry when offline', (
    tester,
  ) async {
    var fail = true;
    final svc = WeatherService(
      client: MockClient((req) async {
        if (fail) throw const SocketException('offline');
        return http.Response(
          jsonEncode(req.url.host.startsWith('marine') ? _marine : _weather),
          200,
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WeatherSection(service: svc, point: const LatLng(43.5, 16.4)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('nije dostupna'), findsOneWidget);
    fail = false;
    await tester.tap(find.text('Pokušaj ponovo'));
    await tester.pumpAndSettle();
    expect(find.text('Pretežno vedro · zrak 25° · more 23°'), findsOneWidget);
    expect(find.text('bura 18 km/h · valovi 0,4 m'), findsOneWidget);
    expect(find.text('29° / 21°'), findsOneWidget);
    expect(find.text('val 1,3 m'), findsOneWidget);
  });

  testWidgets('filter sheet narrows the map and counts matches', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final data = File('assets/data/beaches.geojson').readAsStringSync();
    final beaches = BeachRepository.parse(data);
    final sand = beaches.where((b) => b.features.contains(BeachFeature.sand)).length;
    await tester.pumpWidget(
      MaterialApp(
        home: MapScreen(repository: _Repo(data), seaQuality: _NoSea()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Filteri'));
    await tester.pumpAndSettle();
    expect(find.text('Izvrsno more'), findsNothing); // no sea data loaded
    expect(find.text('Prikaži ${beaches.length} plaža'), findsOneWidget);
    await tester.tap(find.text('Pijesak'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Prikaži $sand plaža'));
    await tester.pumpAndSettle();
    expect(find.text('Filteri (1)'), findsOneWidget);
  });
}

class _NoSea extends SeaQualityService {
  @override
  Future<SeaQuality> load({DateTime? now}) async => SeaQuality.empty;
}

class _Repo extends BeachRepository {
  _Repo(this.data);
  final String data;

  @override
  Future<BeachLoadResult> load() async =>
      BeachLoadResult(BeachRepository.parse(data));
}
