import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'protocol.dart';

enum LinkState { disconnected, connecting, connected }

/// A line-based connection to a robot.
abstract class RobotLink {
  String get name;
  ValueListenable<LinkState> get state;
  ValueListenable<int?> get rssi;
  Stream<String> get lines;
  Future<void> send(String line);
  Future<void> disconnect();
}

abstract final class RobotUuids {
  // Nordic UART Service, used by the ESP32 firmware in firmware/esp32_r3.
  static final nusService = Guid('6E400001-B5A3-F393-E0A9-E50E24DCCA9E');
  static final nusRx = Guid('6E400002-B5A3-F393-E0A9-E50E24DCCA9E'); // app -> robot
  static final nusTx = Guid('6E400003-B5A3-F393-E0A9-E50E24DCCA9E'); // robot -> app
  // HM-10 / HM-19 / AT-09 serial modules.
  static final hm10Service = Guid('FFE0');
  static final hm10Char = Guid('FFE1');

  static bool same(Guid a, Guid b) =>
      a.str128.toLowerCase() == b.str128.toLowerCase();

  static bool isRobotService(Guid g) => same(g, nusService) || same(g, hm10Service);
}

class BleRobotLink implements RobotLink {
  BleRobotLink._(this.device);

  /// Connects, finds the UART characteristic (NUS or HM-10) and subscribes.
  static Future<BleRobotLink> connect(BluetoothDevice device) async {
    final link = BleRobotLink._(device);
    try {
      await link._open();
    } catch (_) {
      await link.disconnect();
      rethrow;
    }
    return link;
  }

  final BluetoothDevice device;
  final _state = ValueNotifier(LinkState.connecting);
  final _rssi = ValueNotifier<int?>(null);
  final _lines = StreamController<String>.broadcast();
  final _subs = <StreamSubscription<dynamic>>[];
  Timer? _rssiTimer;
  late BluetoothCharacteristic _tx;
  bool _withoutResponse = false;
  Future<void> _writeChain = Future.value();

  @override
  String get name => device.platformName.isNotEmpty
      ? device.platformName
      : device.remoteId.str;

  @override
  ValueListenable<LinkState> get state => _state;

  @override
  ValueListenable<int?> get rssi => _rssi;

  @override
  Stream<String> get lines => _lines.stream;

  Future<void> _open() async {
    await device.connect(timeout: const Duration(seconds: 10));
    final services = await device.discoverServices();

    BluetoothCharacteristic? write;
    BluetoothCharacteristic? notify;
    for (final s in services) {
      if (RobotUuids.same(s.uuid, RobotUuids.nusService)) {
        for (final c in s.characteristics) {
          if (RobotUuids.same(c.uuid, RobotUuids.nusRx)) write = c;
          if (RobotUuids.same(c.uuid, RobotUuids.nusTx)) notify = c;
        }
      } else if (RobotUuids.same(s.uuid, RobotUuids.hm10Service)) {
        for (final c in s.characteristics) {
          if (RobotUuids.same(c.uuid, RobotUuids.hm10Char)) {
            write = c;
            notify = c;
          }
        }
      }
    }
    if (write == null || notify == null) {
      throw StateError(
          'No UART service found (expected Nordic UART or HM-10 FFE0).');
    }

    _tx = write;
    _withoutResponse = write.properties.writeWithoutResponse;

    final assembler = LineAssembler(_lines.add);
    _subs.add(notify.onValueReceived.listen(assembler.add));
    await notify.setNotifyValue(true);

    _subs.add(device.connectionState.listen((s) {
      if (s == BluetoothConnectionState.disconnected) _markDisconnected();
    }));

    _rssiTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      try {
        _rssi.value = await device.readRssi();
      } catch (_) {
        // RSSI is informational only.
      }
    });

    _state.value = LinkState.connected;
  }

  @override
  Future<void> send(String line) {
    if (_state.value != LinkState.connected) return Future.value();
    final bytes = utf8.encode('$line\n');
    // Serialise writes so commands reach the robot in order.
    _writeChain = _writeChain
        .then((_) => _tx.write(bytes, withoutResponse: _withoutResponse))
        .catchError((Object e) {
      debugPrint('BLE write failed: $e');
    });
    return _writeChain;
  }

  void _markDisconnected() {
    _rssiTimer?.cancel();
    _rssiTimer = null;
    _rssi.value = null;
    _state.value = LinkState.disconnected;
  }

  @override
  Future<void> disconnect() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    _markDisconnected();
    try {
      await device.disconnect();
    } catch (_) {}
  }
}

/// A simulated robot for trying the UI without hardware.
class DemoRobotLink implements RobotLink {
  DemoRobotLink() {
    _timer = Timer.periodic(const Duration(milliseconds: 200), (_) => _tick());
  }

  final _state = ValueNotifier(LinkState.connected);
  final _rssi = ValueNotifier<int?>(-52);
  final _lines = StreamController<String>.broadcast();
  final _rand = Random();
  Timer? _timer;

  String _move = 'S';
  int _speed = 60;
  bool _estop = false;
  DateTime _lastCmd = DateTime.now();
  double _front = 80, _rear = 61, _battery = 91, _temp = 34;

  @override
  String get name => 'DEMO-R3';

  @override
  ValueListenable<LinkState> get state => _state;

  @override
  ValueListenable<int?> get rssi => _rssi;

  @override
  Stream<String> get lines => _lines.stream;

  @override
  Future<void> send(String line) async {
    if (_state.value != LinkState.connected) return;
    _lastCmd = DateTime.now();
    if (line.startsWith('MOVE:')) {
      _move = _estop ? 'S' : line.substring(5);
    } else if (line.startsWith('SPD:')) {
      _speed = int.tryParse(line.substring(4)) ?? _speed;
    } else if (line == Cmd.estop) {
      _estop = true;
      _move = 'S';
    } else if (line == Cmd.reset) {
      _estop = false;
    } else if (line == Cmd.test) {
      Future.delayed(const Duration(milliseconds: 900), () {
        if (_state.value == LinkState.connected) _lines.add('TEST:PASS');
      });
    }
  }

  void _tick() {
    if (DateTime.now().difference(_lastCmd) > const Duration(milliseconds: 500)) {
      _move = 'S'; // deadman
    }
    final step = _speed / 100 * 3;
    switch (_move) {
      case 'F':
        _front -= step;
        _rear += step;
      case 'B':
        _front += step;
        _rear -= step;
    }
    _front = _front.clamp(5.0, 200.0);
    _rear = _rear.clamp(5.0, 200.0);
    _temp += _move == 'S' ? -0.02 : 0.03;
    _temp = _temp.clamp(30.0, 70.0);
    _battery = max(0.0, _battery - 0.002);
    final tilt = 2 + _rand.nextInt(3);
    _rssi.value = -50 - _rand.nextInt(6);
    _lines.add('TEL:BAT=${_battery.round()};FRONT=${_front.round()};'
        'REAR=${_rear.round()};IRL=0;IRR=0;TILT=$tilt;TEMP=${_temp.round()}');
  }

  @override
  Future<void> disconnect() async {
    _timer?.cancel();
    _state.value = LinkState.disconnected;
  }
}
