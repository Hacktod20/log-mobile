import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:log_companion/local_pc_discovery.dart';
import 'package:log_companion/main.dart';

void main() {
  testWidgets('shows a compact centered ready state', (tester) async {
    await _pumpApp(tester, const []);

    expect(find.text('Connect your PC'), findsOneWidget);
    expect(find.text('Find my PC'), findsOneWidget);
    expect(find.text('Connected'), findsNothing);
  });

  testWidgets('keeps the main action usable on a small phone', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpApp(tester, const []);
    await tester.ensureVisible(find.byKey(const Key('find-pc-button')));

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('find-pc-button')), findsOneWidget);
  });

  testWidgets('supports larger system text without clipping the main action', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(1.8)),
        child: const LogCompanionApp(
          discoveryService: FakePcDiscoveryService([]),
        ),
      ),
    );
    await tester.ensureVisible(find.byKey(const Key('find-pc-button')));

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('find-pc-button')), findsOneWidget);
  });

  testWidgets('connects to a discovered PC and can disconnect', (tester) async {
    final connectionService = FakePcConnectionService();
    await _pumpApp(tester, const [
      DiscoveredPc(name: 'Devai-Desktop'),
    ], connectionService: connectionService);

    await tester.tap(find.byKey(const Key('find-pc-button')));
    await tester.pumpAndSettle();

    expect(find.text('1 PC found'), findsOneWidget);
    expect(find.text('Devai-Desktop'), findsOneWidget);
    expect(find.byKey(const Key('disconnect-button')), findsNothing);

    await tester.tap(find.byKey(const Key('connect-Devai-Desktop')));
    await tester.pumpAndSettle();

    expect(connectionService.connectCalls, 1);
    expect(find.text('CONNECTED'), findsOneWidget);
    expect(find.byKey(const Key('disconnect-button')), findsOneWidget);

    await tester.tap(find.byKey(const Key('disconnect-button')));
    await tester.pumpAndSettle();
    expect(connectionService.connection.closed, isTrue);
    expect(find.byKey(const Key('disconnect-button')), findsNothing);
  });

  testWidgets('reports when the desktop closes the connection', (tester) async {
    final connectionService = FakePcConnectionService();
    await _pumpApp(tester, const [
      DiscoveredPc(name: 'Devai-Desktop'),
    ], connectionService: connectionService);

    await tester.tap(find.byKey(const Key('find-pc-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('connect-Devai-Desktop')));
    await tester.pumpAndSettle();

    connectionService.connection.drop();
    await tester.pumpAndSettle();

    expect(find.text('PC disconnected'), findsOneWidget);
    expect(find.text('Find your PC again to reconnect.'), findsOneWidget);
  });

  testWidgets('reports an empty search result with one clear next step', (
    tester,
  ) async {
    await _pumpApp(tester, const []);

    await tester.tap(find.byKey(const Key('find-pc-button')));
    await tester.pumpAndSettle();

    expect(find.text('No PC found'), findsOneWidget);
    expect(find.text('Open LOG on your PC and try again.'), findsOneWidget);
  });
}

Future<void> _pumpApp(
  WidgetTester tester,
  List<DiscoveredPc> devices, {
  FakePcConnectionService? connectionService,
}) {
  return tester.pumpWidget(
    LogCompanionApp(
      discoveryService: FakePcDiscoveryService(devices),
      connectionService: connectionService ?? FakePcConnectionService(),
    ),
  );
}

class FakePcDiscoveryService implements PcDiscoveryService {
  const FakePcDiscoveryService(this.result);

  final List<DiscoveredPc> result;

  @override
  Future<List<DiscoveredPc>> discover() async => result;
}

class FakePcConnectionService implements PcConnectionService {
  final connection = FakePcConnection();
  var connectCalls = 0;

  @override
  Future<PcConnection> connect(DiscoveredPc pc) async {
    connectCalls++;
    return connection;
  }
}

class FakePcConnection implements PcConnection {
  var closed = false;
  final _done = Completer<void>();

  @override
  Future<void> get done => _done.future;

  @override
  Future<void> close() async {
    closed = true;
    if (!_done.isCompleted) _done.complete();
  }

  void drop() {
    if (!_done.isCompleted) _done.complete();
  }
}
