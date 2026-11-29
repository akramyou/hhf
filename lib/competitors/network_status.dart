import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class NetworkStatus {
  const NetworkStatus(this.transport, this.validated);
  final String transport;
  final bool validated;
  bool get available => transport != 'none';
  IconData get icon => switch (transport) {
    'wifi' => Icons.wifi_rounded,
    'ethernet' => Icons.lan_outlined,
    'cell' => Icons.signal_cellular_alt_rounded,
    'vpn' => Icons.vpn_lock_outlined,
    'none' => Icons.wifi_off_rounded,
    _ => Icons.public,
  };
  String get label => switch (transport) {
    'wifi' => 'واي فاي',
    'ethernet' => 'إيثرنت',
    'cell' => 'شبكة جوال',
    'vpn' => 'شبكة VPN',
    'none' => 'غير متصل',
    _ => 'شبكة متاحة',
  };
  static Stream<NetworkStatus> watch() => const EventChannel('sa.namaa/network')
      .receiveBroadcastStream()
      .where((e) => e is Map)
      .map(
        (e) => NetworkStatus(
          (e as Map)['transport'] as String,
          e['validated'] == true,
        ),
      )
      .distinct(
        (a, b) => a.transport == b.transport && a.validated == b.validated,
      );
}
