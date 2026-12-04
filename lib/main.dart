import 'package:flutter/material.dart';

import 'brand_theme.dart';
import 'connection_screen.dart';
import 'github_updates.dart';
import 'local_pc_discovery.dart';

void main() {
  runApp(const LogCompanionApp(discoveryService: BonsoirPcDiscoveryService()));
}

class LogCompanionApp extends StatelessWidget {
  const LogCompanionApp({
    super.key,
    required this.discoveryService,
    this.connectionService = const LocalPcConnectionService(),
  });

  final PcDiscoveryService discoveryService;
  final PcConnectionService connectionService;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'LOG',
      debugShowCheckedModeBanner: false,
      theme: LogBrand.theme(Brightness.light),
      darkTheme: LogBrand.theme(Brightness.dark),
      themeMode: ThemeMode.system,
      home: ConnectionScreen(
        discoveryService: discoveryService,
        connectionService: connectionService,
        updateService: const GithubUpdateService(),
      ),
    );
  }
}
