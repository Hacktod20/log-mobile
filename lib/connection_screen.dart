import 'dart:async';

import 'package:flutter/material.dart';

import 'brand_theme.dart';
import 'github_updates.dart';
import 'local_pc_discovery.dart';

enum _DiscoveryState {
  idle,
  searching,
  found,
  connecting,
  connected,
  disconnected,
  empty,
  failed,
}

class ConnectionScreen extends StatefulWidget {
  const ConnectionScreen({
    super.key,
    required this.discoveryService,
    required this.connectionService,
    this.updateService = const GithubUpdateService(),
  });

  final PcDiscoveryService discoveryService;
  final PcConnectionService connectionService;
  final GithubUpdateService updateService;

  @override
  State<ConnectionScreen> createState() => _ConnectionScreenState();
}

class _ConnectionScreenState extends State<ConnectionScreen> {
  _DiscoveryState _state = _DiscoveryState.idle;
  List<DiscoveredPc> _devices = const [];
  String? _errorMessage;
  PcConnection? _connection;
  DiscoveredPc? _connectedPc;
  GithubRelease? _availableUpdate;
  var _isDownloadingUpdate = false;
  double? _downloadProgress;

  Future<void> _findPcs() async {
    setState(() {
      _state = _DiscoveryState.searching;
      _devices = const [];
      _errorMessage = null;
    });

    try {
      final devices = await widget.discoveryService.discover();
      if (!mounted) return;
      setState(() {
        _devices = devices;
        _state = devices.isEmpty
            ? _DiscoveryState.empty
            : _DiscoveryState.found;
      });
    } on Exception catch (error) {
      debugPrint('LOG PC discovery failed: $error');
      if (!mounted) return;
      setState(() {
        _state = _DiscoveryState.failed;
        _errorMessage = 'Could not search. Check Wi-Fi and try again.';
      });
    }
  }

  Future<void> _connect(DiscoveredPc pc) async {
    setState(() {
      _state = _DiscoveryState.connecting;
      _errorMessage = null;
    });

    try {
      final connection = await widget.connectionService.connect(pc);
      if (!mounted) {
        await connection.close();
        return;
      }
      _watchForDisconnect(connection);
      setState(() {
        _connection = connection;
        _connectedPc = pc;
        _state = _DiscoveryState.connected;
      });
    } on Exception catch (error) {
      debugPrint('LOG PC connection failed: $error');
      if (!mounted) return;
      setState(() {
        _state = _DiscoveryState.failed;
        _errorMessage = 'Could not connect. Check both devices and try again.';
      });
    }
  }

  void _watchForDisconnect(PcConnection connection) {
    unawaited(
      connection.done.then<void>(
        (_) => _handleDisconnect(connection),
        onError: (Object error, StackTrace stackTrace) {
          debugPrint('LOG PC socket closed with an error: $error');
          _handleDisconnect(connection);
        },
      ),
    );
  }

  void _handleDisconnect(PcConnection connection) {
    if (!mounted || !identical(_connection, connection)) return;
    setState(() {
      _connection = null;
      _connectedPc = null;
      _state = _DiscoveryState.disconnected;
      _errorMessage = null;
    });
  }

  Future<void> _disconnect() async {
    final connection = _connection;
    _connection = null;
    _connectedPc = null;
    if (connection != null) await connection.close();
    if (!mounted) return;
    setState(() => _state = _DiscoveryState.found);
  }

  @override
  void dispose() {
    final connection = _connection;
    if (connection != null) {
      connection.close();
    }
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    if (widget.updateService.isConfigured) {
      unawaited(_checkForUpdate());
    }
  }

  Future<void> _checkForUpdate() async {
    try {
      final update = await widget.updateService.checkForUpdate();
      if (mounted) setState(() => _availableUpdate = update);
    } on Exception catch (error) {
      debugPrint('LOG update check failed: $error');
    }
  }

