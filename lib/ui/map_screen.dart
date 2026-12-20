import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../config.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import '../data/beach_repository.dart';
import '../data/cadastre_service.dart';
import '../data/overview_tiles.dart';
import '../data/sea_quality_service.dart';
import '../data/weather_service.dart';
import '../models/guide.dart';
import '../models/maritime.dart';
import '../models/parcel.dart';
import '../models/beach.dart';
import '../models/sea_quality.dart';
import 'beach_sheet.dart';
import 'filter_sheet.dart';
import 'info_sheet.dart';
import 'map_limits.dart';
import 'maritime_view.dart';
import 'sea_quality_view.dart';
import 'status_style.dart';

enum BeachFilter { all, public, permit, concession }

class MapScreen extends StatefulWidget {
  const MapScreen({
    super.key,
    this.repository,
    this.cadastre,
    this.seaQuality,
    this.weather,
  });

  /// Injectable for tests.
  final WeatherService? weather;
  final BeachRepository? repository;
  final CadastreService? cadastre;
  final SeaQualityService? seaQuality;

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  /// The Adriatic coast and islands, framed on first launch.
  static final _coast = LatLngBounds(
    const LatLng(42.40, 13.45),
    const LatLng(45.55, 18.55),
  );

  final _map = MapController();
  final _search = TextEditingController();
  final _searchFocus = FocusNode();

  List<Beach> _beaches = const [];
  bool _loading = true;
  String? _warning;
  BeachFilter _filter = BeachFilter.all;
  bool _showCadastre = false;
  bool _showSea = false;
  bool _showMaritime = false;
  List<MaritimeArea> _maritime = const [];
  final _tiles = OverviewTileProvider();
  SeaQuality _sea = SeaQuality.empty;
  LatLng? _me;
  bool _bannerClosed = false;
  BeachFilters _filters = const BeachFilters();

  /// Beaches whose nearest IZOR site (≤ 500 m) is graded excellent.
  Set<String> _excellent = const {};

  late final WeatherService _weather = widget.weather ?? WeatherService();

  /// Offline guidance: GPS stream towards [_guideTo].
  Beach? _guideTo;
  StreamSubscription<Position>? _guideSub;

  String get _bannerText => [
    if (AppConfig.demoData)
      'DEMO podaci – nazivi koncesionara i odluke su izmišljeni.'
    else if (AppConfig.coverageNote.isNotEmpty)
      AppConfig.coverageNote,
    ?_warning,
  ].join(' ');

  late final CadastreService _cadastre = widget.cadastre ?? CadastreService();
  List<Parcel> _parcels = const [];
  final Map<String, Parcel> _parcelCache = {};
  final List<LatLngBounds> _parcelAreas = [];
  bool _parcelsLoading = false;
  Timer? _parcelDebounce;
  int _parcelRequest = 0;

  @override
  void initState() {
    super.initState();
    _load();
    _loadSea();
    OverviewTileProvider.preload();
    _search.addListener(() => setState(() {}));
    _searchFocus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    _parcelDebounce?.cancel();
    _guideSub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await (widget.repository ?? BeachRepository()).load();
      if (!mounted) return;
      setState(() {
        _beaches = res.beaches;
        _warning = res.warning;
        if (_sea.sites.isNotEmpty) _excellent = _excellentIds();
      });
      _frameData();
    } catch (_) {
      if (mounted) setState(() => _warning = 'Podaci o plažama nisu učitani.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Concessions, ports and boundaries from pomorsko-dobro.mmpi.hr, read
  /// the first time the layer is switched on. Beach concessions are skipped:
  /// they are part of the beach data.
  Future<void> _loadMaritime() async {
    if (_maritime.isNotEmpty) return;
    try {
      final j =
          jsonDecode(await rootBundle.loadString(AppConfig.maritimeAsset))
              as Map<String, dynamic>;
      final areas = MaritimeArea.fromGeoJson(j)
          .where((a) => a.category != MaritimeCategory.beach)
          .toList();
      if (mounted) setState(() => _maritime = areas);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Sloj pomorskog dobra nije učitan.')),
        );
      }
    }
  }

