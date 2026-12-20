import 'package:material_ui/material_ui.dart';

import '../models/beach.dart';

/// One place for status colours/labels so the map, legend and sheet agree.
/// Colours are also paired with distinct icons, so the difference does not
/// rely on colour alone.
class StatusStyle {
  final Color color;
  final IconData icon;
  final String label;
  final String short;
  const StatusStyle(this.color, this.icon, this.label, this.short);

  static const public = StatusStyle(
    Color(0xFF0E8A5F),
    Icons.beach_access,
    'Javno – opća upotreba',
    'Javna',
  );
  static const concession = StatusStyle(
    Color(0xFFD9611C),
    Icons.vpn_key,
    'Koncesija – posebna upotreba',
    'Koncesija',
  );
  static const permit = StatusStyle(
    Color(0xFF2563EB),
    Icons.storefront,
    'Javno – s dozvolama za usluge',
    'Dozvole',
  );
  static const expired = StatusStyle(
    Color(0xFF6B7280),
    Icons.history,
    'Koncesija istekla',
    'Istekla',
  );

  /// Public: no concession or permit in the app's data, and only those are
  /// ever registered. Identical to [public] (Dart makes them the same const
  /// object), so compare beach.status, not the style, to tell them apart.
  /// The map draws these beaches as dots rather than pins.
  static const unregistered = StatusStyle(
    Color(0xFF0E8A5F),
    Icons.beach_access,
    'Javno – opća upotreba',
    'Javna',
  );

  static StatusStyle of(Beach b) {
    if (b.status == BeachStatus.unknown) return unregistered;
    if (b.status == BeachStatus.permit) return permit;
    if (!b.isConcession) return public;
    if (b.concession?.isExpired() ?? false) return expired;
    return concession;
  }
}
