import 'package:material_ui/material_ui.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../data/cadastre_service.dart';
import '../data/weather_service.dart';
import '../models/parcel.dart';
import '../models/beach.dart';
import '../models/sea_quality.dart';
import 'sea_quality_view.dart';
import 'status_style.dart';
import 'weather_view.dart';

/// Detail panel opened when a beach is tapped on the map.
Future<void> showBeachSheet(
  BuildContext context,
  Beach beach, {
  LatLng? userLocation,
  CadastreService? cadastre,
  SeaQuality? seaQuality,
  WeatherService? weather,
  VoidCallback? onGuide,
}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.55,
      minChildSize: 0.3,
      maxChildSize: 0.95,
      builder: (context, controller) => BeachDetails(
        beach: beach,
        userLocation: userLocation,
        controller: controller,
        cadastre: cadastre,
        seaQuality: seaQuality,
        weather: weather,
        onGuide: onGuide == null
            ? null
            : () {
                Navigator.pop(context);
                onGuide();
              },
      ),
    ),
  );
}

class BeachDetails extends StatelessWidget {
  const BeachDetails({
    super.key,
    required this.beach,
    this.userLocation,
    this.controller,
    this.cadastre,
    this.seaQuality,
    this.weather,
    this.onGuide,
  });

  /// Shows "Vrijeme i more" when given.
  final WeatherService? weather;

  /// Starts in-app guidance to the beach (works without internet).
  final VoidCallback? onGuide;

  /// Grades of the nearest IZOR testing site are shown when one is close.
  final SeaQuality? seaQuality;

  /// When given, the official parcel under the beach is looked up live.
  final CadastreService? cadastre;
  final Beach beach;
  final LatLng? userLocation;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final style = StatusStyle.of(beach);
    final text = Theme.of(context).textTheme;
    final c = beach.concession;
    final sea = seaQuality?.nearest(beach.point);
    final distance = userLocation == null
        ? null
        : const Distance().as(LengthUnit.Meter, userLocation!, beach.point);

    return ListView(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
      children: [
        Text(beach.name, style: text.headlineSmall),
        if (beach.subtitle.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(beach.subtitle, style: text.bodyMedium),
          ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Chip(
              avatar: Icon(style.icon, color: Colors.white, size: 18),
              label: Text(style.label),
              labelStyle: const TextStyle(color: Colors.white),
              backgroundColor: style.color,
              side: BorderSide.none,
            ),
            if (beach.beachType != null)
              Chip(label: Text('Plaža: ${beach.beachType}')),
            if (distance != null) Chip(label: Text(_formatDistance(distance))),
          ],
        ),
        const SizedBox(height: 12),
        _MeaningBox(beach: beach, style: style),
        if (weather != null) ...[
          const SizedBox(height: 20),
          Text('Vrijeme i more', style: text.titleMedium),
          const SizedBox(height: 8),
          WeatherSection(service: weather!, point: beach.point),
        ],
        if (sea != null) ...[
          const SizedBox(height: 20),
          Text('Kakvoća mora', style: text.titleMedium),
          const SizedBox(height: 6),
          SeaQualityTile(
            site: sea.$1,
            year: seaQuality!.year,
            distanceMetres: sea.$2,
          ),
        ],
        if (c != null) ...[
          const SizedBox(height: 20),
          Text('Koncesija', style: text.titleMedium),
          const SizedBox(height: 4),
          _Row('Koncesionar', c.holder),
          _Row('Djelatnost', c.activity),
          _Row('Vrijedi od', _date(c.validFrom)),
          _Row('Vrijedi do', _validTo(c)),
          _Row(
            'Površina',
            c.areaM2 == null ? null : '${c.areaM2!.toStringAsFixed(0)} m²',
          ),
          _Row('Davatelj', c.grantor),
          _Row('Odluka', c.decision),
          _Row('Godišnja naknada', c.annualFee),
        ],
        if (beach.permits.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text(
            beach.isConcession
                ? 'Planirane dozvole (nakon isteka koncesije)'
                : 'Planirane dozvole',
            style: text.titleMedium,
          ),
          const SizedBox(height: 2),
          Text(
            'Što grad smije dozvoliti na ovoj lokaciji (ne tko je dobio dozvolu).',
            style: text.bodySmall,
          ),
          const SizedBox(height: 6),
          for (final p in beach.permits)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.check_circle_outline,
                    size: 18,
                    color: StatusStyle.permit.color,
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text(p)),
                ],
              ),
            ),
        ],
        if (beach.note != null) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.sticky_note_2_outlined, size: 18),
                const SizedBox(width: 8),
                Expanded(child: Text(beach.note!, style: text.bodySmall)),
              ],
            ),
          ),
        ],
        if (beach.cadastre.isNotEmpty || cadastre != null) ...[
          const SizedBox(height: 20),
          Text('Katastar', style: text.titleMedium),
          const SizedBox(height: 4),
          for (final r in beach.cadastre)
            _Row('Prema evidenciji', r.toString()),
          if (cadastre != null)
            _LiveParcel(service: cadastre!, point: beach.point),
        ],
        if (beach.facilities.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text('Sadržaji', style: text.titleMedium),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final f in beach.facilities)
                Chip(label: Text(f), visualDensity: VisualDensity.compact),
            ],
          ),
        ],
        const SizedBox(height: 24),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            if (onGuide != null)
              FilledButton.icon(
                onPressed: onGuide,
                icon: const Icon(Icons.near_me),
                label: const Text('Vodi me (i bez interneta)'),
              ),
            OutlinedButton.icon(
              onPressed: () => _navigate(beach.point),
              icon: const Icon(Icons.directions),
              label: const Text('Google karte'),
            ),
            OutlinedButton.icon(
              onPressed: () => launchUrl(
                Uri.parse(AppConfig.ossMapUrl),
                mode: LaunchMode.externalApplication,
              ),
              icon: const Icon(Icons.map_outlined),
              label: const Text('Provjeri u OSS karti'),
            ),
          ],
        ),
        if (beach.source != null || beach.updated != null) ...[
          const SizedBox(height: 20),
          Text(
            [
              if (beach.source != null) 'Izvor: ${beach.source}',
              if (beach.updated != null) 'Ažurirano: ${_date(beach.updated)}',
            ].join(' · '),
            style: text.bodySmall,
          ),
        ],
      ],
    );
  }

  static String? _date(DateTime? d) => d == null
      ? null
      : '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}.';

  static String? _validTo(Concession c) {
    final s = _date(c.validTo);
    if (s == null) return null;
    if (c.isExpired()) return '$s (istekla)';
    final days = c.validTo!.difference(DateTime.now()).inDays;
    return days < 365 ? '$s (još $days dana)' : s;
  }

  static String _formatDistance(double m) => m < 1000
      ? '${m.round()} m od vas'
      : '${(m / 1000).toStringAsFixed(m < 10000 ? 1 : 0)} km od vas';

  static Future<void> _navigate(LatLng p) async {
    final ll = '${p.latitude},${p.longitude}';
    // Universal link: opens Google Maps / Apple Maps app or the browser.
    final uri = Uri.parse(
      'https://www.google.com/maps/dir/?api=1&destination=$ll',
    );
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}