  Future<void> _loadSea() async {
    try {
      final q = await (widget.seaQuality ?? SeaQualityService()).load();
      if (!mounted) return;
      setState(() {
        _sea = q;
        _excellent = _excellentIds();
      });
    } catch (_) {
      // Sea quality is extra information; the map works without it.
    }
  }

  /// Frames the loaded beaches (e.g. only Crikvenica while data is partial).
  void _frameData() {
    if (_beaches.isEmpty) return;
    final bounds = LatLngBounds.fromPoints([for (final b in _beaches) b.point]);
    try {
      _map.fitCamera(
        CameraFit.bounds(
          bounds: bounds,
          padding: const EdgeInsets.fromLTRB(40, 220, 40, 160),
          maxZoom: 13,
        ),
      );
    } catch (_) {
      // Map not laid out yet: the initial coast framing stays.
    }
  }

  Set<String> _excellentIds() => {
    for (final b in _beaches)
      if (_sea.nearest(b.point)?.$1.grade == SeaGrade.excellent) b.id,
  };

  bool _matchesFilter(Beach b) =>
      _matchesStatus(b) &&
      _filters.matches(b, hasExcellentSea: _excellent.contains(b.id));

  bool _matchesStatus(Beach b) {
    final s = b.effectiveStatus();
    return switch (_filter) {
      BeachFilter.all => true,
      BeachFilter.public => s == BeachStatus.public,
      BeachFilter.permit => s == BeachStatus.permit,
      BeachFilter.concession => s == BeachStatus.concession,
    };
  }

  List<Beach> get _visible => _beaches.where(_matchesFilter).toList();

  List<Beach> get _searchResults {
    final q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return const [];
    return _beaches
        .where(
          (b) =>
              b.name.toLowerCase().contains(q) ||
              b.subtitle.toLowerCase().contains(q) ||
              (b.concession?.holder.toLowerCase().contains(q) ?? false),
        )
        .take(8)
        .toList();
  }

  /// Opens [b], or a chooser when several micro-locations share its pin
  /// (plans often list several spots on the same parcel).
  void _openAt(Beach b) {
    const d = Distance();
    final here = _visible
        .where((o) => d.as(LengthUnit.Meter, o.point, b.point) < 3)
        .toList();
    if (here.length > 1) {
      _choose(here);
    } else {
      _open(b);
    }
  }

