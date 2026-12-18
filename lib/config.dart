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
        'Zasad: županijske koncesije na plažama u Istri, Zrće i Straško '
        '(Novalja), plaža Spongiola (Krapanj) i dozvole Grada Crikvenice. '
        'Ostala obala još nije unesena.',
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

  /// Base map tiles.
  static const baseTilesUrl = String.fromEnvironment(
    'BASE_TILES_URL',
    defaultValue: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
  );
  static const userAgentPackage = 'hr.pomorskodobro.pomorsko_dobro';
}
