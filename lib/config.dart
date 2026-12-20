/// Central configuration. Everything can be overridden at build time with
/// `--dart-define=KEY=value`, so the same binary can point at staging/production.
class AppConfig {
  /// Remote GeoJSON with beaches + concessions (see README "Data format").
  /// When empty, or when the request fails, the bundled asset is used.
  static const beachesUrl = String.fromEnvironment('BEACHES_URL');

  /// Bundled dataset (real data imported with tool/import_concessions.py).
  /// `--dart-define=BEACHES_ASSET=assets/data/beaches.sample.geojson
  /// --dart-define=DEMO_DATA=true` switches to the invented demo set.
  static const beachesAsset = String.fromEnvironment(
    'BEACHES_ASSET',
    defaultValue: 'assets/data/beaches.geojson',
  );

  /// True when running on the invented demo dataset: shows a warning banner.
  static const demoData = bool.fromEnvironment('DEMO_DATA');

  /// Says which areas the bundled data covers, so missing beaches elsewhere
  /// aren't read as "no concessions there".
  static const coverageNote = String.fromEnvironment(
    'COVERAGE_NOTE',
    defaultValue:
        'Status (koncesija/dozvole) zasad imaju: županijske koncesije u Istri, '
        'državne koncesije s portala MMPI te dozvole gradova i općina Crikvenica, '
        'Novi Vinodolski, Novalja, Posedarje, Zadar, Brela i Dubrovnik. '
        'Ostale plaže su javne – za njih nismo našli ni koncesiju ni dozvolu.',
  );

  /// Cadastral parcels (Državna geodetska uprava, INSPIRE CP WFS for
  /// anonymous users). The OSS map at oss.uredjenazemlja.hr/map shows the
  /// same parcels; its own OssWebServices endpoints need a DGU token.
  static const cadastreWfsUrl = String.fromEnvironment(
    'CADASTRE_WFS_URL',
    defaultValue: 'https://api.uredjenazemlja.hr/services/inspire/cp/wfs',
  );
  static const cadastreWfsType = 'cp:CadastralParcel';

  /// Parcels are only requested this close in (keeps requests small).
  static const cadastreMinZoom = 16.0;

  /// Public OSS map, opened from the detail sheet so users can check
  /// the official parcel record themselves.
  static const ossMapUrl = 'https://oss.uredjenazemlja.hr/map';

  /// Bathing-water quality (IZOR). The app asks for the annual grade under
  /// the Croatian regulation (p_ciklus=-1) of the current season.
  static const seaQualityUrl = String.fromEnvironment(
    'SEA_QUALITY_URL',
    defaultValue: 'https://vrtlac.izor.hr/ords/kakvoca/kakvoce_sve_json',
  );
  static Uri seaQualityUri(int year) => Uri.parse(seaQualityUrl).replace(
    queryParameters: {
      'p_jezik': 'hr',
      'p_god': '$year',
      'p_usif': '',
      'p_ciklus': '-1',
    },
  );
  static const seaQualityAsset = 'assets/data/sea_quality.json';

  /// Concessions, port areas and maritime-domain boundaries from the state
  /// portal (tool/sources/mmpi_portal.py).
  static const maritimeAsset = 'assets/data/maritime.geojson';

  /// The bundled overview tiles (assets/tiles) are OpenStreetMap tiles, so
  /// they are used only with the default OSM tile URL.
  static const bundledOverviewTiles =
      baseTilesUrl == 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

  /// IZOR's public page for one testing site (all samples of the season).
  static Uri seaSiteUri(int siteId, int year) => Uri.parse(
    'https://vrtlac.izor.hr/kakvoca/index.html'
    '?p_god=$year&p_ciklus=-1&p_lok_id=$siteId',
  );

  /// Weather and sea forecast (Open-Meteo: free, no key, non-commercial
  /// use; a commercial release needs their paid plan or another provider).
  static const weatherUrl = String.fromEnvironment(
    'WEATHER_URL',
    defaultValue: 'https://api.open-meteo.com/v1/forecast',
  );
  static const marineUrl = String.fromEnvironment(
    'MARINE_URL',
    defaultValue: 'https://marine-api.open-meteo.com/v1/marine',
  );

  /// Base map tiles.
  static const baseTilesUrl = String.fromEnvironment(
    'BASE_TILES_URL',
    defaultValue: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
  );
  static const userAgentPackage = 'hr.pomorskodobro.pomorsko_dobro';
}