  void _choose(List<Beach> options) {
    _searchFocus.unfocus();
    showModalBottomSheet<Beach>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                '${options.length} mikrolokacije na ovom mjestu',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final o in options)
                    ListTile(
                      leading: Icon(
                        StatusStyle.of(o).icon,
                        color: StatusStyle.of(o).color,
                      ),
                      title: Text(o.name),
                      subtitle: Text(StatusStyle.of(o).label),
                      onTap: () => Navigator.pop(context, o),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ).then((picked) {
      if (picked != null && mounted) _open(picked);
    });
  }

  void _open(Beach b) {
    _searchFocus.unfocus();
    _map.move(b.point, _map.camera.zoom < 13 ? 14 : _map.camera.zoom);
    showBeachSheet(
      context,
      b,
      userLocation: _me,
      cadastre: _cadastre,
      seaQuality: _sea,
      weather: _weather,
      onGuide: () => _startGuide(b),
    );
  }

  Future<void> _openFilters() async {
    final f = await showFilterSheet(
      context,
      initial: _filters,
      seaAvailable: _sea.sites.isNotEmpty,
      countMatches: (f) => _beaches
          .where(
            (b) =>
                _matchesStatus(b) &&
                f.matches(b, hasExcellentSea: _excellent.contains(b.id)),
          )
          .length,
    );
    if (f != null && mounted) setState(() => _filters = f);
  }

  /// Asks for location; null (after telling the user why) when unavailable.
  Future<bool> _locationAllowed() async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await Geolocator.isLocationServiceEnabled()) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Uključite lokaciju na uređaju.')),
      );
      return false;
    }
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.denied ||
        perm == LocationPermission.deniedForever) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Bez dozvole za lokaciju ne možemo vas prikazati.'),
        ),
      );
      return false;
    }
    return true;
  }

  /// Follows GPS towards the beach. GPS needs no internet, and the map
  /// tiles already viewed stay in the on-device cache.
  Future<void> _startGuide(Beach b) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (!await _locationAllowed() || !mounted) return;
      await _guideSub?.cancel();
      setState(() => _guideTo = b);
      _guideSub =
          Geolocator.getPositionStream(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.high,
              distanceFilter: 5,
            ),
          ).listen(
            (pos) {
              if (!mounted) return;
              final me = LatLng(pos.latitude, pos.longitude);
              final first = _me == null;
              setState(() => _me = me);
              if (first) _frameGuide();
            },
            onError: (_) => messenger.showSnackBar(
              const SnackBar(content: Text('Lokacija trenutno nije dostupna.')),
            ),
          );
      _frameGuide();
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Lokacija trenutno nije dostupna.')),
      );
    }
  }

  void _frameGuide() {
    final to = _guideTo;
    if (to == null) return;
    final me = _me;
    if (me == null) {
      _map.move(to.point, 14);
      return;
    }
    _map.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints([me, to.point]),
        padding: const EdgeInsets.fromLTRB(48, 260, 48, 160),
        maxZoom: 17,
      ),
    );
  }

  void _stopGuide() {
    _guideSub?.cancel();
    _guideSub = null;
    setState(() => _guideTo = null);
  }

  void _onCameraChanged() {
    _parcelDebounce?.cancel();
    if (!_showCadastre) return;
    _parcelDebounce = Timer(const Duration(milliseconds: 500), _loadParcels);
  }

  Future<void> _loadParcels() async {
    final camera = _map.camera;
    if (!_showCadastre || camera.zoom < AppConfig.cadastreMinZoom) {
      if (_parcels.isNotEmpty) setState(() => _parcels = const []);
      return;
    }
    final view = camera.visibleBounds;
    // DGU's WFS takes ~15 s per request, so reuse areas already loaded.
    if (_parcelAreas.any((a) => a.containsBounds(view))) {
      setState(() => _parcels = _parcelCache.values.toList());
      return;
    }
    // Fetch a padded area so small pans don't need a new request.
    final padLat = (view.north - view.south) / 2;
    final padLng = (view.east - view.west) / 2;
    final area = LatLngBounds(
      LatLng(view.south - padLat, view.west - padLng),
      LatLng(view.north + padLat, view.east + padLng),
    );
    final req = ++_parcelRequest;
    setState(() => _parcelsLoading = true);
    try {
      final parcels = await _cadastre.parcelsIn(area, count: 1000);
      if (!mounted) return;
      if (_parcelCache.length > 5000) {
        _parcelCache.clear();
        _parcelAreas.clear();
      }
      for (final p in parcels) {
        _parcelCache[p.id] = p;
      }
      // A full page may be truncated, so only remember complete areas.
      if (parcels.length < 1000) _parcelAreas.add(area);
      if (req == _parcelRequest && _showCadastre) {
        setState(() => _parcels = _parcelCache.values.toList());
      }
    } catch (_) {
      if (mounted && req == _parcelRequest) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Katastarske čestice trenutno nisu dostupne.'),
          ),
        );
      }
    } finally {
      if (mounted && req == _parcelRequest) {
        setState(() => _parcelsLoading = false);
      }
    }
  }

  void _onMapTap(TapPosition _, LatLng p) {
    _searchFocus.unfocus();
    final hits = _visible.where((b) => b.areaContains(p)).toList();
    if (hits.length == 1) return _open(hits.single);
    if (hits.length > 1) return _choose(hits);
    if (_dotAt(p) case final hit?) {
      return switch (hit) {
        Beach b => _openAt(b),
        SeaSite s => showSeaSiteSheet(context, s, _sea.year),
        _ => null,
      };
    }
    if (_showMaritime) {
      if (maritimeAt(_map.camera, _maritime, p) case final a?) {
        showMaritimeSheet(context, a);
        return;
      }
    }
    if (_showCadastre) {
      for (final parcel in _parcels) {
        if (parcel.contains(p)) {
          showParcelSheet(context, parcel);
          return;
        }
      }
    }
  }

  /// Beach dot or sea-quality dot within finger reach of [p], nearest first.
  Object? _dotAt(LatLng p) {
    final camera = _map.camera;
    final tap = camera.latLngToScreenOffset(p);
    const reach = 18.0;
    Object? best;
    var bestD = reach;
    void consider(Object o, LatLng at) {
      if ((at.latitude - p.latitude).abs() > 0.5) return; // cheap reject
      final d = (camera.latLngToScreenOffset(at) - tap).distance;
      if (d <= bestD) {
        best = o;
        bestD = d;
      }
    }

    if (_showSea) {
      for (final s in _sea.sites) {
        consider(s, s.point);
      }
    }
    for (final b in _visible) {
      if (!b.hasStatus) consider(b, b.point);
    }
    return best;
  }

  Future<void> _locate() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (!await _locationAllowed()) return;
      final pos = await Geolocator.getCurrentPosition();
      if (!mounted) return;
      final me = LatLng(pos.latitude, pos.longitude);
      setState(() => _me = me);
      _map.move(me, 13);
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Lokacija trenutno nije dostupna.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    final known = visible.where((b) => b.hasStatus).toList();
    final others = visible.where((b) => !b.hasStatus).toList();
    return Scaffold(
      body: Stack(
        children: [
          FlutterMap(
            mapController: _map,
            options: MapOptions(
              // Inside the pan limit (flutter_map asserts the first camera
              // already satisfies it); the fit below then frames the coast.
              initialCenter: const LatLng(44.6, 15.4),
              initialCameraFit: CameraFit.bounds(
                bounds: _coast,
                // Leave room for the search bar/filters above and legend below.
                padding: const EdgeInsets.fromLTRB(16, 190, 16, 120),
              ),
              minZoom: 6,
              maxZoom: 19,
              cameraConstraint: const CroatiaConstraint(),
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
              ),
              onTap: _onMapTap,
              onPositionChanged: (_, _) => _onCameraChanged(),
            ),
            children: [
              TileLayer(
                urlTemplate: AppConfig.baseTilesUrl,
                userAgentPackageName: AppConfig.userAgentPackage,
                maxNativeZoom: 19,
                tileProvider: AppConfig.bundledOverviewTiles ? _tiles : null,
              ),
              if (_showCadastre)
                PolygonLayer(
                  polygons: [
                    for (final parcel in _parcels)
                      Polygon(
                        points: parcel.ring,
                        color: const Color(0x140B5C8C),
                        borderColor: const Color(0xFF0B5C8C),
                        borderStrokeWidth: 1,
                      ),
                  ],
                ),
              if (_showMaritime) MaritimeLayer(areas: _maritime),
              _OtherBeachesLayer(beaches: others),
              PolygonLayer(
                polygons: [
                  for (final b in known)
                    for (final ring in b.areas)
                      Polygon(
                        points: ring,
                        color: StatusStyle.of(b).color.withValues(alpha: 0.30),
                        borderColor: StatusStyle.of(b).color,
                        borderStrokeWidth: 2,
                      ),
                ],
              ),
              MarkerLayer(
                markers: [
                  for (final b in known)
                    Marker(
                      point: b.point,
                      width: 44,
                      height: 44,
                      alignment: Alignment.topCenter,
                      child: _BeachPin(beach: b, onTap: () => _openAt(b)),
                    ),
                ],
              ),
              if (_showSea) _SeaLayer(sites: _sea.sites),
              if (_guideTo != null && _me != null)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: [_me!, _guideTo!.point],
                      strokeWidth: 4,
                      color: const Color(0xFF1D6FD1),
                      pattern: StrokePattern.dashed(segments: const [12, 8]),
                    ),
                  ],
                ),
              MarkerLayer(
                markers: [
                  if (_me != null)
                    Marker(
                      point: _me!,
                      width: 22,
                      height: 22,
                      child: const _MeDot(),
                    ),
                ],
              ),
              SafeArea(
                child: ExpandableAttributionLayer(
                  alignment: Alignment.bottomLeft,
                  expandedBuilder: (context) => Text(
                    [
                      '© OpenStreetMap suradnici',
                      if (_showCadastre) 'Katastar © DGU',
                      if (_showSea) 'Kakvoća mora © IZOR',
                      if (_showMaritime) 'Pomorsko dobro © MMPI',
                    ].join(' · '),
                  ),
                ),
              ),
            ],
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SearchBar(
                    controller: _search,
                    focusNode: _searchFocus,
                    onInfo: () => showInfoSheet(context),
                  ),
                  if (_searchFocus.hasFocus && _searchResults.isNotEmpty)
                    _SearchResults(results: _searchResults, onPick: _open),
                  const SizedBox(height: 8),
                  _FilterChips(
                    value: _filter,
                    onChanged: (f) => setState(() => _filter = f),
                    extraCount: _filters.count,
                    onMore: _openFilters,
                  ),
                  if (_guideTo != null) ...[
                    const SizedBox(height: 8),
                    _GuideCard(
                      beach: _guideTo!,
                      me: _me,
                      onStop: _stopGuide,
                      onFrame: _frameGuide,
                    ),
                  ],
                  if (!_bannerClosed && _bannerText.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    _Banner(
                      text: _bannerText,
                      warning: AppConfig.demoData || _warning != null,
                      onClose: () => setState(() => _bannerClosed = true),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (_loading) const Center(child: CircularProgressIndicator()),
          if (_parcelsLoading)
            const Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: LinearProgressIndicator(minHeight: 3),
            ),
          Positioned(
            left: 12,
            bottom: 40,
            child: SafeArea(
              child: _Legend(
                beaches: _beaches,
                seaYear: _showSea ? _sea.year : null,
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FloatingActionButton.small(
            heroTag: 'maritime',
            tooltip: 'Luke, koncesije i granice pomorskog dobra',
            onPressed: () {
              setState(() => _showMaritime = !_showMaritime);
              if (_showMaritime) _loadMaritime();
            },
            child: Icon(
              _showMaritime ? Icons.anchor : Icons.anchor_outlined,
            ),
          ),
          const SizedBox(height: 12),
          FloatingActionButton.small(
            heroTag: 'sea',
            tooltip: 'Kakvoća mora',
            onPressed: () {
              setState(() => _showSea = !_showSea);
              if (_showSea && _sea.sites.isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Podaci o kakvoći mora još se učitavaju.'),
                  ),
                );
              }
            },
            child: Icon(
              _showSea ? Icons.water_drop : Icons.water_drop_outlined,
            ),
          ),
          const SizedBox(height: 12),
          FloatingActionButton.small(
            heroTag: 'cadastre',
            tooltip: 'Katastarske čestice',
            onPressed: () {
              setState(() {
                _showCadastre = !_showCadastre;
                if (!_showCadastre) _parcels = const [];
              });
              if (_showCadastre) {
                if (_map.camera.zoom < AppConfig.cadastreMinZoom) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Katastarske čestice: približite kartu '
                        '(npr. dodirnite plažu).',
                      ),
                    ),
                  );
                }
                _loadParcels();
              }
            },
            child: Icon(_showCadastre ? Icons.layers : Icons.layers_outlined),
          ),
          const SizedBox(height: 12),
          FloatingActionButton(
            heroTag: 'locate',
            tooltip: 'Moja lokacija',
            onPressed: _locate,
            child: const Icon(Icons.my_location),
          ),
        ],
      ),
    );
  }
}

