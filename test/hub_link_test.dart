import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:r3_controller/robot/hub_link.dart';
import 'package:r3_controller/robot/robot_link.dart';

/// A small stand-in for the hub in Path Traffic Controller (desktop/hub-server.js).
Future<(HttpServer, List<String>)> fakeHub({String answer = 'OK:Vistar1-R3'}) async {
  final got = <String>[];
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    final socket = await WebSocketTransformer.upgrade(request);
    socket.listen((data) {
      got.add('$data');
      if (got.length == 1) {
        socket.add(answer);
        socket.add('HUB:OK');
        socket.add('TEL:BAT=82');
      }
    });
  });
  return (server, got);
}

void main() {
  test('pairs, sends commands and receives telemetry', () async {
    final (server, got) = await fakeHub();
    final link = await HubRobotLink.connect('127.0.0.1:${server.port}', '123456', 'A');
    expect(link.name, 'Vistar1-R3');
    expect(link.state.value, LinkState.connected);
    expect(await link.lines.first, 'TEL:BAT=82'); // HUB: lines are not passed on
    await link.send('MOVE:F');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(got, ['HELLO:123456:A', 'MOVE:F']);

    // the saved device reopens the same robot
    final saved = SavedDevice.decode(link.saved.encode())!;
    expect(saved.kind, LinkKind.hub);
    expect(HubRobotLink.partsOf(saved),
        (address: '127.0.0.1:${server.port}', code: '123456', slot: 'A'));

    await server.close(force: true);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await link.disconnect();
    expect(link.state.value, LinkState.disconnected);
  });

  test('explains a wrong code', () async {
    final (server, _) = await fakeHub(answer: 'ERR:CODE');
    await expectLater(HubRobotLink.connect('127.0.0.1:${server.port}', '000000', 'B'),
        throwsA(isA<StateError>().having((e) => e.message, 'message', contains('Wrong code'))));
    await server.close(force: true);
  });

  test('adds the default port', () {
    expect(HubRobotLink.hubUri('192.168.1.5').toString(), 'ws://192.168.1.5:8765');
    expect(HubRobotLink.hubUri('localhost:9000').toString(), 'ws://localhost:9000');
  });
}
