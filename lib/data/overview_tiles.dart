import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';

/// Base map tiles: the zoomed-out overview of Croatia comes bundled with the
/// app (tool/fetch_overview_tiles.py), everything closer from the network.
class OverviewTileProvider extends NetworkTileProvider {
  OverviewTileProvider({super.headers});

  static const indexAsset = 'assets/tiles/index.json';

  /// Bundled tile ranges per zoom: [minX, maxX, minY, maxY].
  static Map<int, List<int>>? _ranges;
  static Future<void>? _loading;

  /// Reads the bundled tile index once. Until it has loaded (a few ms after
  /// start), tiles come from the network.
  static Future<void> preload() => _loading ??= () async {
    try {
      final j =
          jsonDecode(await rootBundle.loadString(indexAsset))
              as Map<String, dynamic>;
      _ranges = {
        for (final e in (j['ranges'] as Map<String, dynamic>).entries)
          int.parse(e.key): [for (final v in e.value as List) (v as num).toInt()],
      };
    } catch (_) {
      _ranges = const {};
    }
  }();

  /// Asset path of the bundled tile at [c], or null when it is not bundled.
  static String? bundledPath(TileCoordinates c) {
    final r = _ranges?[c.z];
    if (r == null) return null;
    if (c.x < r[0] || c.x > r[1] || c.y < r[2] || c.y > r[3]) return null;
    return 'assets/tiles/${c.z}_${c.x}_${c.y}.png';
  }

  @override
  ImageProvider getImageWithCancelLoadingSupport(
    TileCoordinates coordinates,
    TileLayer options,
    Future<void> cancelLoading,
  ) {
    final path = bundledPath(coordinates);
    if (path != null) return AssetImage(path);
    return super.getImageWithCancelLoadingSupport(
      coordinates,
      options,
      cancelLoading,
    );
  }
}