/// Beaches without a legal status: light dots at every zoom (thousands of
/// them, so no widget pins), plus their outlines once zoomed in.
class _OtherBeachesLayer extends StatelessWidget {
  const _OtherBeachesLayer({required this.beaches});
  final List<Beach> beaches;

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    final zoom = camera.zoom;
    final view = camera.visibleBounds;
    final inView = [
      for (final b in beaches)
        if (view.contains(b.point)) b,
    ];
    final color = StatusStyle.unregistered.color;
    return Stack(
      children: [
        if (zoom >= 13)
          PolygonLayer(
            polygons: [
              for (final b in inView)
                for (final ring in b.areas)
                  Polygon(
                    points: ring,
                    color: color.withValues(alpha: 0.18),
                    borderColor: color,
                    borderStrokeWidth: 1.5,
                  ),
            ],
          ),
        CircleLayer(
          circles: [
            for (final b in inView)
              CircleMarker(
                point: b.point,
                radius: zoom < 9 ? 2.5 : (zoom < 12 ? 4 : 6),
                color: color,
                borderColor: Colors.white,
                borderStrokeWidth: zoom < 9 ? 0 : 1.5,
              ),
          ],
        ),
      ],
    );
  }
}

/// IZOR testing sites coloured by their annual grade.
class _SeaLayer extends StatelessWidget {
  const _SeaLayer({required this.sites});
  final List<SeaSite> sites;