class _MeaningBox extends StatelessWidget {
  const _MeaningBox({required this.beach, required this.style});
  final Beach beach;
  final StatusStyle style;

  @override
  Widget build(BuildContext context) {
    final String msg;
    if (beach.status == BeachStatus.unknown) {
      msg =
          'Plaža je pomorsko dobro u općoj upotrebi: javna i besplatna za '
          'sve. Upisuju se samo koncesije i dozvole, a za ovu plažu u '
          'podacima aplikacije nema koncesije ni dozvole. Podaci još ne '
          'pokrivaju sve općine, pa naplata ležaljki ili ograda na licu '
          'mjesta znače da dozvola ipak postoji.';
    } else if (style == StatusStyle.public) {
      msg =
          'Ovo je pomorsko dobro u općoj upotrebi. Plaža je javna i '
          'besplatna za sve; nitko nema posebno pravo na ovaj prostor.';
    } else if (style == StatusStyle.permit) {
      msg =
          'Plaža je javna (opća upotreba). Grad ovdje izdaje dozvole na '
          'pomorskom dobru za navedene usluge – npr. najam ležaljki ili kiosk. '
          'Dozvola daje pravo obavljati tu djelatnost, a ne pravo na cijelu plažu.';
    } else if (style == StatusStyle.expired) {
      msg =
          'Koncesija je istekla. Prostor je ponovno u općoj upotrebi dok se '
          'ne dodijeli nova koncesija.';
    } else {
      msg =
          'Ovaj dio pomorskog dobra država je dala u koncesiju. Prostor i '
          'dalje pripada državi, ali koncesionar ga koristi i može naplaćivati '
          'usluge. Uvjete korištenja određuje odluka o koncesiji.';
    }
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: style.color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: style.color.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, color: style.color),
          const SizedBox(width: 10),
          Expanded(child: Text(msg)),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.value);
  final String label;
  final String? value;

  @override
  Widget build(BuildContext context) {
    if (value == null || value!.isEmpty) return const SizedBox.shrink();
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130,
            child: Text(
              label,
              style: t.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(child: Text(value!, style: t.bodyMedium)),
        ],
      ),
    );
  }
}

/// Looks up the official cadastral parcel under a point (DGU WFS).
class _LiveParcel extends StatefulWidget {
  const _LiveParcel({required this.service, required this.point});
  final CadastreService service;
  final LatLng point;

  @override
  State<_LiveParcel> createState() => _LiveParcelState();
}

class _LiveParcelState extends State<_LiveParcel> {
  late final Future<Parcel?> _future = widget.service.parcelAt(widget.point);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Parcel?>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const _Row('Čestica (DGU)', 'Dohvaćam…');
        }
        final p = snap.data;
        if (snap.hasError) {
          return const _Row(
            'Čestica (DGU)',
            'Katastar trenutno nije dostupan.',
          );
        }
        if (p == null) {
          return const _Row(
            'Čestica (DGU)',
            'Na točnoj lokaciji nema katastarske čestice (npr. more).',
          );
        }
        return Column(children: parcelRows(p));
      },
    );
  }
}

List<Widget> parcelRows(Parcel p) => [
  _Row('Čestica (DGU)', 'k.č. ${p.label}'),
  _Row('Kat. općina (MB)', p.municipalityCode),
  _Row(
    'Površina čestice',
    p.areaM2 == null ? null : '${p.areaM2!.toStringAsFixed(0)} m²',
  ),
  _Row('Nac. oznaka', p.nationalRef),
];

/// Opened when a cadastral parcel (not a beach) is tapped on the map.
Future<void> showParcelSheet(BuildContext context, Parcel parcel) {
  return showModalBottomSheet(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Katastarska čestica ${parcel.label}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            ...parcelRows(parcel),
            const SizedBox(height: 12),
            const Text(
              'Je li čestica upisana kao pomorsko dobro, vidi se u '
              'zemljišnoknjižnom izvatku u OSS-u.',
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => launchUrl(
                Uri.parse(AppConfig.ossMapUrl),
                mode: LaunchMode.externalApplication,
              ),
              icon: const Icon(Icons.map_outlined),
              label: const Text('Otvori OSS kartu'),
            ),
          ],
        ),
      ),
    ),
  );
}
