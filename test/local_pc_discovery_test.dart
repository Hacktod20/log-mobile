import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:log_companion/local_pc_discovery.dart';

void main() {
  test('completes the local connection handshake and closes cleanly', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final requestReceived = Completer<String>();
    final clientSockets = <Socket>[];
    final subscription = server.listen((socket) {
      clientSockets.add(socket);
      socket
          .cast<List<int>>()
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen((line) {
            if (!requestReceived.isCompleted) requestReceived.complete(line);
            socket.writeln('LOG-LOCAL/1 READY');
          });
    });

    addTearDown(() async {
      await subscription.cancel();
      await server.close();
      for (final socket in clientSockets) {
        socket.destroy();
      }
    });

    final connection = await const LocalPcConnectionService().connect(
      DiscoveredPc(
        name: 'Test PC',
        hostAddresses: const ['127.0.0.1'],
        port: server.port,
      ),
    );

    expect(await requestReceived.future, 'LOG-LOCAL/1 CONNECT');
    await connection.close();
  });

  test('rejects a discovered service without a usable TCP endpoint', () async {
    await expectLater(
      const LocalPcConnectionService().connect(
        const DiscoveredPc(name: 'Unresolved PC'),
      ),
      throwsA(isA<PcDiscoveryException>()),
    );
  });
}