  @override
  Widget build(BuildContext context) {
    final zoom = MapCamera.of(context).zoom;
    return CircleLayer(
      circles: [
        for (final s in sites)
          CircleMarker(
            point: s.point,
            radius: zoom < 9 ? 4 : 7,
            color: seaGradeColor(s.grade),
            borderColor: Colors.white,
            borderStrokeWidth: 2,
          ),
      ],
    );
  }
}

class _BeachPin extends StatelessWidget {
  const _BeachPin({required this.beach, required this.onTap});
  final Beach beach;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = StatusStyle.of(beach);
    return Semantics(
      button: true,
      label: '${beach.name}, ${s.label}',
      child: GestureDetector(
        onTap: onTap,
        child: Stack(
          alignment: Alignment.topCenter,
          children: [
            Icon(
              Icons.location_on,
              size: 44,
              color: s.color,
              shadows: const [Shadow(blurRadius: 4, color: Colors.black38)],
            ),
            Padding(
              padding: const EdgeInsets.only(top: 9),
              child: Icon(s.icon, size: 16, color: Colors.white),
            ),
          ],
        ),
      ),
    );
  }
}

class _MeDot extends StatelessWidget {
  const _MeDot();
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: const Color(0xFF1A73E8),
      shape: BoxShape.circle,
      border: Border.all(color: Colors.white, width: 3),
      boxShadow: const [BoxShadow(blurRadius: 4, color: Colors.black26)],
    ),
  );
}

