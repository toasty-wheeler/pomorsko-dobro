import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../models/sea_quality.dart';

/// IZOR's own colour scheme: blue, green, yellow, red.
Color seaGradeColor(SeaGrade g) => switch (g) {
  SeaGrade.excellent => const Color(0xFF1D6FD1),
  SeaGrade.good => const Color(0xFF2E9E4F),
  SeaGrade.sufficient => const Color(0xFFE0A800),
  SeaGrade.poor => const Color(0xFFD93025),
};

/// Grade, site and link to IZOR, used in the beach sheet and the site sheet.
class SeaQualityTile extends StatelessWidget {
  const SeaQualityTile({
    super.key,
    required this.site,
    required this.year,
    this.distanceMetres,
  });

  final SeaSite site;
  final int year;

  /// Distance from the beach to the testing site; null when showing the site.
  final double? distanceMetres;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final color = seaGradeColor(site.grade);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
                boxShadow: const [
                  BoxShadow(blurRadius: 2, color: Colors.black26),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                site.grade.label,
                style: t.titleMedium?.copyWith(color: color),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text('Godišnja ocjena za $year.', style: t.bodySmall),
        const SizedBox(height: 4),
        Text(
          distanceMetres == null
              ? 'Točka ispitivanja: ${site.subtitle}'
              : 'Točka ispitivanja „${site.name}“, '
                    '${distanceMetres!.round()} m od plaže',
          style: t.bodyMedium,
        ),
        TextButton.icon(
          style: TextButton.styleFrom(padding: EdgeInsets.zero),
          onPressed: () => launchUrl(
            AppConfig.seaSiteUri(site.id, year),
            mode: LaunchMode.externalApplication,
          ),
          icon: const Icon(Icons.open_in_new, size: 18),
          label: const Text('Svi uzorci na karti IZOR-a'),
        ),
      ],
    );
  }
}

/// Opened when a testing-site dot is tapped on the sea-quality layer.
Future<void> showSeaSiteSheet(BuildContext context, SeaSite site, int year) {
  return showModalBottomSheet(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              site.name,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 4),
            Text('Kakvoća mora za kupanje'),
            const SizedBox(height: 12),
            SeaQualityTile(site: site, year: year),
            const SizedBox(height: 4),
            Text(
              'Izvor: Institut za oceanografiju i ribarstvo (IZOR). '
              'More se ispituje od sredine svibnja do kraja rujna.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    ),
  );
}
