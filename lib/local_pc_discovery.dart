import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:bonsoir/bonsoir.dart';

abstract interface class PcDiscoveryService {
  Future<List<DiscoveredPc>> discover();
}

class DiscoveredPc {
  const DiscoveredPc({
    required this.name,
    this.hostAddresses = const [],
    this.port = 0,
  });

  final String name;
  final List<String> hostAddresses;
  final int port;
}

abstract interface class PcConnection {
  Future<void> close();
  Future<void> get done;
}

abstract interface class PcConnectionService {
  Future<PcConnection> connect(DiscoveredPc pc);
}

class LocalPcConnectionService implements PcConnectionService {
  const LocalPcConnectionService();

  static const _connectMessage = 'LOG-LOCAL/1 CONNECT';
  static const _readyMessage = 'LOG-LOCAL/1 READY';
  static const _timeout = Duration(seconds: 5);

  @override
  Future<PcConnection> connect(DiscoveredPc pc) async {
    final address = _ipv4Address(pc.hostAddresses);
    if (address == null || pc.port < 1 || pc.port > 65535) {
      throw const PcDiscoveryException(
        'The PC did not provide a usable local network address.',
      );
    }

    final socket = await Socket.connect(
      InternetAddress(address),
      pc.port,
      timeout: _timeout,
    );
    try {
      final lines = StreamIterator<String>(
        socket
            .cast<List<int>>()
            .transform(utf8.decoder)
            .transform(const LineSplitter()),
      );
      socket.write('$_connectMessage\n');
      await socket.flush();
      if (!await lines.moveNext().timeout(_timeout) ||
          lines.current != _readyMessage) {
        await lines.cancel();
        throw const PcDiscoveryException(
          'The PC did not accept a LOG connection.',
        );
      }
      return _SocketPcConnection(socket, lines);
    } on Exception {
      socket.destroy();
      rethrow;
    }
  }

  String? _ipv4Address(List<String> addresses) {
    for (final address in addresses) {
      final parsed = InternetAddress.tryParse(address);
      if (parsed?.type == InternetAddressType.IPv4) return address;
    }
    return null;
  }
}

class _SocketPcConnection implements PcConnection {
  _SocketPcConnection(this._socket, this._lines);

  final Socket _socket;
  final StreamIterator<String> _lines;

  @override
  Future<void> get done => _socket.done;

  @override
  Future<void> close() async {
    await _lines.cancel();
    await _socket.close();
  }
}

class BonsoirPcDiscoveryService implements PcDiscoveryService {
  const BonsoirPcDiscoveryService();

  static const serviceType = '_log-control._tcp';
  static const scanDuration = Duration(seconds: 5);

  @override
  Future<List<DiscoveredPc>> discover() async {
    final discovery = BonsoirDiscovery(type: serviceType);
    await discovery.initialize();

    final devices = <String, DiscoveredPc>{};
    final events = discovery.eventStream;
    if (events == null) {
      throw const PcDiscoveryException(
        'The local network discovery service did not initialize.',
      );
    }

    final subscription = events.listen((event) {
      if (event is BonsoirDiscoveryServiceFoundEvent) {
        final service = event.service;
        devices[service.name] = DiscoveredPc(name: service.name);
        unawaited(service.resolve(discovery.serviceResolver));
      } else if (event is BonsoirDiscoveryServiceResolvedEvent) {
        final service = event.service;
        devices[service.name] = DiscoveredPc(
          name: service.name,
          hostAddresses: service.hostAddresses,
          port: service.port,
        );
      } else if (event is BonsoirDiscoveryServiceLostEvent) {
        final service = event.service;
        devices.remove(service.name);
      }
    });

    var started = false;
    try {
      await discovery.start();
      started = true;
      await Future<void>.delayed(scanDuration);
    } finally {
      await subscription.cancel();
      if (started) {
        await discovery.stop();
      }
    }

    final result = devices.values.toList()
      ..sort(
        (first, second) =>
            first.name.toLowerCase().compareTo(second.name.toLowerCase()),
      );
    return result;
  }
}

class PcDiscoveryException implements Exception {
  const PcDiscoveryException(this.message);

  final String message;

  @override
  String toString() => message;
}