class _SearchBar extends StatelessWidget {
  const _SearchBar({
    required this.controller,
    required this.focusNode,
    required this.onInfo,
  });
  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onInfo;

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 3,
      borderRadius: BorderRadius.circular(28),
      color: Theme.of(context).colorScheme.surface,
      child: Row(
        children: [
          const SizedBox(width: 16),
          const Icon(Icons.search),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                hintText: 'Pomorsko dobro – traži plažu ili mjesto',
                border: InputBorder.none,
              ),
            ),
          ),
          if (controller.text.isNotEmpty)
            IconButton(
              tooltip: 'Obriši',
              icon: const Icon(Icons.close),
              onPressed: controller.clear,
            ),
          IconButton(
            tooltip: 'Javno ili koncesija?',
            icon: const Icon(Icons.help_outline),
            onPressed: onInfo,
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}

class _SearchResults extends StatelessWidget {
  const _SearchResults({required this.results, required this.onPick});
  final List<Beach> results;
  final ValueChanged<Beach> onPick;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(top: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final b in results)
            ListTile(
              dense: true,
              leading: Icon(
                StatusStyle.of(b).icon,
                color: StatusStyle.of(b).color,
              ),
              title: Text(b.name),
              subtitle: Text(
                b.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Text(StatusStyle.of(b).short),
              onTap: () => onPick(b),
            ),
        ],
      ),
    );
  }
}

class _FilterChips extends StatelessWidget {
  const _FilterChips({
    required this.value,
    required this.onChanged,
    required this.extraCount,
    required this.onMore,
  });
  final BeachFilter value;
  final ValueChanged<BeachFilter> onChanged;

