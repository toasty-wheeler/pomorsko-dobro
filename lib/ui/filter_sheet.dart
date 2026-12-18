import 'package:material_ui/material_ui.dart';

import '../models/beach.dart';

/// What the "Filteri" sheet can ask for besides the legal status.
class BeachFilters {
  const BeachFilters({this.features = const {}, this.excellentSea = false});
  final Set<BeachFeature> features;

  /// Nearest IZOR testing site graded excellent this season.
  final bool excellentSea;

  int get count => features.length + (excellentSea ? 1 : 0);
  bool get isEmpty => count == 0;

  /// Surfaces are alternatives, amenities must all be present.
  bool matches(Beach b, {required bool hasExcellentSea}) {
    if (excellentSea && !hasExcellentSea) return false;
    final surfaces = features.where((f) => f.surface).toSet();
    if (surfaces.isNotEmpty && b.features.intersection(surfaces).isEmpty) {
      return false;
    }
    return features
        .where((f) => !f.surface)
        .every((f) => b.features.contains(f));
  }

  BeachFilters copyWith({Set<BeachFeature>? features, bool? excellentSea}) =>
      BeachFilters(
        features: features ?? this.features,
        excellentSea: excellentSea ?? this.excellentSea,
      );
}

IconData featureIcon(BeachFeature f) => switch (f) {
  BeachFeature.sand => Icons.grain,
  BeachFeature.pebble => Icons.lens_blur,
  BeachFeature.rock => Icons.landscape,
  BeachFeature.paved => Icons.deck,
  BeachFeature.naturist => Icons.wb_sunny_outlined,
  BeachFeature.dogs => Icons.pets,
  BeachFeature.wheelchair => Icons.accessible,
  BeachFeature.lifeguard => Icons.health_and_safety_outlined,
  BeachFeature.shower => Icons.shower_outlined,
};

/// Bottom sheet with live match count; returns the chosen filters.
Future<BeachFilters?> showFilterSheet(
  BuildContext context, {
  required BeachFilters initial,
  required int Function(BeachFilters) countMatches,
  required bool seaAvailable,
}) {
  return showModalBottomSheet<BeachFilters>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) {
      var f = initial;
      return StatefulBuilder(
        builder: (context, setState) {
          final t = Theme.of(context).textTheme;
          Widget chip(BeachFeature x) => FilterChip(
            avatar: Icon(featureIcon(x), size: 18),
            label: Text(x.label),
            selected: f.features.contains(x),
            onSelected: (on) => setState(
              () => f = f.copyWith(
                features: {...f.features}..toggle(x, on),
              ),
            ),
          );
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Filteri', style: t.titleLarge),
                  const SizedBox(height: 12),
                  Text('Vrsta plaže', style: t.titleSmall),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final x in BeachFeature.values)
                        if (x.surface) chip(x),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text('Sadržaji', style: t.titleSmall),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final x in BeachFeature.values)
                        if (!x.surface) chip(x),
                      if (seaAvailable)
                        FilterChip(
                          avatar: const Icon(Icons.water_drop, size: 18),
                          label: const Text('Izvrsno more'),
                          selected: f.excellentSea,
                          onSelected: (on) =>
                              setState(() => f = f.copyWith(excellentSea: on)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Podaci o vrsti i sadržajima dolaze iz OpenStreetMapa i '
                    'nisu potpuni: plaža bez tog podatka neće se prikazati '
                    'dok je filter uključen.',
                    style: t.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      TextButton(
                        onPressed: f.isEmpty
                            ? null
                            : () => setState(() => f = const BeachFilters()),
                        child: const Text('Poništi'),
                      ),
                      const Spacer(),
                      Flexible(
                        flex: 8,
                        child: FilledButton(
                          onPressed: () => Navigator.pop(context, f),
                          child: Text(
                            'Prikaži ${countMatches(f)} plaža',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

extension on Set<BeachFeature> {
  void toggle(BeachFeature f, bool on) => on ? add(f) : remove(f);
}
