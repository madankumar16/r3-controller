import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_classic/flutter_blue_classic.dart' as classic;
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'hub_link.dart';
import 'protocol.dart';

enum LinkState { disconnected, connecting, connected }

enum LinkKind { ble, classic, demo, hub }

/// Enough to find and reopen a robot later (used by the device lock).
class SavedDevice {
  const SavedDevice(this.kind, this.id, this.name);

  final LinkKind kind;
  final String id; // BLE remote id, classic MAC address, demo name, or hub address|code|slot
  final String name;

  bool sameAs(SavedDevice other) => other.kind == kind && other.id == id;

  String encode() => jsonEncode({'k': kind.name, 'id': id, 'n': name});

  static SavedDevice? decode(String? raw) {
    if (raw == null) return null;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      return SavedDevice(
        LinkKind.values.byName(m['k'] as String),
        m['id'] as String,
        m['n'] as String,
      );
    } catch (_) {
      return null;
    }
  }
}

/// Reopens a previously saved robot.
Future<RobotLink> openSaved(SavedDevice d) async => switch (d.kind) {
      LinkKind.ble => await BleRobotLink.connect(BluetoothDevice.fromId(d.id)),
      LinkKind.classic => await ClassicRobotLink.connect(d.id, d.name),
      LinkKind.demo => DemoRobotLink(name: d.name),
      LinkKind.hub => await HubRobotLink.reopen(d),
    };

/// A line-based connection to a robot.
abstract class RobotLink {
  String get name;
  ValueListenable<LinkState> get state;
  ValueListenable<int?> get rssi;
  Stream<String> get lines;

  /// How to reopen this robot, or null if it cannot be saved.
  SavedDevice? get saved;
  Future<void> send(String line);
  Future<void> disconnect();
}

// ---------------------------------------------------------------------------
// Classic Bluetooth (SPP serial) - HC-05 / HC-06 and similar. Android only.

final classicBluetooth = classic.FlutterBlueClassic(usesFineLocation: false);

bool get classicSupported =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

class ClassicRobotLink implements RobotLink {
  ClassicRobotLink._(this._conn, this.name, this.address) {
    final assembler = LineAssembler(_lines.add);
    _sub = _conn.input?.listen(
      assembler.add,
      onDone: _markDisconnected,
      onError: (Object _) => _markDisconnected(),
    );
  }

  /// Opens an SPP serial connection. The module should be paired first
  /// (HC-05 / HC-06 PIN is usually 1234 or 0000).
  static Future<ClassicRobotLink> connect(String address, String name) async {
    final conn = await classicBluetooth.connect(address);
    if (conn == null || !conn.isConnected) {
      throw StateError('Could not open a serial link to '
          '${name.isEmpty ? address : name}. Pair it in Android Bluetooth '
          'settings first (PIN is usually 1234).');
    }
    return ClassicRobotLink._(conn, name.isEmpty ? address : name, address);
  }

  final classic.BluetoothConnection _conn;
  final String address;
  @override
  final String name;
  final _state = ValueNotifier(LinkState.connected);
  final _rssi = ValueNotifier<int?>(null);
  final _lines = StreamController<String>.broadcast();
  StreamSubscription<dynamic>? _sub;

  @override
  ValueListenable<LinkState> get state => _state;
  @override
  ValueListenable<int?> get rssi => _rssi;
  @override
  Stream<String> get lines => _lines.stream;
  @override
  SavedDevice get saved => SavedDevice(LinkKind.classic, address, name);

  void _markDisconnected() => _state.value = LinkState.disconnected;

  @override
  Future<void> send(String line) async {
    if (_state.value != LinkState.connected) return;
    try {
      _conn.writeString('$line\n');
    } catch (e) {
      debugPrint('Classic write failed: $e');
      _markDisconnected();
    }
  }

  @override
  Future<void> disconnect() async {
    await _sub?.cancel();
    _markDisconnected();
    try {
      await _conn.close();
    } catch (_) {}
  }
}

abstract final class RobotUuids {
  // Nordic UART Service, used by the ESP32 firmware in firmware/esp32_r3.
  static final nusService = Guid('6E400001-B5A3-F393-E0A9-E50E24DCCA9E');
  static final nusRx = Guid('6E400002-B5A3-F393-E0A9-E50E24DCCA9E'); // app -> robot
  static final nusTx = Guid('6E400003-B5A3-F393-E0A9-E50E24DCCA9E'); // robot -> app
  // HM-10 / HM-19 / AT-09 serial modules.
  static final hm10Service = Guid('FFE0');
  static final hm10Char = Guid('FFE1');

  // Other common BLE serial ("transparent UART") modules.
  static final microchipUart = Guid('49535343-FE7D-4AE5-8FA9-9FAFD205E455'); // RN4870/1, BM70/71, ISSC
  static final blunoUart = Guid('DFB0'); // DFRobot Bluno
  static final lairdVsp = Guid('569A1101-B87F-490C-92CB-11BA5EA5167C'); // Laird Virtual Serial Port
  static final ubloxSps = Guid('2456E1B9-26E2-8F83-E744-F34F01E9D701'); // u-blox Serial Port Service