  /// Surface/amenity/sea filters active in the filter sheet.
  final int extraCount;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    Widget chip(BeachFilter f, String label, [StatusStyle? s]) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        selected: value == f,
        onSelected: (_) => onChanged(f),
        avatar: s == null ? null : Icon(s.icon, color: s.color, size: 18),
        label: Text(label),
        backgroundColor: Theme.of(context).colorScheme.surface,
        elevation: 2,
      ),
    );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilterChip(
              selected: extraCount > 0,
              onSelected: (_) => onMore(),
              avatar: const Icon(Icons.tune, size: 18),
              label: Text(extraCount > 0 ? 'Filteri ($extraCount)' : 'Filteri'),
              backgroundColor: Theme.of(context).colorScheme.surface,
              elevation: 2,
              showCheckmark: false,
            ),
          ),
          chip(BeachFilter.all, 'Sve'),
          chip(BeachFilter.public, 'Javne plaže', StatusStyle.public),
          chip(BeachFilter.permit, 'S dozvolama', StatusStyle.permit),
          chip(BeachFilter.concession, 'Koncesije', StatusStyle.concession),
        ],
      ),
    );
  }
}

/// Top card while guiding: distance and direction to the beach.
class _GuideCard extends StatelessWidget {
  const _GuideCard({
    required this.beach,
    required this.me,
    required this.onStop,
    required this.onFrame,
  });
  final Beach beach;
  final LatLng? me;
  final VoidCallback onStop;
  final VoidCallback onFrame;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final String line;
    if (me == null) {
      line = 'Tražim GPS signal…';
    } else {
      final g = guideTo(me!, beach.point);
      line = g.metres <= arrivedMetres
          ? 'Stigli ste!'
          : '${formatDistance(g.metres)} ${directionWord(g.bearing)} '
                '(zračnom linijom)';
    }
    return Material(
      elevation: 3,
      borderRadius: BorderRadius.circular(12),
      color: Theme.of(context).colorScheme.primaryContainer,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onFrame,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
          child: Row(
            children: [
              const Icon(Icons.near_me),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      beach.name,
                      style: t.titleSmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(line, style: t.bodyMedium),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Prekini vođenje',
                onPressed: onStop,
                icon: const Icon(Icons.close),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text, required this.warning, this.onClose});
  final String text;
  final bool warning;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final bg = warning ? const Color(0xFFFFF4CE) : const Color(0xFFE8F0FE);
    final fg = warning ? const Color(0xFF5C4100) : const Color(0xFF1E3A8A);
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
        child: Row(
          children: [
            Icon(
              warning ? Icons.warning_amber : Icons.info_outline,
              size: 18,
              color: fg,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(text, style: TextStyle(fontSize: 12, color: fg)),
              ),
            ),
            if (onClose != null)
              IconButton(
                tooltip: 'Zatvori',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.close, size: 18, color: fg),
                onPressed: onClose,
              ),
          ],
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.beaches, this.seaYear});
  final List<Beach> beaches;

  /// Set while the sea-quality layer is on.
  final int? seaYear;

  @override
  Widget build(BuildContext context) {
    final counts = <StatusStyle, int>{};
    for (final b in beaches) {
      final s = StatusStyle.of(b);
      counts[s] = (counts[s] ?? 0) + 1;
    }
    Widget row(StatusStyle s, int n) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(s.icon, color: s.color, size: 16),
          const SizedBox(width: 6),
          Text('${s.short} ($n)', style: const TextStyle(fontSize: 12)),
        ],
      ),
    );
    return Material(
      elevation: 2,
      borderRadius: BorderRadius.circular(10),
      color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.95),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            // Pins and dots are both public: their styles are the same
            // const, so this one row counts both.
            row(StatusStyle.public, counts[StatusStyle.public] ?? 0),
            if ((counts[StatusStyle.permit] ?? 0) > 0)
              row(StatusStyle.permit, counts[StatusStyle.permit]!),
            row(StatusStyle.concession, counts[StatusStyle.concession] ?? 0),
            if ((counts[StatusStyle.expired] ?? 0) > 0)
              row(StatusStyle.expired, counts[StatusStyle.expired]!),
            if (seaYear != null) ...[
              const Divider(height: 12),
              Text(
                'Kakvoća mora ${seaYear! > 0 ? seaYear : ''}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              for (final g in SeaGrade.values)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.circle, color: seaGradeColor(g), size: 12),
                      const SizedBox(width: 6),
                      Text(g.label, style: const TextStyle(fontSize: 12)),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
