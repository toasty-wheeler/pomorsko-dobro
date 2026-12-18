// Hits DGU's real WFS. Run manually: LIVE=1 flutter test test/live_cadastre_test.dart
@Tags(['live'])
library;

import 'dart:io';

import 'package:flutter_map/flutter_map.dart' show LatLngBounds;
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:pomorsko_dobro/data/cadastre_service.dart';

void main() {
  final live = Platform.environment['LIVE'] == '1';

  test(
    'parcels near Bol from the live WFS',
    () async {
      // flutter_test stubs HTTP; also Dart's HttpClient ignores HTTPS_PROXY.
      await HttpOverrides.runWithHttpOverrides(_body, _EnvProxy());
    },
    timeout: const Timeout(Duration(minutes: 2)),
    skip: live ? false : 'set LIVE=1 to call the real DGU service',
  );
}

Future<void> _body() async {
  final s = CadastreService();
  final parcels = await s.parcelsIn(
    LatLngBounds(
      const LatLng(43.2545, 16.6300),
      const LatLng(43.2575, 16.6360),
    ),
  );
  expect(parcels, isNotEmpty);
  final hit = await s.parcelAt(
    parcels.first.ring.fold<LatLng>(
      const LatLng(0, 0),
      (a, p) => LatLng(
        a.latitude + p.latitude / parcels.first.ring.length,
        a.longitude + p.longitude / parcels.first.ring.length,
      ),
    ),
  );
  // ignore: avoid_print
  print('${parcels.length} parcels; centroid hit: ${hit?.nationalRef}');
}

class _EnvProxy extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final ca = Platform.environment['SSL_CERT_FILE'];
    final ctx = SecurityContext(withTrustedRoots: true);
    if (ca != null && File(ca).existsSync()) ctx.setTrustedCertificates(ca);
    return super.createHttpClient(ctx)
      ..findProxy = (uri) => HttpClient.findProxyFromEnvironment(
        uri,
        environment: Platform.environment,
      );
  }
}