  /// Services a browser must be told about up front (Web Bluetooth).
  static List<Guid> get uartServices =>
      [nusService, hm10Service, microchipUart, blunoUart, lairdVsp, ubloxSps];

  // Standard services that never carry the robot's data stream.
  static final _standard = [
    Guid('1800'), Guid('1801'), Guid('180A'), Guid('180F'), Guid('1805'),
  ];

  static bool same(Guid a, Guid b) =>
      a.str128.toLowerCase() == b.str128.toLowerCase();

  static bool isRobotService(Guid g) => uartServices.any((s) => same(g, s));

  static bool isStandard(Guid g) => _standard.any((s) => same(g, s));
}

bool _canWrite(BluetoothCharacteristic c) =>
    c.properties.write || c.properties.writeWithoutResponse;

bool _canNotify(BluetoothCharacteristic c) =>
    c.properties.notify || c.properties.indicate;

/// Picks a write and a notify characteristic on a device with no known UART
/// service. Prefers one service that has both; skips standard GATT services.
(BluetoothCharacteristic?, BluetoothCharacteristic?) pickGenericUart(
    List<BluetoothService> services) {
  BluetoothCharacteristic? anyWrite;
  BluetoothCharacteristic? anyNotify;
  for (final s in services) {
    if (RobotUuids.isStandard(s.uuid)) continue;
    final w = s.characteristics.where(_canWrite).firstOrNull;
    final n = s.characteristics.where(_canNotify).firstOrNull;
    if (w != null && n != null) return (w, n);
    anyWrite ??= w;
    anyNotify ??= n;
  }
  return (anyWrite, anyNotify);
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
  SavedDevice get saved => SavedDevice(LinkKind.ble, device.remoteId.str, name);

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
    // Any other BLE device: use its first writable / notifying characteristic.
    if (write == null) {
      final (w, n) = pickGenericUart(services);
      write = w;
      notify ??= n;
    }
    if (write == null) {
      throw StateError(
          'This device has no writable Bluetooth characteristic, so it cannot '
          'receive commands.');
    }

    _tx = write;
    _withoutResponse = write.properties.writeWithoutResponse;

    // Telemetry is optional: a write-only device can still be driven.
    final rx = notify;
    if (rx != null) {
      final assembler = LineAssembler(_lines.add);
      _subs.add(rx.onValueReceived.listen(assembler.add));
      try {
        await rx.setNotifyValue(true);
      } catch (e) {
        debugPrint('Notifications unavailable: $e');
      }
    }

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
  DemoRobotLink({this.name = 'DEMO-R3'}) {
    _timer = Timer.periodic(const Duration(milliseconds: 200), (_) => _tick());
  }

  @override
  final String name;

  @override
  SavedDevice get saved => SavedDevice(LinkKind.demo, name, name);

  final _state = ValueNotifier(LinkState.connected);
  final _rssi = ValueNotifier<int?>(-52);
  final _lines = StreamController<String>.broadcast();
  final _rand = Random();
  Timer? _timer;

  String _move = 'S';
  int _speed = 60;
  bool _estop = false;
  bool _auto = false;
  DateTime _lastCmd = DateTime.now();
  double _front = 80, _rear = 61, _battery = 91, _temp = 34;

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
      _auto = false;
      _move = 'S';
    } else if (line == Cmd.reset) {
      _estop = false;
    } else if (line.startsWith('MODE:')) {
      _auto = line == Cmd.mode(manual: false) && !_estop;
      _move = 'S';
    }
  }

  void _tick() {
    if (DateTime.now().difference(_lastCmd) > const Duration(milliseconds: 500)) {
      _move = 'S'; // deadman
    } else if (_auto) {
      _move = 'F';
      if (_front < 40) _front = 120; // pretend it turned at the wall
    }
    final step = _speed / 100 * 3;
    // Diagonals (FL/FR/BL/BR) move forward/backward more slowly.
    final k = _move.length == 2 ? 0.7 : 1.0;
    if (_move.startsWith('F')) {
      _front -= step * k;
      _rear += step * k;
    } else if (_move.startsWith('B')) {
      _front += step * k;
      _rear -= step * k;
    }
    _front = _front.clamp(5.0, 200.0);
    _rear = _rear.clamp(5.0, 200.0);
    _temp += _move == 'S' ? -0.02 : 0.03;
    _temp = _temp.clamp(30.0, 70.0);
    _battery = max(0.0, _battery - 0.002);
    final tilt = 2 + _rand.nextInt(3);
    _rssi.value = -50 - _rand.nextInt(6);
    _lines.add('TEL:BAT=${_battery.round()};FRONT=${_front.round()};'
        'REAR=${_rear.round()};IRL=0;IRR=0;TILT=$tilt;TEMP=${_temp.round()};AUTO=${_auto ? 'RUN' : 'OFF'}');
  }

  @override
  Future<void> disconnect() async {
    _timer?.cancel();
    _state.value = LinkState.disconnected;
  }
}