  Future<void> _openUpdates() async {
    GithubRelease? update;
    String? errorMessage;
    String? currentVersion;
    try {
      update = await widget.updateService.checkForUpdate();
      if (update == null) {
        currentVersion = await widget.updateService.installedVersion;
      }
      if (mounted) setState(() => _availableUpdate = update);
    } on Exception catch (error) {
      debugPrint('LOG update check failed: $error');
      errorMessage = 'Could not check for updates. Try again later.';
    }
    if (!mounted) return;
    final availableUpdate = update;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          errorMessage != null
              ? 'Update check failed'
              : update == null
              ? 'LOG is up to date'
              : 'Update available',
        ),
        content: Text(
          errorMessage ??
              (availableUpdate == null
                  ? 'Version $currentVersion is installed.'
                  : 'Version ${availableUpdate.version} is ready to install.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(availableUpdate == null ? 'Done' : 'Later'),
          ),
          if (availableUpdate != null)
            FilledButton(
              onPressed: () {
                Navigator.pop(dialogContext);
                unawaited(_downloadAndInstall(availableUpdate));
              },
              child: const Text('Install update'),
            ),
        ],
      ),
    );
  }

  Future<void> _downloadAndInstall(GithubRelease update) async {
    if (_isDownloadingUpdate) return;
    var progressDialogOpen = true;
    setState(() {
      _isDownloadingUpdate = true;
      _downloadProgress = null;
    });

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Downloading update'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LinearProgressIndicator(value: _downloadProgress),
            if (_downloadProgress != null) ...[
              const SizedBox(height: 12),
              Text('${(_downloadProgress! * 100).round()}%'),
            ],
          ],
        ),
      ),
    );

    try {
      final apkPath = await widget.updateService.downloadApk(
        update,
        onProgress: (progress) {
          if (mounted) setState(() => _downloadProgress = progress);
        },
      );
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      progressDialogOpen = false;
      final installerOpened = await widget.updateService.installApk(apkPath);
      if (!installerOpened && mounted) {
        await _showInstallPermissionPrompt(apkPath);
      }
    } on Exception catch (error) {
      debugPrint('LOG update install failed: $error');
      if (!mounted) return;
      if (progressDialogOpen) {
        Navigator.of(context, rootNavigator: true).pop();
      }
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Update could not be installed'),
          content: const Text(
            'Check your connection and try the update again.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Done'),
            ),
          ],
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isDownloadingUpdate = false;
          _downloadProgress = null;
        });
      }
    }
  }

  Future<void> _showInstallPermissionPrompt(String apkPath) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Allow LOG to install updates'),
        content: const Text(
          'Android requires your approval before LOG can install an update.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Later'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              unawaited(_installDownloadedApk(apkPath));
            },
            child: const Text('Open settings'),
          ),
        ],
      ),
    );
  }

  Future<void> _installDownloadedApk(String apkPath) async {
    try {
      final installerOpened = await widget.updateService.installApk(apkPath);
      if (!installerOpened && mounted) {
        await _showInstallPermissionPrompt(apkPath);
      }
    } on Exception catch (error) {
      debugPrint('LOG APK installer failed: $error');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open the Android installer.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    final logoAsset = isLight
        ? 'assets/brand/log-lockup-black.png'
        : 'assets/brand/log-lockup-white.png';

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final horizontalPadding = constraints.maxWidth < 400 ? 24.0 : 32.0;
            return SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                horizontal: horizontalPadding,
                vertical: 24,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: 440,
                    minHeight: constraints.maxHeight - 48,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Row(
                        children: [
                          const SizedBox.square(dimension: 48),
                          Expanded(
                            child: Center(
                              child: Semantics(
                                image: true,
                                label: 'LOG',
                                child: ExcludeSemantics(
                                  child: Image.asset(
                                    logoAsset,
                                    width: 88,
                                    height: 32,
                                    fit: BoxFit.contain,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (widget.updateService.isConfigured)
                            IconButton(
                              key: const Key('updates-button'),
                              tooltip: _availableUpdate == null
                                  ? 'Check for updates'
                                  : 'Update available',
                              onPressed: _isDownloadingUpdate
                                  ? null
                                  : _openUpdates,
                              icon: Badge(
                                isLabelVisible: _availableUpdate != null,
                                child: const Icon(
                                  Icons.system_update_alt_rounded,
                                ),
                              ),
                            )
                          else
                            const SizedBox.square(dimension: 48),
                        ],
                      ),
                      const SizedBox(height: 36),
                      _DeviceIllustration(isLight: isLight),
                      const SizedBox(height: 28),
                      Text(
                        'Connect your PC',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.8,
                            ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Open LOG on your PC. Use the same Wi-Fi.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: LogBrand.mutedText(
                            Theme.of(context).brightness,
                          ),
                        ),
                      ),
                      if (_state != _DiscoveryState.idle &&
                          _state != _DiscoveryState.searching &&
                          _state != _DiscoveryState.connecting) ...[
                        const SizedBox(height: 28),
                        _DiscoveryPanel(
                          state: _state,
                          devices: _devices,
                          errorMessage: _errorMessage,
                          connectedPc: _connectedPc,
                          onConnect: _connect,
                          onDisconnect: _disconnect,
                        ),
                      ] else
                        const SizedBox(height: 28),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        key: const Key('find-pc-button'),
                        onPressed: switch (_state) {
                          _DiscoveryState.searching ||
                          _DiscoveryState.connecting ||
                          _DiscoveryState.connected => null,
                          _ => _findPcs,
                        },
                        icon:
                            _state == _DiscoveryState.searching ||
                                _state == _DiscoveryState.connecting
                            ? const SizedBox.square(
                                dimension: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: LogBrand.ink,
                                ),
                              )
                            : Icon(
                                _state == _DiscoveryState.connected
                                    ? Icons.check_rounded
                                    : Icons.search_rounded,
                              ),
                        label: Text(
                          _state == _DiscoveryState.searching
                              ? 'Searching'
                              : _state == _DiscoveryState.connecting
                              ? 'Connecting'
                              : _state == _DiscoveryState.connected
                              ? 'Connected'
                              : _state == _DiscoveryState.found
                              ? 'Search again'
                              : 'Find my PC',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _DiscoveryPanel extends StatelessWidget {
  const _DiscoveryPanel({
    required this.state,
    required this.devices,
    required this.errorMessage,
    required this.connectedPc,
    required this.onConnect,
    required this.onDisconnect,
  });

  final _DiscoveryState state;
  final List<DiscoveredPc> devices;
  final String? errorMessage;
  final DiscoveredPc? connectedPc;
  final ValueChanged<DiscoveredPc> onConnect;
  final VoidCallback onDisconnect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final cardColor = isLight ? LogBrand.paper : LogBrand.darkSurface;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _StatusLabel(state: state),
          const SizedBox(height: 12),
          Text(
            _title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          if (_description.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              _description,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: LogBrand.mutedText(theme.brightness),
              ),
            ),
          ],
          if (state == _DiscoveryState.found) ...[
            const SizedBox(height: 16),
            for (final device in devices)
              _DeviceRow(device: device, onConnect: () => onConnect(device)),
          ],
          if (state == _DiscoveryState.connected && connectedPc != null) ...[
            const SizedBox(height: 16),
            _ConnectedRow(device: connectedPc!, onDisconnect: onDisconnect),
          ],
          if (state == _DiscoveryState.failed && errorMessage != null) ...[
            const SizedBox(height: 12),
            SelectableText(
              errorMessage!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
        ],
      ),
    );
  }

  String get _title => switch (state) {
    _DiscoveryState.idle => '',
    _DiscoveryState.searching => 'Finding your PC',
    _DiscoveryState.found =>
      '${devices.length} ${devices.length == 1 ? 'PC' : 'PCs'} found',
    _DiscoveryState.connecting => 'Connecting',
    _DiscoveryState.connected => '',
    _DiscoveryState.disconnected => 'PC disconnected',
    _DiscoveryState.empty => 'No PC found',
    _DiscoveryState.failed => 'Couldn’t connect',
  };

  String get _description => switch (state) {
    _DiscoveryState.idle => '',
    _DiscoveryState.searching => '',
    _DiscoveryState.found => '',
    _DiscoveryState.connecting => '',
    _DiscoveryState.connected => '',
    _DiscoveryState.disconnected => 'Find your PC again to reconnect.',
    _DiscoveryState.empty => 'Open LOG on your PC and try again.',
    _DiscoveryState.failed => '',
  };
}

class _StatusLabel extends StatelessWidget {
  const _StatusLabel({required this.state});

  final _DiscoveryState state;

  @override
  Widget build(BuildContext context) {
    final isSearching = state == _DiscoveryState.searching;
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final color =
        state == _DiscoveryState.failed || state == _DiscoveryState.empty
        ? theme.colorScheme.error
        : state == _DiscoveryState.connected
        ? LogBrand.blue
        : isLight
        ? LogBrand.ink
        : LogBrand.blue;
    final text = switch (state) {
      _DiscoveryState.idle => 'READY',
      _DiscoveryState.searching => 'SEARCHING',
      _DiscoveryState.found => 'AVAILABLE',
      _DiscoveryState.connecting => 'CONNECTING',
      _DiscoveryState.connected => 'CONNECTED',
      _DiscoveryState.disconnected => 'OFFLINE',
      _DiscoveryState.empty => 'NOT FOUND',
      _DiscoveryState.failed => 'OFFLINE',
    };

    return Semantics(
      liveRegion: true,
      label: isSearching ? 'Searching the local Wi-Fi network' : null,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color.withValues(
            alpha: theme.brightness == Brightness.light ? 0.1 : 0.18,
          ),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isSearching)
                SizedBox.square(
                  dimension: 10,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: color,
                  ),
                )
              else
                Icon(
                  state == _DiscoveryState.connected
                      ? Icons.check_circle_rounded
                      : Icons.circle,
                  size: 10,
                  color: color,
                ),
              const SizedBox(width: 8),
              Text(
                text,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.7,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DeviceIllustration extends StatelessWidget {
  const _DeviceIllustration({required this.isLight});

  final bool isLight;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 112,
      height: 112,
      decoration: BoxDecoration(
        color: isLight ? LogBrand.ink : LogBrand.darkSurface,
        borderRadius: BorderRadius.circular(32),
      ),
      child: Center(
        child: Image.asset(
          'assets/brand/log-symbol-white.png',
          width: 72,
          height: 72,
          fit: BoxFit.contain,
          excludeFromSemantics: true,
        ),
      ),
    );
  }
}

class _DeviceRow extends StatelessWidget {
  const _DeviceRow({required this.device, required this.onConnect});

  final DiscoveredPc device;
  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                Icon(
                  Icons.desktop_windows_rounded,
                  color: LogBrand.mutedText(theme.brightness),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    device.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            key: Key('connect-${device.name}'),
            onPressed: onConnect,
            child: const Text('Connect'),
          ),
        ],
      ),
    );
  }
}

class _ConnectedRow extends StatelessWidget {
  const _ConnectedRow({required this.device, required this.onDisconnect});

  final DiscoveredPc device;
  final VoidCallback onDisconnect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: Text(
            device.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: 8),
        TextButton(
          key: const Key('disconnect-button'),
          onPressed: onDisconnect,
          child: const Text('Disconnect'),
        ),
      ],
    );
  }
}
