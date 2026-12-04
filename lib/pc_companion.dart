import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bonsoir/bonsoir.dart';
import 'package:flutter/material.dart';

import 'brand_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const PcCompanionApp());
}

class PcCompanionApp extends StatelessWidget {
  const PcCompanionApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'LOG Desktop',
      debugShowCheckedModeBanner: false,
      theme: LogBrand.theme(Brightness.light),
      darkTheme: LogBrand.theme(Brightness.dark),
      themeMode: ThemeMode.system,
      home: const CompanionStatusPage(),
    );
  }
}

class CompanionStatusPage extends StatefulWidget {
  const CompanionStatusPage({super.key});

  @override
  State<CompanionStatusPage> createState() => _CompanionStatusPageState();
}

class _CompanionStatusPageState extends State<CompanionStatusPage> {
  ServerSocket? _server;
  BonsoirBroadcast? _broadcast;
  final Set<Socket> _pendingClients = {};
  final Set<Socket> _connectedClients = {};
  String? _errorMessage;
  var _isReady = false;

  @override
  void initState() {
    super.initState();
    unawaited(_startCompanion());
  }

  Future<void> _startCompanion() async {
    ServerSocket? server;
    BonsoirBroadcast? broadcast;
    var broadcastStarted = false;

    try {
      server = await ServerSocket.bind(InternetAddress.anyIPv4, 0);
      server.listen(_handleClient);

      broadcast = BonsoirBroadcast(
        service: BonsoirService(
          name: 'LOG - ${Platform.localHostname}',
          type: '_log-control._tcp',
          port: server.port,
        ),
      );
      await broadcast.initialize();
      await broadcast.start();
      broadcastStarted = true;

      if (!mounted) {
        await broadcast.stop();
        await server.close();
        return;
      }

      _server = server;
      _broadcast = broadcast;
      setState(() => _isReady = true);
    } on Exception catch (error) {
      if (broadcastStarted) {
        await broadcast?.stop();
      }
      await server?.close();
      if (mounted) {
        setState(() => _errorMessage = error.toString());
      }
    }
  }

  @override
  void dispose() {
    unawaited(_stopCompanion());
    super.dispose();
  }

  Future<void> _stopCompanion() async {
    await _broadcast?.stop();
    await _server?.close();
    for (final client in _pendingClients.followedBy(_connectedClients)) {
      client.destroy();
    }
  }

  void _handleClient(Socket socket) {
    if (!mounted) {
      socket.destroy();
      return;
    }
    _pendingClients.add(socket);
    setState(() {});

    var handshakeComplete = false;
    socket
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          (line) {
            if (handshakeComplete) return;
            if (line != 'LOG-LOCAL/1 CONNECT') {
              socket.destroy();
              return;
            }
            handshakeComplete = true;
            _pendingClients.remove(socket);
            _connectedClients.add(socket);
            socket.writeln('LOG-LOCAL/1 READY');
            if (mounted) setState(() {});
          },
          onError: (Object error, StackTrace stackTrace) {
            _removeClient(socket);
          },
          onDone: () => _removeClient(socket),
          cancelOnError: true,
        );
  }

  void _removeClient(Socket socket) {
    final wasPending = _pendingClients.remove(socket);
    final wasConnected = _connectedClients.remove(socket);
    final wasTracked = wasPending || wasConnected;
    if (!wasTracked || !mounted) return;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final foreground = LogBrand.mutedText(theme.brightness);
    final isError = _errorMessage != null;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Image.asset(
                    isLight
                        ? 'assets/brand/log-lockup-black.png'
                        : 'assets/brand/log-lockup-white.png',
                    width: 88,
                    height: 32,
                    fit: BoxFit.contain,
                  ),
                  const SizedBox(height: 32),
                  Text(
                    'LOG Desktop',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _errorMessage ??
                        'Keep this open while you connect from your phone.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: isError ? theme.colorScheme.error : foreground,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: isLight ? LogBrand.paper : LogBrand.darkSurface,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: theme.dividerColor),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          isError
                              ? Icons.error_outline_rounded
                              : _isReady
                              ? Icons.wifi_rounded
                              : Icons.hourglass_top_rounded,
                          color: isError
                              ? theme.colorScheme.error
                              : _isReady
                              ? LogBrand.blue
                              : foreground,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text(
                            isError
                                ? 'Could not start local discovery'
                                : _isReady
                                ? _connectedClients.isNotEmpty
                                      ? 'Phone connected'
                                      : 'Ready on this Wi-Fi'
                                : 'Starting local discovery…',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Local connection only. No remote controls are enabled.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: foreground,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
